import { DurableRoom } from "./durable_room.mjs";
import { defaultRoom, MeshRoom, rememberRoomPin, roomDefaults, roomSettings, savedRoomPin } from "./mesh_room.mjs";
import { fromHex, ManifestState, pinAuthority, sameManifest, signAdmin, toHex, validRoom } from "./protocol.mjs";

const runtime = "control_plane";
const workers = 0;
const peerId = crypto.randomUUID();
const get = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
get("room").value = params.get("room") ?? defaultRoom;
get("admin").value = params.get("admin") ?? "";
const defaults = roomDefaults(location, params.get("signaling"));
get("signaling").value = defaults.signaling;

let pinRoom = get("room").value;
let bundleEngine;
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
  const deployedWorker = compute.find(({ engineVersion }) => engineVersion === bundleEngine);
  return {
    runtime, workers, peerId, joined: mesh?.joined ?? false, connected: mesh?.ready.size ?? 0,
    source: live ? "live" : "stale/store-only", compute,
    activeWorkers: compute.reduce((sum, peer) => sum + peer.workers, 0),
    simsPerSec: compute.flatMap(({ slotSimsPerSec }) => slotSimsPerSec).reduce((sum, rate) => sum + rate, 0),
    manifest: run?.manifest, lifecycle: run?.lifecycle, results: [...(run?.results.values() ?? [])],
    durableChunks: [...(durable ?? [])], storageStatus, canSign: canSign(),
    engineVersion: (deployedWorker ?? compute[0])?.engineVersion ?? bundleEngine,
    room: authority?.room ?? get("room").value, rejected: mesh?.rejected ?? 0,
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
  get("no-workers").hidden = live;
  get("worker-table").hidden = !live;
  get("reported").textContent = manifest ? `${results.length}/${manifest.chunk_count}${live ? "" : " last known"}` : "—";
  get("durable").textContent = manifest && stored.has(manifest.id) ?
    `${durableChunks.length}/${manifest.chunk_count}` : "—";
  get("progress").max = manifest?.chunk_count ?? 1;
  get("progress").value = live ? results.length : durableChunks.length;
  const complete = results.length === manifest?.chunk_count;
  const queued = manifest && !complete && lifecycle.status === "active" &&
    !report.compute.some(({ engineVersion }) => engineVersion === manifest.engine_version);
  get("lifecycle").textContent = queued ? "Queued · waiting for a compatible worker" :
    lifecycle ? `${complete ? "Complete" : lifecycle.status} · revision ${lifecycle.revision}` : "Awaiting a signed manifest";
  get("store-status").textContent = storageStatus;
  get("worker-list").replaceChildren(...report.compute.flatMap((peer) =>
    peer.slotSimsPerSec.map((rate, index) => {
      const row = document.createElement("tr");
      for (const value of [`${peer.peerId.slice(0, 8)} · ${index + 1}`, peer.runtime, rate.toFixed(1)]) {
        row.insertCell().textContent = value;
      }
      return row;
    })));
  get("engine").textContent = report.engineVersion ?? "—";
  get("room-status").hidden = !authority;
  if (authority) get("room-status").textContent =
    `${report.joined ? "Connected" : "Connecting"} · ${authority.room}`;
  get("join").textContent = mesh ? "Open room" : "Connect";
  get("join").disabled = busy || Boolean(mesh && (get("room").value || defaultRoom) === authority.room);
  get("edit-connection").hidden = !mesh;

  const admin = report.canSign && !busy;
  const ongoing = manifest && !complete && lifecycle.status !== "canceled";
  get("launch").disabled = !admin || !report.engineVersion;
  get("pause").disabled = !admin || !ongoing || lifecycle.status !== "active";
  get("resume").disabled = !admin || !ongoing || lifecycle.status !== "paused";
  get("cancel").disabled = !admin || !ongoing;
  get("backup").disabled = !credentials || busy;
  get("invite").disabled = !admin;
  get("import").disabled = busy;
  get("key-status").textContent = credentials ?
    `Admin key saved on this browser for ${credentials.pin.room}. Keep the backup private.` :
    authority ? "Observer access. Import this room’s admin backup to sign commands." :
      "Connect to create or restore the room key.";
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
    if (messages === null) {
      storageStatus = "Durable storage unavailable. Experiments can continue on connected peers.";
      return;
    }
    const restoreIndex = () => restore(messages);
    if (mesh) await mesh.enqueue(restoreIndex);
    else await restoreIndex();
    storageStatus = "Durable store checked.";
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

function keyStorage(origin, room) {
  return `spire-admin:${origin}/${room}`;
}

async function importBackup(backup) {
  const { room, publicKey, privateKey } = backup;
  const pin = await pinAuthority(room, publicKey);
  if (typeof privateKey !== "string" || !/^[0-9a-f]{96}$/.test(privateKey)) {
    throw new Error("Invalid Ed25519 private key backup");
  }
  const key = await crypto.subtle.importKey("pkcs8", fromHex(privateKey), "Ed25519", true, ["sign"]);
  const challenge = crypto.getRandomValues(new Uint8Array(32));
  const signature = await crypto.subtle.sign("Ed25519", key, challenge);
  if (!await crypto.subtle.verify("Ed25519", pin.key, signature, challenge)) {
    throw new Error("The private key does not match the backup’s public key.");
  }
  return { pin, privateKey: key };
}

async function exportBackup({ pin, privateKey }) {
  return {
    room: pin.room, publicKey: pin.publicHex,
    privateKey: toHex(await crypto.subtle.exportKey("pkcs8", privateKey)),
  };
}

async function roomCredentials(origin, room, publicKey) {
  const storageKey = keyStorage(origin, room);
  const prepare = async () => {
    const read = () => JSON.parse(localStorage.getItem(storageKey));
    const saved = read();
    if (saved && saved.room !== room) throw new Error("Saved admin key is for a different room.");
    if (saved && (!publicKey || saved.publicKey === publicKey)) {
      return importBackup(saved);
    }
    const pinned = publicKey || savedRoomPin(origin, room);
    if (pinned) return { pin: await pinAuthority(room, pinned) };

    const pair = await crypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
    const pin = await pinAuthority(room, toHex(await crypto.subtle.exportKey("raw", pair.publicKey)));
    const created = { pin, privateKey: pair.privateKey };
    const backup = await exportBackup(created);
    const concurrent = read();
    if (concurrent) return importBackup(concurrent);
    localStorage.setItem(storageKey, JSON.stringify(backup));
    return created;
  };
  return navigator.locks ? navigator.locks.request(storageKey, prepare) : prepare();
}

get("room").addEventListener("input", () => {
  if (!authority && pinRoom && get("room").value !== pinRoom) get("admin").value = "";
  render();
});
get("admin").addEventListener("input", () => { pinRoom = get("room").value; });

get("import").addEventListener("click", () => get("key-file").click());
get("key-file").addEventListener("change", () => action(async () => {
  const file = get("key-file").files[0];
  get("key-file").value = "";
  if (!file) return;
  if (file.size > 4096) throw new Error("Invalid admin key backup");
  const imported = await importBackup(JSON.parse(await file.text()));
  const { pin } = imported;
  const requested = get("admin").value.trim();
  if ((authority && (pin.room !== authority.room || pin.publicHex !== authority.publicHex)) ||
      (!authority && requested && get("room").value === pin.room && requested !== pin.publicHex)) {
    throw new Error("The backup does not match this room’s public key.");
  }
  const origin = new URL(get("signaling").value).origin;
  localStorage.setItem(keyStorage(origin, pin.room), JSON.stringify(await exportBackup(imported)));
  credentials = imported;
  if (!authority) get("room").value = pin.room;
  get("admin").value = pin.publicHex;
  pinRoom = pin.room;
}));

get("backup").addEventListener("click", () => action(async () => {
  const backup = await exportBackup(credentials);
  const url = URL.createObjectURL(new Blob([JSON.stringify(backup)], { type: "application/json" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = `${backup.room}-admin-key.json`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}));

get("invite").addEventListener("click", async () => {
  if (!canSign()) return;
  const link = new URL("./swarm.html", location.href);
  link.searchParams.set("room", authority.room);
  const signaling = get("signaling").value;
  if (!defaults.hosted || signaling !== defaults.originSignaling) link.searchParams.set("signaling", signaling);
  link.searchParams.set("admin", authority.publicHex);
  get("invite-url").value = link.href;
  try {
    await navigator.clipboard.writeText(link.href);
    get("invite-field").hidden = true;
    get("feedback").textContent = "Worker invite copied.";
  } catch {
    get("invite-field").hidden = false;
    get("invite-url").select();
    get("feedback").textContent = "Select and copy the worker invite.";
  }
});

function connect() {
  return action(async () => {
    const room = get("room").value || defaultRoom;
    if (!validRoom(room)) throw new Error("Use letters, digits, hyphens, or underscores for the room name.");
    const page = new URL(location.href);
    page.searchParams.set("room", room);
    if (mesh) {
      if (room === authority.room) return;
      page.searchParams.delete("admin");
      page.searchParams.delete("manual");
      location.assign(page);
      return;
    }

    const { url, iceServers } = await roomSettings(get("signaling").value, room, get("ice").value, defaults);
    const access = await roomCredentials(url.origin, room, get("admin").value.trim());
    authority = access.pin;
    credentials = access.privateKey ? access : undefined;
    rememberRoomPin(url.origin, authority);
    get("room").value = room;
    get("admin").value = authority.publicHex;
    for (const id of ["signaling", "ice", "admin"]) get(id).readOnly = true;
    if (get("signaling").value !== defaults.originSignaling) {
      page.searchParams.set("signaling", get("signaling").value);
    } else {
      page.searchParams.delete("signaling");
    }
    page.searchParams.set("admin", authority.publicHex);
    page.searchParams.delete("manual");
    history.replaceState(null, "", page);

    storage = new DurableRoom(url, authority);
    await refreshStore();
    mesh = new MeshRoom({
      url, iceServers, replica, apply, rates: () => [], onChange: render,
      hello: { peer_id: peerId, runtime, workers, engine_version: null },
      onError: (error) => { get("feedback").textContent = error.message; },
    });
    setInterval(() => void refreshStore(), 2000);
    const edit = new URL(page);
    edit.searchParams.set("manual", "1");
    get("edit-connection").href = edit;
  });
}

get("connect").addEventListener("submit", (event) => {
  event.preventDefault();
  void connect();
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

const defaultChunkSizes = { combat: 64, run: 16, tactical_self_play: 1 };
let manualChunkSize = false;
get("size").addEventListener("input", () => { manualChunkSize = true; });
function updateWorkload() {
  const workload = get("workload").value;
  const tactical = workload === "tactical_self_play";
  if (!manualChunkSize) get("size").value = defaultChunkSizes[workload];
  get("size").max = tactical ? 4 : 64;
  for (const [label, input] of [["model-field", "model-revision"], ["simulations-field", "simulations"]]) {
    get(label).hidden = !tactical;
    get(input).disabled = !tactical;
  }
}
get("workload").addEventListener("change", updateWorkload);
updateWorkload();

get("experiment").addEventListener("submit", (event) => {
  event.preventDefault();
  if (!canSign()) return;
  void action(async () => {
    const engine_version = view().engineVersion;
    if (!engine_version) return;
    const id = crypto.randomUUID();
    const workload = get("workload").value;
    const tactical = workload === "tactical_self_play" ? {
      model_revision: get("model-revision").value,
      simulations: get("simulations").valueAsNumber,
    } : {};
    await publish("manifest", {
      id, engine_version, workload, ...tactical,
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

for (const [button, active, otherButton, inactive] of [
  ["show-experiments", "experiments", "show-workers", "worker-view"],
  ["show-workers", "worker-view", "show-experiments", "experiments"],
]) {
  get(button).addEventListener("click", () => {
    get(active).hidden = false;
    get(inactive).hidden = true;
    get(button).setAttribute("aria-pressed", "true");
    get(otherButton).setAttribute("aria-pressed", "false");
  });
}

void fetch("./swarm-reference.json").then(async (response) => {
  if (!response.ok) throw new Error(`Native reference returned HTTP ${response.status}`);
  const { manifest } = await response.json();
  bundleEngine = manifest.engine_version;
  render();
}).catch((error) => console.warn("Deployed engine unavailable", String(error)));

if ("serviceWorker" in navigator) {
  void navigator.serviceWorker.register("./control-sw.js").catch((error) =>
    console.warn("Control shell cache unavailable", error));
}
render();

if (params.get("manual") === "1") get("debug").open = true;
else void connect();
