import { ManifestState, maxLeaseMs, pinAuthority, sameManifest, validRoom, wireMessage } from "./protocol.mjs";
import { DurableRoom } from "./durable_room.mjs";
import { defaultRoom, MeshRoom, rememberRoomPin, roomDefaults, roomSettings, savedRoomPin } from "./mesh_room.mjs";
import { TacticalExperience } from "./tactical_experience.mjs";
import { WorkerCallError, WorkerPool } from "./worker_pool.mjs";

const workers = 2;
const peerId = crypto.randomUUID();
const get = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
get("room").value = params.get("room") ?? defaultRoom;
const defaults = roomDefaults(location, params.get("signaling"));
get("signaling").value = defaults.signaling;

get("admin").value = params.get("admin") ?? "";
let pinRoom = get("room").value;

let room;
let authority;
let pool;
const tactical = new TacticalExperience(params.get("provider") === "webgpu" ? "webgpu" : "wasm");
let reference;
let engineVersion;
let error;
let timer;
let storage;
let storageError;
let storageRetryAt = 0;
const replica = new Map();
const runs = new Map();
const busySlots = new Map();
const membership = new Set();
const slotRates = Array.from({ length: workers }, () => ({ rate: 0, at: 0 }));
const rates = () => slotRates.map(({ rate, at }) => Date.now() - at < 10_000 ? rate : 0);
const visibility = new Set([document.visibilityState]);
document.addEventListener("visibilitychange", () => visibility.add(document.visibilityState));

function selectedRun() {
  return runs.get(get("manifest").value);
}

function snapshot() {
  const run = selectedRun();
  const results = [...(run?.state.results.values() ?? [])];
  for (const id of room?.ready.keys() ?? []) membership.add(id);
  const byPeer = Object.fromEntries([...membership].map((id) => [id, 0]));
  for (const { peer_id } of results) byPeer[peer_id] = (byPeer[peer_id] ?? 0) + 1;
  const seconds = run ? ((run.end ?? performance.now()) - run.start) / 1000 : 0;
  const simulated = results.reduce((total, result) => total + result.summary.count, 0);
  return {
    peerId, room: authority?.room ?? get("room").value, connected: room?.ready.size ?? 0, joined: room?.joined ?? false,
    manifest: run?.state.manifest, lifecycle: run?.state.lifecycle, results, byPeer, seconds,
    leases: run?.state.leases(Date.now()) ?? [],
    locallyExecuted: run?.executed.length ?? 0, executedChunks: run?.executed ?? [],
    durableChunks: [...(run?.durable ?? [])], recoveredChunks: [...(run?.recovered ?? [])],
    durableManifest: run?.storedManifest ?? false, storageError, storageEnabled: Boolean(storage),
    simsPerSec: seconds > 0 ? simulated / seconds : 0,
    matchedChunks: run?.matchingReference ? results.length : null,
    duplicates: run?.duplicates ?? 0, mismatches: run?.mismatches ?? 0,
    done: run?.end != null, error, visibility: [...visibility], sync: room?.sync,
    rejected: room?.rejected ?? 0, claimsIssued: run?.claimsIssued ?? 0,
    replacementBoots: pool?.replacementBoots ?? 0,
  };
}

window.swarmStatus = async () => ({
  ...snapshot(), paths: await room?.rtc.paths() ?? [], connections: room?.rtc.connections() ?? [],
});

function render() {
  const report = snapshot();
  get("peers").textContent = report.connected;
  get("progress").max = report.manifest?.chunk_count ?? 32;
  get("progress").value = report.results.length;
  get("chunks").textContent = `${report.results.length}/${get("progress").max} (${report.duplicates} replays)`;
  get("durable").textContent = storage
    ? `${report.durableChunks.length}/${get("progress").max}${storageError ? ` · ${storageError}` : ""}`
    : "Unavailable";
  get("parity").textContent = !report.manifest ? "Awaiting manifest" : report.matchedChunks != null
    ? `${report.matchedChunks}/${report.manifest.chunk_count} matched, ${report.mismatches} mismatches`
    : "No native reference for this manifest";
  get("throughput").textContent = report.manifest ? report.simsPerSec.toFixed(2) : "—";
  get("attribution").replaceChildren(...Object.entries(report.byPeer).map(([id, count]) => {
    const item = document.createElement("li");
    item.textContent = `${id === peerId ? "This tab" : id}: ${count}`;
    return item;
  }));
  const status = report.lifecycle?.status;
  if (error) get("status").textContent = error;
  else if (report.done) get("status").textContent = "Manifest complete.";
  else if (status === "active") get("status").textContent = "Running manifest…";
  else if (status) get("status").textContent = `Manifest ${status}.`;
  else if (room?.joined) get("status").textContent = "Waiting for a signed experiment.";
}

