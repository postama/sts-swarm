import { DurableRoom } from "./durable_room.mjs";
import { MeshRoom, roomDefaults, roomSettings } from "./mesh_room.mjs";
import { fromHex, ManifestState, pinAuthority, sameManifest, signAdmin, toHex } from "./protocol.mjs";

const runtime = "control_plane";
const workers = 0;
const peerId = crypto.randomUUID();
const get = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
get("room").value = params.get("room") ?? "";
get("admin").value = params.get("admin") ?? "";
const defaults = roomDefaults(location, params.get("signaling"));
get("signaling").value = defaults.signaling;
get("ice").value = defaults.ice;

let authority;
let credentials;
let mesh;
let storage;
let storageStatus = "Connect to read the durable store.";
let stored = new Map();
let refreshing = false;
let busy = false;
const replica = new Map();
const pendingWrites = new Set();

function selected() {
  return replica.get(get("manifest").value);
}

function canSign() {
  return Boolean(mesh && credentials?.pin.publicHex === authority.publicHex &&
    credentials.pin.room === authority.room);
}

function view() {
  const run = selected();
  const compute = mesh?.computePeers() ?? [];
  const live = compute.length > 0;
  const durable = stored.get(run?.manifest.id);
  return {
    runtime, workers, peerId, joined: mesh?.joined ?? false, connected: mesh?.ready.size ?? 0,
    source: live ? "live" : "stale/store-only", compute,
    activeWorkers: compute.reduce((sum, peer) => sum + peer.workers, 0),
    simsPerSec: compute.flatMap(({ slotSimsPerSec }) => slotSimsPerSec).reduce((sum, rate) => sum + rate, 0),
    manifest: run?.manifest, lifecycle: run?.lifecycle, results: [...(run?.results.values() ?? [])],
    durableChunks: [...(durable ?? [])], storageStatus, canSign: canSign(),
    rejected: mesh?.rejected ?? 0,
  };
}

window.swarmStatus = view;

function render() {
  const report = view();
  const { manifest, lifecycle, results, durableChunks } = report;
  const live = report.source === "live";
  get("source").dataset.live = live;
  get("source").textContent = live ? "Live" : "Stale / store-only";
  get("workers").textContent = report.activeWorkers;
  get("rate").textContent = live ? report.simsPerSec.toFixed(1) : "—";
  get("reported").textContent = manifest ? `${results.length}/${manifest.chunk_count}${live ? "" : " last known"}` : "—";
  get("durable").textContent = manifest && stored.has(manifest.id) ?
    `${durableChunks.length}/${manifest.chunk_count}` : "—";
  get("progress").max = manifest?.chunk_count ?? 1;
  get("progress").value = live ? results.length : durableChunks.length;
  const complete = results.length === manifest?.chunk_count;
  get("lifecycle").textContent = lifecycle ?
    `${complete ? "Complete" : lifecycle.status} · revision ${lifecycle.revision}` : "Awaiting a signed manifest";
  get("store-status").textContent = storageStatus;
  get("worker-list").replaceChildren(...report.compute.flatMap((peer) =>
    peer.slotSimsPerSec.map((rate, index) => {
      const row = document.createElement("tr");
      for (const value of [`${peer.peerId.slice(0, 8)} · ${index + 1}`, peer.runtime, rate.toFixed(1)]) {
        row.insertCell().textContent = value;
      }
      return row;
    })));
  const engines = [...new Set(report.compute.map(({ engineVersion }) => engineVersion))];
  const engine = get("engine");
  const current = engine.value;
  if (JSON.stringify(engines) !== JSON.stringify([...engine.options].map(({ value }) => value))) {
    engine.replaceChildren(...engines.map((version) => new Option(version, version)));
    if (engines.includes(current)) engine.value = current;
  }

  const admin = report.canSign && !busy;
  const ongoing = manifest && !complete && lifecycle.status !== "canceled";
  get("launch").disabled = !admin || !engines.length;
  get("pause").disabled = !admin || !ongoing || lifecycle.status !== "active";
  get("resume").disabled = !admin || !ongoing || lifecycle.status !== "paused";
  get("cancel").disabled = !admin || !ongoing;
  get("backup").disabled = !credentials || busy;
  get("invite").disabled = !admin;
  get("generate").disabled = Boolean(authority || credentials || get("admin").value.trim() || busy);
  get("import").disabled = busy;
  get("key-status").textContent = credentials ?
    `Admin key loaded locally for ${credentials.pin.room}. Keep the backup private.` :
    "Observer access. Generate a key for a new room or import a room key backup.";
}

