import { DurableRoom } from "../../web/durable_room.mjs";
import { readBlob } from "../../web/blobs.mjs";
import { LocalStore } from "../../web/local_store.mjs";
import { defaultRoom, MeshRoom, rememberRoomPin, roomDefaults, roomSettings, savedRoomPin } from "../../web/mesh_room.mjs";
import { ManifestState, pinAuthority, sameManifest, signAdmin, validRoom } from "../../web/protocol.mjs";
import { exportBackup, importBackup, keyStorage, roomCredentials } from "./authority.js";
import { experimentId } from "./metrics.js";

const params = new URLSearchParams(location.search);
export const workerInvite = params.get("mode") === "worker" || location.pathname === "/swarm.html";
export const manual = params.get("manual") === "1";
const defaults = roomDefaults(location, params.get("signaling"));
const room = params.get("room") ?? defaultRoom;
const iceKey = (signaling, room) => `spire-ice:${new URL(signaling).origin}/${room}`;

export const initialSettings = {
  room, signaling: defaults.signaling, admin: params.get("admin") ?? "",
  ice: localStorage.getItem(iceKey(defaults.signaling, room)) ?? "",
};

export function createSession(onChange) {
  const peerId = crypto.randomUUID();
  const replica = new Map();
  const runs = new Map();
  const pending = new Map();
  let settings;
  let mesh;
  let store;
  let localStore;
  let cachedManifests = new Set();
  let localStorageStatus = "Connect to a room to use its browser cache.";
  let clearingCache = false;
  let storageEnabled = false;
  let authority;
  let credentials;
  let reference;
  let compute;
  let computeEngine;
  let replay;
  let replays = Promise.resolve();
  let closed = false;
  let initializing = false;
  let busy = false;
  let refreshing = false;
  let timer;
  let storageStatus = "Checking durable storage…";
  let error = "";
  let selectedId;
  let previousRejected = 0;
  let lastLaunch = 0;

  const referencePromise = fetch("/swarm-reference.json").then(async (response) => {
    if (!response.ok) throw new Error(`Native reference returned HTTP ${response.status}`);
    reference = await response.json();
    notify();
    return reference;
  }).catch((reason) => { error = reason.message; notify(); });

  function notify() {
    onChange();
  }

  function snapshot() {
    const run = runs.get(selectedId);
    const results = [...(run?.state.results.values() ?? [])];
    const peers = mesh?.computePeers() ?? [];
    const workers = computeEngine ? compute.count : 0;
    if (workers) peers.unshift({
      peerId, runtime: "popcorn", workers, engineVersion: computeEngine,
      slotSimsPerSec: compute.rates().map((rate) => rate / 1000),
    });
    const byPeer = Object.fromEntries([peerId, ...(mesh?.ready.keys() ?? [])].map((id) => [id, 0]));
    const chunkCounts = {};
    for (const entry of runs.values()) {
      for (const result of entry.state.results.values()) {
        chunkCounts[result.peer_id] = (chunkCounts[result.peer_id] ?? 0) + 1;
      }
    }
    for (const result of results) byPeer[result.peer_id] = (byPeer[result.peer_id] ?? 0) + 1;
    const seconds = run ? ((run.end ?? performance.now()) - run.start) / 1000 : 0;
    const totalSims = results.reduce((sum, { summary }) => sum + summary.count, 0);
    return {
      peerId, room: authority?.room ?? initialSettings.room, publicKey: authority?.publicHex,
      joined: mesh?.joined ?? false, connected: mesh?.ready.size ?? 0,
      runtime: workers ? "popcorn" : "control_plane", workers, initializing, busy, error,
      canSign: Boolean(mesh && credentials), hasBackup: Boolean(credentials), selectedId,
      engineVersion: reference?.manifest.engine_version ?? peers[0]?.engineVersion,
      source: peers.length ? "live" : "stale/store-only", compute: peers, chunkCounts,
      activeWorkers: peers.reduce((sum, peer) => sum + peer.workers, 0),
      simsPerSec: peers.flatMap(({ slotSimsPerSec }) => slotSimsPerSec).reduce((sum, rate) => sum + rate, 0),
      experiments: [...runs.values()].map(({ state, durable, matchingReference, mismatches }) => ({
        manifest: state.manifest, lifecycle: state.lifecycle, results: [...state.results.values()],
        durableChunks: [...durable],
        parity: { matchedChunks: matchingReference ? state.results.size : null, mismatches },
      })),
      manifest: run?.state.manifest, lifecycle: run?.state.lifecycle, results, byPeer, seconds,
      leases: run?.state.leases(Date.now()) ?? [], storageStatus, storageEnabled, localStorageStatus, clearingCache,
      durableChunks: [...(run?.durable ?? [])], recoveredChunks: [...(run?.recovered ?? [])],
      locallyRecoveredChunks: [...(run?.locallyRecovered ?? [])],
      durableManifest: run?.storedManifest ?? false,
      locallyExecuted: run?.executed.length ?? 0, executedChunks: run?.executed ?? [],
      matchedChunks: run?.matchingReference ? results.length : null, mismatches: run?.mismatches ?? 0,
      duplicates: run?.duplicates ?? 0, done: run?.end != null, claimsIssued: run?.claimsIssued ?? 0,
      sync: mesh?.sync, rejected: previousRejected + (mesh?.rejected ?? 0),
      runSimsPerSec: seconds > 0 ? totalSims / seconds : 0,
      ...compute?.status(),
    };
  }

  function accept(run, message) {
    if (!run.state.results.has(message.chunk_index) && run.matchingReference) {
      const expected = reference.results[message.chunk_index];
      if (!expected || expected.digest !== message.digest ||
          Object.entries(message.summary).some(([key, value]) => expected[key] !== value)) {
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

  async function apply(message, source) {
    if (message.type === "manifest") {
      const state = await ManifestState.create(message, authority);
      const previous = replica.get(message.id);
      if (previous) {
        if (!sameManifest(previous.manifest, state.manifest)) throw new Error("manifest_conflict");
        return false;
      }
      replica.set(message.id, state);
      const run = {
        state, start: performance.now(), executed: [], duplicates: 0, mismatches: 0, claimsIssued: 0,
        durable: new Set(), recovered: new Set(), locallyRecovered: new Set(),
        matchingReference: message.workload !== "tactical_self_play" && reference &&
          Object.keys(reference.manifest).every((key) => key === "id" || reference.manifest[key] === message[key]),
      };
      runs.set(message.id, run);
      selectedId ??= message.id;
      if (computeEngine && !source) save(message);
      if (source !== "local") await remember(message, run);
      return true;
    }
    const run = runs.get(message.manifest_id);
    if (!run) return false;
    if (message.type === "claim") return run.state.claim(message, Date.now());
    const applied = message.type === "lifecycle" ? await run.state.updateLifecycle(message) : accept(run, message);
    if (applied) {
      if (computeEngine && !source) save(message);
      if (source !== "local") await remember(message, run);
    }
    return applied;
  }

  async function remember(message, { state }) {
    const cached = cachedManifests;
    const messages = [message];
    if (message.type !== "manifest" && !cached.has(state.manifest.id)) {
      messages.unshift(state.manifest);
      if (message.type === "result" && state.lifecycle.revision > 0) messages.push(state.lifecycle);
    }
    try {
      await localStore.persist(...messages);
      cached.add(state.manifest.id);
      if (cached === cachedManifests) localStorageStatus = "Browser cache active for this room and public key.";
    } catch (reason) {
      if (cached === cachedManifests) localStorageStatus = `Browser cache write failed: ${reason.message}`;
    }
  }

  async function clearLocalCache() {
    if (!localStore || busy || clearingCache) return;
    clearingCache = true;
    cachedManifests = new Set();
    notify();
    try {
      await localStore.clear();
      localStorageStatus = "Browser cache cleared for this room and public key.";
    } catch (reason) {
      localStorageStatus = `Browser cache could not be cleared: ${reason.message}`;
    } finally {
      clearingCache = false;
      notify();
    }
  }

  function save(message) {
    const key = message.id ?? `${message.manifest_id}/${message.chunk_index ?? "lifecycle"}`;
    pending.set(key, message);
  }

  async function restore(messages, source, initial = false) {
    const ordered = [...messages.filter(({ type }) => type === "manifest"),
      ...messages.filter(({ type }) => type !== "manifest")];
    for (const message of ordered) {
      const run = runs.get(message.manifest_id);
      if (message.type !== "manifest" && !run) continue;
      if (source === "remote" && message.type === "result" && run.durable.has(message.chunk_index)) continue;
      try {
        if (await apply(message, source)) mesh?.broadcast(message);
        if (source === "local") {
          if (message.type === "manifest") cachedManifests.add(message.id);
          if (message.type === "result") run.locallyRecovered.add(message.chunk_index);
          continue;
        }
        if (message.type === "manifest") runs.get(message.id).storedManifest = true;
        if (message.type === "lifecycle") run.storedLifecycle = Math.max(run.storedLifecycle ?? 0, message.revision);
        if (message.type === "result") {
          run.durable.add(message.chunk_index);
          if (initial) run.recovered.add(message.chunk_index);
        }
      } catch (reason) {
        console.warn("Rejected stored swarm message", reason);
      }
    }
  }

  async function refreshStore(initial = false) {
    if (!store || refreshing) return;
    refreshing = true;
    try {
      const messages = await store.load().catch((reason) => {
        storageEnabled = false;
        throw reason;
      });
      storageEnabled = messages !== null;
      if (!storageEnabled) {
        storageStatus = "Durable storage unavailable. Experiments can continue on connected peers.";
        return;
      }
      if (mesh) await mesh.enqueue(() => restore(messages, "remote", initial));
      else await restore(messages, "remote", initial);
      for (const [key, message] of [...pending]) {
        const run = runs.get(message.id ?? message.manifest_id);
        const saved = message.type === "manifest" ? run.storedManifest :
          message.type === "result" ? run.durable.has(message.chunk_index) :
            run.storedLifecycle >= message.revision;
        if (!saved) {
          if (message.type === "result" && run.state.manifest.workload === "tactical_self_play") {
            const local = await localStore.getBlob(message.digest).catch(() => undefined);
            if (local) await store.putBlob(local);
          }
          if (!await store.persist(message)) continue;
        }
        if (pending.get(key) === message) pending.delete(key);
        if (message.type === "manifest") run.storedManifest = true;
        if (message.type === "result") run.durable.add(message.chunk_index);
      }
      storageStatus = "Durable store checked.";
    } catch (reason) {
      storageStatus = reason.message;
    } finally {
      refreshing = false;
      notify();
    }
  }

  async function drainMesh() {
    if (!mesh) return;
    const closing = mesh;
    mesh = undefined;
    previousRejected += closing.rejected;
    closing.close();
    await closing.enqueue(() => {});
  }

  function openMesh() {
    mesh = new MeshRoom({
      ...settings, replica, apply, rates: () => computeEngine ? compute.rates() : [],
      hello: {
        peer_id: peerId, workers: computeEngine ? compute.count : 0,
        runtime: computeEngine ? "popcorn" : "control_plane", engine_version: computeEngine ?? null,
      },
      onChange: () => { notify(); compute?.schedule(); },
      onError: (reason) => { error = reason.message; notify(); },
    });
    notify();
  }

  async function connect(input) {
    if (busy || authority) return;
    busy = true;
    error = "";
    notify();
    try {
      const target = input.room || defaultRoom;
      if (!validRoom(target)) throw new Error("Use letters, digits, hyphens, or underscores for the room name.");
      const resolved = await roomSettings(input.signaling, target, input.ice, defaults);
      const publicKey = input.admin.trim();
      let access;
      if (workerInvite) {
        const pin = publicKey || savedRoomPin(resolved.url.origin, target);
        if (!pin) throw new Error(`Open a worker invite to join ${target}.`);
        access = { pin: await pinAuthority(target, pin) };
      } else {
        access = await roomCredentials(resolved.url.origin, target, publicKey);
      }
      settings = resolved;
      authority = access.pin;
      credentials = access.privateKey ? access : undefined;
      rememberRoomPin(resolved.url.origin, authority);
      localStorage.setItem(iceKey(input.signaling, target), input.ice);
      const page = new URL(location.href);
      page.searchParams.set("room", target);
      page.searchParams.set("admin", authority.publicHex);
      page.searchParams.delete("manual");
      if (input.signaling !== defaults.originSignaling) page.searchParams.set("signaling", input.signaling);
      else page.searchParams.delete("signaling");
      history.replaceState(null, "", page);
      store = new DurableRoom(resolved.url, authority);
      localStore = new LocalStore(authority);
      await referencePromise;
      try {
        await restore(await localStore.load(), "local");
        localStorageStatus = "Browser cache active for this room and public key.";
      } catch (reason) {
        localStorageStatus = `Browser cache unavailable: ${reason.message}`;
      }
      await refreshStore(true);
      if (workerInvite) await start(2);
      if (!mesh) openMesh();
      timer = setInterval(() => void refreshStore(), 1000);
    } catch (reason) {
      error = reason.message;
    } finally {
      busy = false;
      notify();
    }
  }

  async function start(count) {
    if (initializing || compute || !settings || (busy && !workerInvite)) return;
    if (!Number.isInteger(count) || count < 1 || count > 8) return;
    error = "";
    initializing = true;
    notify();
    try {
      const loadedReference = await referencePromise;
      if (!loadedReference) throw new Error("The native reference is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required.");
      const { createCompute } = await import("./compute.js");
      const runner = createCompute({
        count, peerId, runs, room: () => computeEngine ? mesh : undefined,
        store, localStore, remoteStorage: () => storageEnabled,
        provider: params.get("provider") === "webgpu" ? "webgpu" : "wasm",
        reference: loadedReference,
        acceptResult: async (message) => {
          if (await apply(message)) void refreshStore();
        },
        onChange: notify,
        onError: (reason) => { void stop().then(() => { error = reason.message; notify(); }); },
      });
      compute = runner;
      const version = await runner.boot();
      await drainMesh();
      computeEngine = version;
      for (const run of runs.values()) {
        if (!run.storedManifest) save(run.state.manifest);
        if (run.state.lifecycle.revision > 0) save(run.state.lifecycle);
        for (const result of run.state.results.values()) {
          if (!run.durable.has(result.chunk_index)) save(result);
        }
      }
      openMesh();
      void refreshStore();
    } catch (reason) {
      compute?.close();
      compute = undefined;
      error = reason.message;
    } finally {
      initializing = false;
      notify();
    }
  }

  async function stop() {
    if (initializing || !compute) return;
    compute.close();
    compute = undefined;
    computeEngine = undefined;
    await drainMesh();
    openMesh();
  }

  async function publish(type, body) {
    if (!mesh || !credentials || busy || initializing) return false;
    busy = true;
    error = "";
    notify();
    try {
      const channel = mesh;
      await channel.enqueue(async () => {
        const message = await signAdmin(type, body, authority.room, credentials.privateKey);
        if (!await apply(message)) return;
        channel.broadcast(message);
        save(message);
        if (message.type === "manifest") selectedId = message.id;
      });
      void refreshStore();
      return true;
    } catch (reason) {
      error = reason.message;
      return false;
    } finally {
      busy = false;
      notify();
    }
  }

  function launch(fields) {
    const engine_version = snapshot().engineVersion;
    if (!engine_version) return;
    lastLaunch = Math.max(Date.now(), lastLaunch + 1);
    return publish("manifest", { id: experimentId(lastLaunch), engine_version, ...fields });
  }

  function lifecycle(id, status) {
    const run = runs.get(id);
    if (!run || run.end || run.state.lifecycle.status === "canceled") return;
    return publish("lifecycle", { manifest_id: id, status, revision: run.state.lifecycle.revision + 1 });
  }

  function invite() {
    if (!authority) return "";
    const link = new URL("/", location.origin);
    link.searchParams.set("mode", "worker");
    link.searchParams.set("room", authority.room);
    link.searchParams.set("admin", authority.publicHex);
    if (!defaults.hosted || settings.url.origin !== defaults.originSignaling) {
      link.searchParams.set("signaling", settings.url.origin);
    }
    return link.href;
  }

  async function importKey(file) {
    try {
      if (!file || file.size > 4096) throw new Error("Invalid admin key backup.");
      const imported = await importBackup(JSON.parse(await file.text()));
      const { pin } = imported;
      if (!authority || pin.room !== authority.room || pin.publicHex !== authority.publicHex) {
        throw new Error("The backup does not match this room’s public key.");
      }
      localStorage.setItem(keyStorage(settings.url.origin, pin.room), JSON.stringify(await exportBackup(imported)));
      credentials = imported;
      error = "";
    } catch (reason) {
      error = reason.message;
    }
    notify();
  }

  function select(id) {
    if (!runs.has(id)) return;
    selectedId = id;
    notify();
  }

  function inspect(manifestId, chunkIndex, seed) {
    const operation = replays.then(async () => {
      if (closed || !store) throw new Error("The room is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required for replay.");
      const state = runs.get(manifestId)?.state;
      const result = state?.results.get(chunkIndex);
      if (!result) throw new Error("This chunk has no verified result.");
      if (!replay) {
        const moduleUrl = "/replay.mjs";
        const { ReplayWorker } = await import(/* @vite-ignore */ moduleUrl);
        if (closed) throw new Error("The room is unavailable.");
        replay = new ReplayWorker();
      }
      const provider = params.get("provider") === "webgpu" ? "webgpu" : "wasm";
      const readExperience = async (digest) => {
        const local = await localStore.getBlob(digest).catch(() => undefined);
        if (local) return local;
        if (storageEnabled) return readBlob(store.base, digest);
        throw new Error("This experience is stored in the browser that ran it. Open the experiment there to inspect this seed.");
      };
      return replay.inspect(store.base, state.manifest, result, seed, provider, readExperience);
    });
    replays = operation.catch(() => {});
    return operation;
  }

  addEventListener("pagehide", (event) => {
    if (event.persisted) return;
    closed = true;
    replay?.close();
    clearInterval(timer);
    compute?.close();
    mesh?.close();
  });

  return {
    snapshot, connect, start, stop, launch, lifecycle, invite, select, inspect, importKey, clearLocalCache,
    backup: () => exportBackup(credentials),
    diagnostics: async () => ({
      ...snapshot(), paths: await mesh?.rtc.paths() ?? [], connections: mesh?.rtc.connections() ?? [],
    }),
  };
}
