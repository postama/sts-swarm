import { decode, encode, ManifestState, wireMessage } from "./protocol.mjs";
import { RtcRoom } from "./rtc_room.mjs";
import { WorkerPool } from "./worker_pool.mjs";

const workers = 2;
const leaseMs = 15_000;
const peerId = crypto.randomUUID();
const get = (id) => document.getElementById(id);
const params = new URLSearchParams(location.search);
get("room").value = params.get("room") ?? "practice";
get("signaling").value = params.get("signaling") ??
  location.origin.replace(/^http/, "ws");

let room;
let pool;
let reference;
let engineVersion;
let state;
let matchingReference;
let start;
let end;
let error;
let timer;
let duplicates = 0;
let mismatches = 0;
let locallyExecuted = 0;
const readyPeers = new Map();
const busySlots = new Map();
const membership = new Set();
const visibility = new Set([document.visibilityState]);
document.addEventListener("visibilitychange", () => visibility.add(document.visibilityState));

function snapshot() {
  const results = [...(state?.results.values() ?? [])];
  const byPeer = Object.fromEntries([...membership].map((id) => [id, 0]));
  for (const { peer_id } of results) byPeer[peer_id] = (byPeer[peer_id] ?? 0) + 1;
  const seconds = start == null ? 0 : ((end ?? performance.now()) - start) / 1000;
  const simulated = results.reduce((total, result) => total + result.summary.count, 0);
  return {
    peerId, connected: readyPeers.size, joined: room?.joined ?? false,
    manifest: state?.manifest, results, byPeer, locallyExecuted, seconds,
    simsPerSec: seconds > 0 ? simulated / seconds : 0,
    matchedChunks: matchingReference ? results.length - mismatches : null,
    duplicates, mismatches, done: end != null, error, visibility: [...visibility],
    replacementBoots: pool?.replacementBoots ?? 0,
  };
}

window.swarmStatus = async () => ({
  ...snapshot(), paths: await room?.paths() ?? [], connections: room?.connections() ?? [],
});

function render() {
  const report = snapshot();
  get("launch").disabled = !room?.joined || Boolean(state || error);
  get("peers").textContent = report.connected;
  get("progress").max = state?.manifest.chunk_count ?? 32;
  get("progress").value = report.results.length;
  get("chunks").textContent = `${report.results.length}/${get("progress").max} (${duplicates} replays)`;
  get("parity").textContent = !state ? "Awaiting manifest" : matchingReference
    ? `${report.matchedChunks}/${state.manifest.chunk_count} matched, ${mismatches} mismatches`
    : "No native reference for this manifest";
  get("throughput").textContent = state ? report.simsPerSec.toFixed(2) : "—";
  get("attribution").replaceChildren(...Object.entries(report.byPeer).map(([id, count]) => {
    const item = document.createElement("li");
    item.textContent = `${id === peerId ? "This tab" : id}: ${count}`;
    return item;
  }));
  if (error) get("status").textContent = error;
  else if (report.done) get("status").textContent = "Manifest complete.";
  else if (state) get("status").textContent = "Running manifest…";
  else if (room?.joined) get("status").textContent = "Ready to launch.";
}

function fail(reason) {
  if (error) return;
  error = String(reason);
  clearInterval(timer);
  pool?.close();
  render();
}

function broadcast(message) {
  const data = encode(message);
  for (const { channel } of readyPeers.values()) {
    if (channel.readyState === "open") channel.send(data);
  }
}

function openPeer(peer) {
  peer.channel.send(encode(wireMessage("hello", {
    peer_id: peerId, workers, runtime: "popcorn", engine_version: engineVersion,
  })));
}