async function apply(message, broadcast = true) {
  if (message.type === "manifest") {
    const state = await ManifestState.create(message, authority);
    const previous = replica.get(message.id);
    if (previous) {
      if (!sameManifest(previous.manifest, message)) throw new Error("manifest_conflict");
      return false;
    }
    replica.set(message.id, state);
    const selector = get("manifest");
    if (selector.disabled) selector.replaceChildren();
    selector.disabled = false;
    selector.add(new Option(`${message.workload} · ${message.id}`, message.id));
    return true;
  }
  const run = replica.get(message.manifest_id);
  if (!run) return false;
  if (message.type === "lifecycle") return run.updateLifecycle(message);
  if (message.type === "claim") return broadcast && run.claim(message, Date.now());
  return run.acceptResult(message) === "accepted";
}

async function restore(messages) {
  const indexed = new Map();
  for (const message of messages.filter(({ type }) => type === "manifest")) {
    try {
      if (await apply(message, false)) mesh?.broadcast(message);
      indexed.set(message.id, new Set());
    } catch (error) {
      console.warn("Rejected stored manifest", String(error));
    }
  }
  for (const message of messages.filter(({ type }) => type !== "manifest")) {
    const chunks = indexed.get(message.manifest_id);
    if (!chunks) continue;
    try {
      if (await apply(message, false)) mesh?.broadcast(message);
      if (message.type === "result") chunks.add(message.chunk_index);
    } catch (error) {
      console.warn("Rejected stored swarm message", String(error));
    }
  }
  stored = indexed;
}

async function refreshStore() {
  if (refreshing) return;
  refreshing = true;
  try {
    const messages = await storage.load();
    if (messages) {
      const restoreIndex = () => restore(messages);
      if (mesh) await mesh.enqueue(restoreIndex);
      else await restoreIndex();
      storageStatus = "Durable store checked.";
    } else {
      storageStatus = "Durable store unavailable.";
    }
    for (const message of pendingWrites) {
      try {
        await storage.persist(message);
        pendingWrites.delete(message);
      } catch (error) {
        storageStatus = `Pending admin write. ${error.message}`;
        break;
      }
    }
  } catch (error) {
    storageStatus = error.message;
  } finally {
    refreshing = false;
    render();
  }
}

async function action(operation) {
  if (busy) return;
  busy = true;
  get("feedback").textContent = "";
  render();
  try {
    await operation();
  } catch (error) {
    get("feedback").textContent = error.message;
  } finally {
    busy = false;
    render();
  }
}

function useCredentials(pin, privateKey) {
  if (authority && (pin.room !== authority.room || pin.publicHex !== authority.publicHex)) {
    throw new Error("This key backup belongs to another room or pin.");
  }
  credentials = { pin, privateKey };
  get("room").value = pin.room;
  get("admin").value = pin.publicHex;
}

get("admin").addEventListener("input", render);
get("generate").addEventListener("click", () => action(async () => {
  const room = get("room").value || `swarm-${crypto.randomUUID()}`;
  const pair = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
  const pin = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", pair.publicKey)));
  useCredentials(pin, pair.privateKey);
  get("feedback").textContent = "Key generated. Download a backup before closing this page.";
}));

