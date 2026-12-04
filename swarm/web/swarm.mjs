import { decode, delta, encode, inventory, ManifestState, maxLeaseMs, sameManifest, wireMessage } from "./protocol.mjs";
import { DurableRoom } from "./durable_room.mjs";
import { RtcRoom } from "./rtc_room.mjs";
import { WorkerPool } from "./worker_pool.mjs";

const workers = 2;
const peerId = crypto.randomUUID();
const get = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
get("room").value = params.get("room") ?? "practice";
get("signaling").value = params.get("signaling") ?? location.origin.replace(/^http/, "ws");

let room;
let pool;
let reference;
let engineVersion;
let error;
let timer;
let storage;
let storageError;
let storageRetryAt = 0;
const replica = new Map();
const runs = new Map();
const readyPeers = new Map();
const helloPeers = new Set();
const busySlots = new Map();
const membership = new Set();
const sync = { requests: 0, sentManifests: 0, sentResults: 0 };
const visibility = new Set([document.visibilityState]);
document.addEventListener("visibilitychange", () => visibility.add(document.visibilityState));

function selectedRun() {
  return runs.get(get("manifest").value);
}

function snapshot() {
  const run = selectedRun();
  const results = [...(run?.state.results.values() ?? [])];
  const byPeer = Object.fromEntries([...membership].map((id) => [id, 0]));
  for (const { peer_id } of results) byPeer[peer_id] = (byPeer[peer_id] ?? 0) + 1;
  const seconds = run ? ((run.end ?? performance.now()) - run.start) / 1000 : 0;
  const simulated = results.reduce((total, result) => total + result.summary.count, 0);
  return {
    peerId, connected: readyPeers.size, joined: room?.joined ?? false,
    manifest: run?.state.manifest, lifecycle: run?.state.lifecycle, results, byPeer, seconds,
    leases: run?.state.leases(Date.now()) ?? [],
    locallyExecuted: run?.executed.length ?? 0, executedChunks: run?.executed ?? [],
    durableChunks: [...(run?.durable ?? [])], recoveredChunks: [...(run?.recovered ?? [])],
    durableManifest: run?.storedManifest ?? false, storageError, storageEnabled: Boolean(storage),
    simsPerSec: seconds > 0 ? simulated / seconds : 0,
    matchedChunks: run?.matchingReference ? results.length : null,
    duplicates: run?.duplicates ?? 0, mismatches: run?.mismatches ?? 0,
    done: run?.end != null, error, visibility: [...visibility], sync,
    replacementBoots: pool?.replacementBoots ?? 0,
  };
}

window.swarmStatus = async () => ({
  ...snapshot(), paths: await room?.paths() ?? [], connections: room?.connections() ?? [],
});

function render() {
  const report = snapshot();
  get("launch").disabled = !room?.joined || Boolean(error || replica.has(reference?.manifest.id));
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
  get("pause").textContent = status === "paused" ? "Resume" : "Pause";
  get("pause").disabled = get("cancel").disabled =
    Boolean(error || report.done || !status || status === "canceled");
  if (error) get("status").textContent = error;
  else if (report.done) get("status").textContent = "Manifest complete.";
  else if (status === "active") get("status").textContent = "Running manifest…";
  else if (status) get("status").textContent = `Manifest ${status}.`;
  else if (room?.joined) get("status").textContent = "Ready to launch.";
}

function fail(reason) {
  if (error) return;
  error = String(reason);
  clearInterval(timer);
  pool?.close();
  render();
}

function send(peer, message) {
  if (peer.channel.readyState === "open") peer.channel.send(encode(message));
}

function broadcast(message, source) {
  for (const peer of helloPeers) {
    if (peer !== source && peer.sentDelta) send(peer, message);
  }
}

function openPeer(peer) {
  send(peer, wireMessage("hello", {
    peer_id: peerId, workers, runtime: "popcorn", engine_version: engineVersion,
  }));
}

function receive(peer, data) {
  try {
    const message = decode(data);
    if (message.type === "hello") {
      if (message.peer_id !== peer.remoteId || message.engine_version !== engineVersion) {
        peer.connection.close();
        return;
      }
      if (helloPeers.has(peer)) throw new Error("Unexpected repeated hello");
      helloPeers.add(peer);
      peer.pendingSync = [];
      send(peer, inventory(replica));
    } else if (message.type === "sync") {
      if (!helloPeers.has(peer) || peer.sentDelta) throw new Error("Unexpected sync inventory");
      sync.requests++;
      for (const response of delta(replica, message)) {
        if (response.type === "manifest") sync.sentManifests++;
        if (response.type === "result") sync.sentResults++;
        send(peer, response);
      }
      for (const state of replica.values()) {
        for (const claim of state.leases(Date.now())) send(peer, claim);
      }
      send(peer, wireMessage("sync_done", {}));
      peer.sentDelta = true;
    } else if (message.type === "sync_done") {
      if (!peer.pendingSync || !peer.sentDelta) throw new Error("Unexpected sync completion");
      const messages = peer.pendingSync;
      peer.pendingSync = null;
      for (const item of messages) receiveLive(peer, item);
      readyPeers.set(peer.remoteId, peer);
      membership.add(peer.remoteId);
    } else if (peer.pendingSync) {
      peer.pendingSync.push(message);
    } else {
      if (readyPeers.get(peer.remoteId) !== peer) throw new Error("Expected sync inventory");
      receiveLive(peer, message);
    }
    render();
    schedule();
  } catch (reason) {
    fail(reason);
  }
}