function receive(peer, data) {
  try {
    const message = decode(data);
    if (message.type === "hello") {
      if (message.peer_id !== peer.remoteId || message.engine_version !== engineVersion) {
        throw new Error("Incompatible compute peer");
      }
      if (readyPeers.has(peer.remoteId)) throw new Error("Unexpected repeated hello");
      readyPeers.set(peer.remoteId, peer);
      membership.add(peer.remoteId);
      if (state) {
        peer.channel.send(encode(state.manifest));
        for (const result of state.results.values()) peer.channel.send(encode(result));
      }
    } else {
      if (!readyPeers.has(peer.remoteId)) throw new Error("Expected compute hello");
      if (message.type === "manifest") {
        begin(message);
      } else if (message.manifest_id === state?.manifest.id) {
        if (message.type === "claim") {
          if (message.peer_id !== peer.remoteId) throw new Error("Invalid claimant");
          state.claim(message, performance.now());
        } else {
          accept(message);
        }
      } else {
        throw new Error("Unexpected manifest ID");
      }
    }
    render();
    schedule();
  } catch (reason) {
    fail(reason);
  }
}

function begin(manifest, launch = false) {
  if (state) {
    if (Object.keys(state.manifest).some((key) => manifest[key] !== state.manifest[key])) {
      throw new Error("This session already has a different manifest");
    }
    return;
  }
  if (manifest.engine_version !== engineVersion || manifest.chunk_count > 1024 || manifest.chunk_size > 64) {
    throw new Error("Unsupported manifest");
  }
  matchingReference = Object.keys(reference.manifest).every((key) =>
    key === "id" || reference.manifest[key] === manifest[key]);
  state = new ManifestState(manifest);
  start = performance.now();
  if (launch) broadcast(manifest);
  timer = setInterval(schedule, 250);
  render();
  schedule();
}

function accept(message) {
  if (state.acceptResult(message) === "duplicate") {
    duplicates++;
    return;
  }
  if (matchingReference) {
    const expected = reference.results[message.chunk_index];
    if (expected.digest !== message.digest || Object.entries(message.summary)
        .some(([key, value]) => expected[key] !== value)) {
      mismatches++;
      throw new Error(`Native BEAM parity failed for chunk ${message.chunk_index}`);
    }
  }
  if (state.results.size === state.manifest.chunk_count) {
    end = performance.now();
    clearInterval(timer);
    if (busySlots.size === 0) pool.close();
  }
}

function nextChunk() {
  const descending = [...readyPeers.keys()].some((id) => id < peerId);
  const { chunk_count } = state.manifest;
  const now = performance.now();
  for (let offset = 0; offset < chunk_count; offset++) {
    const index = descending ? chunk_count - 1 - offset : offset;
    if (state.available(index, now) && ![...busySlots.values()].includes(index)) return index;
  }
}

function schedule() {
  if (!state || error || end != null) return;
  try {
    for (let slot = 0; slot < workers; slot++) {
      if (busySlots.has(slot)) continue;
      const index = nextChunk();
      if (index == null) break;
      const claim = wireMessage("claim", {
        manifest_id: state.manifest.id, chunk_index: index, peer_id: peerId, lease_ms: leaseMs,
      });
      state.claim(claim, performance.now());
      busySlots.set(slot, index);
      broadcast(claim);
      void execute(slot, index);
    }
    render();
  } catch (reason) {
    fail(reason);
  }
}

async function execute(slot, index) {
  const { id, workload, start_seed, chunk_size } = state.manifest;
  try {
    const { digest, ...summary } = await pool.run(slot, workload, start_seed + index * chunk_size, chunk_size);
    if (error) return;
    locallyExecuted++;
    const result = wireMessage("result", {
      manifest_id: id, chunk_index: index, peer_id: peerId, digest, summary,
    });
    accept(result);
    broadcast(result);
    render();
  } catch (reason) {
    fail(reason);
  } finally {
    busySlots.delete(slot);
    if (end != null && busySlots.size === 0) pool.close();
    schedule();
  }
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
    membership.add(peerId);
    get("status").textContent = "Joining signaling room…";
    room = new RtcRoom({
      url, peerId, iceServers, onJoined: render, onOpen: openPeer, onMessage: receive, onError: fail,
      onClose: ({ remoteId }) => { readyPeers.delete(remoteId); render(); schedule(); },
    });
  } catch (reason) {
    fail(reason);
  }
});

get("launch").addEventListener("click", () => {
  try {
    begin(reference.manifest, true);
  } catch (reason) {
    fail(reason);
  }
});