get("import").addEventListener("click", () => get("key-file").click());
get("key-file").addEventListener("change", () => action(async () => {
  const file = get("key-file").files[0];
  get("key-file").value = "";
  if (!file) return;
  if (file.size > 4096) throw new Error("Invalid admin key backup");
  const { room, publicKey, privateKey } = JSON.parse(await file.text());
  const pin = await pinAuthority(room, publicKey);
  if (typeof privateKey !== "string" || !/^[0-9a-f]{96}$/.test(privateKey)) {
    throw new Error("Invalid Ed25519 private key backup");
  }
  const key = await crypto.subtle.importKey("pkcs8", fromHex(privateKey), "Ed25519", true, ["sign"]);
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const signature = await crypto.subtle.sign("Ed25519", key, challenge);
  if (!await crypto.subtle.verify("Ed25519", pin.key, signature, challenge)) {
    throw new Error("The private key does not match the backup's public key.");
  }
  if (get("admin").value && get("admin").value !== pin.publicHex) {
    throw new Error("The backup does not match the public key entered for this room.");
  }
  useCredentials(pin, key);
}));

get("backup").addEventListener("click", () => action(async () => {
  const { pin, privateKey } = credentials;
  const backup = { room: pin.room, publicKey: pin.publicHex,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", privateKey)) };
  const url = URL.createObjectURL(new Blob([JSON.stringify(backup)], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = `${pin.room}-admin-key.json`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}));

get("invite").addEventListener("click", () => {
  if (!canSign()) return;
  const link = new URL("./swarm.html", location.href);
  link.searchParams.set("room", authority.room);
  const signaling = get("signaling").value;
  if (!defaults.hosted || signaling !== defaults.signaling) link.searchParams.set("signaling", signaling);
  link.searchParams.set("admin", authority.publicHex);
  get("invite-field").hidden = false;
  get("invite-url").value = link.href;
  get("invite-url").select();
});

get("connect").addEventListener("submit", (event) => {
  event.preventDefault();
  void action(async () => {
    if (mesh) return;
    const pin = await pinAuthority(get("room").value, get("admin").value.trim());
    const { url, iceServers } = roomSettings(get("signaling").value, pin.room, get("ice").value);
    authority = pin;
    for (const input of event.target.elements) input.disabled = true;
    get("connection").open = false;
    storage = new DurableRoom(url, authority);
    await refreshStore();
    mesh = new MeshRoom({
      url, iceServers, replica, apply, rates: () => [], onChange: render,
      hello: { peer_id: peerId, runtime, workers, engine_version: null },
      onError: (error) => { get("feedback").textContent = error.message; },
    });
    setInterval(() => void refreshStore(), 2000);
  });
});

function publish(type, body) {
  return mesh.enqueue(async () => {
    const message = await signAdmin(type, body, authority.room, credentials.privateKey);
    if (await apply(message)) {
      mesh.broadcast(message);
      pendingWrites.add(message);
      void refreshStore();
    }
  });
}

get("experiment").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!canSign()) return;
  void action(async () => {
    const { value: engine_version } = get("engine");
    const id = crypto.randomUUID();
    await publish("manifest", {
      id, engine_version, workload: get("workload").value,
      start_seed: get("seed").valueAsNumber, chunk_size: get("size").valueAsNumber,
      chunk_count: get("count").valueAsNumber,
    });
    get("manifest").value = id;
  });
});

for (const [button, status] of [["pause", "paused"], ["resume", "active"], ["cancel", "canceled"]]) {
  get(button).addEventListener("click", () => {
    if (!canSign() || get(button).disabled) return;
    const run = selected();
    void action(() => publish("lifecycle", {
      manifest_id: run.manifest.id, status, revision: run.lifecycle.revision + 1,
    }));
  });
}
get("manifest").addEventListener("change", render);

if ("serviceWorker" in navigator) {
  void navigator.serviceWorker.register("./control-sw.js").catch((error) =>
    console.warn("Control shell cache unavailable", error));
}
render();