function fail(reason) {
  if (error) return;
  error = String(reason);
  clearInterval(timer);
  pool?.close();
  tactical.close();
  render();
}

async function begin(manifest) {
  const state = await ManifestState.create(manifest, authority);
  const existing = replica.get(manifest.id);
  if (existing) {
    if (!sameManifest(existing.manifest, manifest)) throw new Error("manifest_conflict");
    return false;
  }
  if (manifest.engine_version !== engineVersion || manifest.chunk_size > 64) {
    throw new Error("Unsupported manifest");
  }
  replica.set(manifest.id, state);
  runs.set(manifest.id, {
    state, start: performance.now(), duplicates: 0, mismatches: 0, executed: [],
    matchingReference: manifest.workload !== "tactical_self_play" && Object.keys(reference.manifest).every((key) =>
      key === "id" || reference.manifest[key] === manifest[key]),
    durable: new Set(), recovered: new Set(), storedManifest: false, claimsIssued: 0,
  });
  get("manifest").add(new Option(manifest.id, manifest.id));
  if (!selectedRun()) get("manifest").value = manifest.id;
  return true;
}

function accept(run, message) {
  const previous = run.state.results.has(message.chunk_index);
  if (!previous && run.matchingReference) {
    const expected = reference.results[message.chunk_index];
    if (!expected || expected.digest !== message.digest || Object.entries(message.summary)
        .some(([key, value]) => expected[key] !== value)) {
      run.mismatches++;
      throw new Error(`Native BEAM parity failed for chunk ${message.chunk_index}`);
    }
  }
  if (run.state.acceptResult(message) === "duplicate") {
    run.duplicates++;
    return false;
  }
  if (run.state.results.size === run.state.manifest.chunk_count) run.end = performance.now();
  return true;
}

function applyMessage(message) {
  if (message.type === "manifest") return begin(message);
  const run = runs.get(message.manifest_id);
  if (!run) return false;
  if (message.type === "claim") return run.state.claim(message, Date.now());
  if (message.type === "lifecycle") return run.state.updateLifecycle(message);
  return accept(run, message);
}

function nextChunk() {
  const peers = [peerId, ...room.computePeers().map(({ peerId }) => peerId)].sort();
  const rank = peers.indexOf(peerId);
  let fallback;
  for (const run of runs.values()) {
    if (run.end != null || run.state.lifecycle.status !== "active") continue;
    if (run.state.manifest.workload === "tactical_self_play" && !storage) continue;
    const now = Date.now();
    for (let index = 0; index < run.state.manifest.chunk_count; index++) {
      if (!run.state.available(index, now) || [...busySlots.values()].some((job) =>
        job.run === run && job.index === index)) continue;
      if (index % peers.length === rank) return { run, index };
      fallback ??= { run, index };
    }
  }
  return fallback;
}

function schedule() {
  if (error || !room || room.applyingSync) return;
  try {
    for (let slot = 0; slot < workers; slot++) {
      if (busySlots.has(slot)) continue;
      const job = nextChunk();
      if (!job) break;
      const { run, index } = job;
      if (!claimChunk(run, index)) continue;
      busySlots.set(slot, job);
      void execute(slot, run, index);
    }
    if (storage && Date.now() >= storageRetryAt) {
      for (const run of runs.values()) void persist(run);
    }
  } catch (reason) {
    fail(reason);
  }
}

function claimChunk(run, index) {
  const now = Date.now();
  const claim = wireMessage("claim", {
    manifest_id: run.state.manifest.id, chunk_index: index, peer_id: peerId, expires_at: now + maxLeaseMs,
  });
  if (!run.state.claim(claim, now)) return false;
  run.claimsIssued++;
  room.broadcast(claim);
  return true;
}

async function execute(slot, run, index) {
  const manifest = run.state.manifest;
  const { id, workload, start_seed, chunk_size } = manifest;
  const isTactical = workload === "tactical_self_play";
  const renewal = isTactical ? setInterval(() => {
    const lease = run.state.leases(Date.now()).find(({ chunk_index }) => chunk_index === index);
    if (!error && lease?.peer_id === peerId) claimChunk(run, index);
  }, maxLeaseMs / 3) : undefined;
  try {
    const started = performance.now();
    const start = start_seed + index * chunk_size;
    let outcome;
    if (isTactical) {
      outcome = await tactical.run(slot, storage, manifest, index);
    } else {
      try {
        outcome = await pool.run(slot, workload, start, chunk_size);
      } catch (reason) {
        if (!(reason instanceof WorkerCallError)) throw reason;
        outcome = await pool.run(slot, workload, start, chunk_size);
      }
    }
    const { digest, ...summary } = outcome;
    if (error) return;
    slotRates[slot] = { rate: Math.round(summary.count * 1_000_000 / Math.max(1, performance.now() - started)), at: Date.now() };
    run.executed.push(index);
    const result = wireMessage("result", { manifest_id: id, chunk_index: index, peer_id: peerId, digest, summary });
    accept(run, result);
    // Matching retries are useful evidence of duplicate execution on other peers.
    room.broadcast(result);
    room.publishPresence();
    render();
  } catch (reason) {
    fail(reason);
  } finally {
    clearInterval(renewal);
    busySlots.delete(slot);
    schedule();
  }
}