function receiveLive(peer, message) {
  // A lease can outlive its sender's connection while a manifest is in transit.
  if (message.type === "claim" && !runs.has(message.manifest_id)) return;
  if (applyMessage(message)) broadcast(message, peer);
}

function begin(manifest) {
  const existing = replica.get(manifest.id);
  if (existing) {
    if (!sameManifest(existing.manifest, manifest)) throw new Error("manifest_conflict");
    return false;
  }
  if (manifest.engine_version !== engineVersion || manifest.chunk_size > 64) {
    throw new Error("Unsupported manifest");
  }
  const state = new ManifestState(manifest);
  replica.set(manifest.id, state);
  runs.set(manifest.id, {
    state, start: performance.now(), duplicates: 0, mismatches: 0, executed: [],
    matchingReference: Object.keys(reference.manifest).every((key) =>
      key === "id" || reference.manifest[key] === manifest[key]),
    durable: new Set(), recovered: new Set(), storedManifest: false,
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
  if (!run) throw new Error("Unexpected manifest ID");
  if (message.type === "claim") return run.state.claim(message, Date.now());
  if (message.type === "lifecycle") return run.state.updateLifecycle(message);
  return accept(run, message);
}

function nextChunk() {
  const peers = [peerId, ...readyPeers.keys()].sort();
  const rank = peers.indexOf(peerId);
  let fallback;
  for (const run of runs.values()) {
    if (run.end != null || run.state.lifecycle.status !== "active") continue;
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
  if (error || !room) return;
  try {
    for (let slot = 0; slot < workers; slot++) {
      if (busySlots.has(slot)) continue;
      const job = nextChunk();
      if (!job) break;
      const { run, index } = job;
      const now = Date.now();
      const claim = wireMessage("claim", {
        manifest_id: run.state.manifest.id, chunk_index: index, peer_id: peerId, expires_at: now + maxLeaseMs,
      });
      if (!run.state.claim(claim, now)) continue;
      busySlots.set(slot, job);
      broadcast(claim);
      void execute(slot, run, index);
    }
    if (storage && Date.now() >= storageRetryAt) {
      for (const run of runs.values()) void persist(run);
    }
  } catch (reason) {
    fail(reason);
  }
}

async function execute(slot, run, index) {
  const { id, workload, start_seed, chunk_size } = run.state.manifest;
  try {
    const { digest, ...summary } = await pool.run(slot, workload, start_seed + index * chunk_size, chunk_size);
    if (error) return;
    run.executed.push(index);
    const result = wireMessage("result", { manifest_id: id, chunk_index: index, peer_id: peerId, digest, summary });
    accept(run, result);
    // Matching retries are useful evidence of duplicate execution on other peers.
    broadcast(result);
    render();
  } catch (reason) {
    fail(reason);
  } finally {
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
  storage = new DurableRoom(url);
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
    begin(message);
    runs.get(message.id).storedManifest = true;
  }
  for (const message of messages) {
    const run = runs.get(message.manifest_id);
    if (!run) continue;
    applyMessage(message);
    if (message.type === "result") {
      run.durable.add(message.chunk_index);
      run.recovered.add(message.chunk_index);
    }
  }
  for (const run of runs.values()) run.storedLifecycle = run.state.lifecycle;
}

document.querySelector("form").addEventListener("submit", async (event) => {
  event.preventDefault();
  try {
    if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required");
    const url = new URL(get("signaling").value);
    if (!["ws:", "wss:"].includes(url.protocol)) throw new Error("Use a ws:// or wss:// signaling URL");
    url.pathname = `/rooms/${get("room").value}`;
    const iceServers = JSON.parse(get("ice").value);
    if (!Array.isArray(iceServers)) throw new Error("ICE servers must be a JSON array");

    for (const input of event.target.elements) input.disabled = true;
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
    room = new RtcRoom({
      url, peerId, iceServers, onJoined: () => { render(); schedule(); }, onOpen: openPeer, onMessage: receive,
      onError: fail,
      onClose: (peer) => {
        helloPeers.delete(peer);
        if (readyPeers.get(peer.remoteId) === peer) readyPeers.delete(peer.remoteId);
        render();
        schedule();
      },
    });
    timer = setInterval(schedule, 250);
  } catch (reason) {
    fail(reason);
  }
});

get("manifest").addEventListener("change", render);
get("launch").addEventListener("click", () => {
  try {
    if (begin(reference.manifest)) {
      get("manifest").value = reference.manifest.id;
      broadcast(reference.manifest);
    }
    render();
    schedule();
  } catch (reason) {
    fail(reason);
  }
});

function revise(status) {
  const run = selectedRun();
  if (!run || error || run.end != null) return;
  const message = wireMessage("lifecycle", {
    manifest_id: run.state.manifest.id, status, revision: run.state.lifecycle.revision + 1,
  });
  if (applyMessage(message)) broadcast(message);
  render();
  schedule();
}

get("pause").addEventListener("click", () =>
  revise(selectedRun()?.state.lifecycle.status === "paused" ? "active" : "paused"));
get("cancel").addEventListener("click", () => revise("canceled"));