async function persist(run) {
  if (run.saving) return;
  run.saving = true;
  try {
    if (!run.storedManifest) {
      await storage.persist(run.state.manifest);
      run.storedManifest = true;
    }
    const lifecycle = run.state.lifecycle;
    if (lifecycle.revision > 0 && lifecycle !== run.storedLifecycle) {
      await storage.persist(lifecycle);
      run.storedLifecycle = lifecycle;
    }
    for (const [index, result] of run.state.results) {
      if (run.durable.has(index)) continue;
      await storage.persist(result);
      run.durable.add(index);
      render();
    }
    storageError = undefined;
  } catch (reason) {
    storageRetryAt = Date.now() + 2000;
    storageError = String(reason);
  } finally {
    run.saving = false;
    render();
  }
}

async function recover(url) {
  storage = new DurableRoom(url, authority);
  let messages;
  try {
    messages = await storage.load();
  } catch (reason) {
    storageError = String(reason);
    return;
  }
  if (!messages) {
    storage = undefined;
    return;
  }
  for (const message of messages) {
    if (message.type !== "manifest" || message.engine_version !== engineVersion) continue;
    try {
      await begin(message);
      runs.get(message.id).storedManifest = true;
    } catch (reason) {
      console.warn("Rejected stored manifest", String(reason));
    }
  }
  for (const message of messages) {
    const run = runs.get(message.manifest_id);
    if (!run) continue;
    try {
      await applyMessage(message);
      if (message.type === "result") {
        run.durable.add(message.chunk_index);
        run.recovered.add(message.chunk_index);
      }
    } catch (reason) {
      console.warn("Rejected stored swarm message", String(reason));
    }
  }
  for (const run of runs.values()) run.storedLifecycle = run.state.lifecycle;
}

const form = document.querySelector("form");

async function join() {
  if (get("join").disabled) return;
  for (const input of form.elements) input.disabled = true;
  let settings;
  try {
    const targetRoom = get("room").value || defaultRoom;
    if (!validRoom(targetRoom)) throw new Error("Use letters, digits, hyphens, or underscores for the room name.");
    const signaling = new URL(get("signaling").value);
    const publicKey = get("admin").value.trim() || savedRoomPin(signaling.origin, targetRoom);
    if (!publicKey) throw new Error(`Open a worker invite to join ${targetRoom}.`);
    authority = await pinAuthority(targetRoom, publicKey);
    settings = await roomSettings(signaling, authority.room, get("ice").value, defaults);
    rememberRoomPin(settings.url.origin, authority);
    get("room").value = targetRoom;
    get("admin").value = authority.publicHex;
    const edit = new URL(location.href);
    edit.searchParams.set("room", targetRoom);
    edit.searchParams.set("admin", authority.publicHex);
    edit.searchParams.set("signaling", signaling.href);
    edit.searchParams.set("manual", "1");
    get("edit-connection").href = edit;
    get("edit-connection").hidden = false;
  } catch (reason) {
    get("status").textContent = reason.message;
    for (const input of form.elements) input.disabled = false;
    return;
  }
  try {
    if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required");
    const { url, iceServers } = settings;

    get("status").textContent = "Booting Popcorn workers…";
    pool = new WorkerPool(workers);
    const [response] = await Promise.all([fetch("./swarm-reference.json"), pool.boot()]);
    if (!response.ok) throw new Error(`Native reference returned HTTP ${response.status}`);
    reference = await response.json();
    engineVersion = await pool.engineVersion();
    if (reference.manifest.engine_version !== engineVersion) throw new Error("Native reference engine differs");
    await pool.warm(reference.manifest.workload);
    await recover(url);
    membership.add(peerId);
    get("status").textContent = "Joining signaling room…";
    room = new MeshRoom({
      url, iceServers, replica, apply: applyMessage, rates, onError: fail,
      hello: { peer_id: peerId, workers, runtime: "popcorn", engine_version: engineVersion },
      onChange: () => { render(); schedule(); },
    });
    timer = setInterval(schedule, 250);
  } catch (reason) {
    fail(reason);
  }
}

form.addEventListener("submit", (event) => {
  event.preventDefault();
  void join();
});
get("room").addEventListener("input", () => {
  if (get("room").value !== pinRoom) get("admin").value = "";
});
get("admin").addEventListener("input", () => { pinRoom = get("room").value; });

if (params.get("manual") === "1") get("debug").open = true;
else void join();

get("manifest").addEventListener("change", render);
