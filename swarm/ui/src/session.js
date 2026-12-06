import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "../../web/campaign_model.mjs";
import { DurableRoom } from "../../web/durable_room.mjs";
import { decodeBrowserModel, encodeBrowserModel } from "../../web/browser_model.mjs";
import { PeerBlobs } from "../../web/peer_blobs.mjs";
import { freshWeights } from "../../web/tactical_trainer.mjs";
import { defaultArchitecture, tacticalSchemaFor } from "../../web/tactical_schema.mjs";
import { LocalStore } from "../../web/local_store.mjs";
import { defaultRoom, MeshRoom, rememberRoomPin, roomDefaults, roomSettings, savedRoomPin } from "../../web/mesh_room.mjs";
import { evalId, ManifestState, learnedWorkload, pinAuthority, roundId, sameManifest, signAdmin, validRoom } from "../../web/protocol.mjs";
import { exportBackup, importBackup, keyStorage, roomCredentials } from "./authority.js";
import { modelRetentionRounds, needsModelBytes, obsoleteBlobs, tacticalReplayRounds } from "./blob_retention.js";
import { deferAdvance, resetAdvance } from "./learning_retry.js";
import { experimentId } from "./metrics.js";
import { workerSlots } from "./worker_slots.js";

const prefetchLimit = 3;
const prefetchStartTimeout = 15_000;
const modelRetryMs = 5000;

const params = new URLSearchParams(location.search);
export const workerInvite = params.get("mode") === "worker" || location.pathname === "/swarm.html";
export const manual = params.get("manual") === "1";
export const initialWorkerSlots = workerSlots(navigator, params.get("workers"));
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
  let peerBlobs;
  const offeredBlobs = new Set();
  const learnedModels = new Map();
  const latestCached = new Set();
  const trainedRounds = new Map();
  let pruneAt = Infinity;
  let pruning = false;
  let latestRequest;
  let nextLatestAt = 0;
  const pendingPrefetch = new Set();
  let prefetching = new Set();
  let nextPrefetchAt = 0;
  let learning;
  let cancelTraining;
  const cachedManifests = new Set();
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
  let launching = false;
  let refreshing = false;
  let timer;
  let notification;
  let storageStatus = "Checking durable storage…";
  let error = "";
  let selectedId;
  let previousRejected = 0;
  let lastLaunch = 0;

  const referencePromise = fetch("/swarm-reference.json").then(async (response) => {
    if (!response.ok) throw new Error(`Native reference returned HTTP ${response.status}`);
    const loaded = await response.json();
    if (!/^[a-f0-9]{64}$/.test(loaded?.manifest?.engine_version)) {
      throw new Error("The native reference has no valid engine version.");
    }
    reference = loaded;
    notify();
    return reference;
  }).catch((reason) => { error = reason.message; notify(); });

  function notify() {
    if (closed || notification !== undefined) return;
    notification = setTimeout(() => {
      notification = undefined;
      onChange();
    }, 32);
  }

  function revisions() {
    return [...learnedModels.values()].sort(newestFirst);
  }

  const newestFirst = (a, b) => b.series.localeCompare(a.series) || b.round - a.round;

  function snapshot() {
    const now = performance.now();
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
    const seconds = run ? ((run.end ?? now) - run.start) / 1000 : 0;
    const totalSims = results.reduce((sum, { summary }) => sum + summary.count, 0);
    return {
      peerId, room: authority?.room ?? initialSettings.room, publicKey: authority?.publicHex,
      joined: mesh?.joined ?? false, connected: mesh?.ready.size ?? 0,
      runtime: workers ? "popcorn" : "control_plane", workers, initializing, busy: busy || launching, error,
      canSign: Boolean(mesh && credentials), hasBackup: Boolean(credentials), selectedId,
      engineVersion: reference?.manifest.engine_version, engineMismatch: mesh?.engineMismatch,
      source: peers.length ? "live" : "stale/store-only", compute: peers, chunkCounts,
      activeWorkers: peers.reduce((sum, peer) => sum + peer.workers, 0),
      simsPerSec: peers.flatMap(({ slotSimsPerSec }) => slotSimsPerSec).reduce((sum, rate) => sum + rate, 0),
      trainingStatus: learning && runs.get(learning.run.state.manifest.id) === learning.run
        ? learning.status : run?.advanceStatus,
      learnedModels: revisions(),
      experiments: [...runs.values()].map(({ state, durable, matchingReference, mismatches, modelBytes, trainingError,
        observedLive, start, end }) => ({
        manifest: state.manifest, lifecycle: state.lifecycle, results: [...state.results.values()],
        training: state.training, modelReady: Boolean(modelBytes), trainingError,
        elapsedSeconds: observedLive ? ((end ?? now) - start) / 1000 : null,
        durableChunks: [...durable],
        parity: { matchedChunks: matchingReference ? state.results.size : null, mismatches },
      })),
      manifest: run?.state.manifest, lifecycle: run?.state.lifecycle, results, byPeer, seconds,
      leases: run?.state.leases(Date.now()) ?? [], storageStatus, storageEnabled, localStorageStatus, clearingCache,
      canClearCache: canClearLocalCache(),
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

  async function apply(message, source, cache, receivedAt = Date.now()) {
    const observedLive = !source && !mesh?.applyingSync;
    if (message.type === "manifest") {
      if (message.engine_version !== reference.manifest.engine_version) throw new Error("engine_version_mismatch");
      const state = await ManifestState.create(message, authority);
      const previous = replica.get(message.id);
      if (previous) {
        if (!sameManifest(previous.manifest, state.manifest)) throw new Error("manifest_conflict");
        return false;
      }
      replica.set(message.id, state);
      const run = {
        state, start: performance.now(), observedLive, executed: [], duplicates: 0, mismatches: 0, claimsIssued: 0,
        durable: new Set(), recovered: new Set(), locallyRecovered: new Set(),
        matchingReference: !learnedWorkload(message.workload) && (message.ascension ?? 0) === 0 && reference &&
          Object.keys(reference.manifest).every((key) => key === "id" || reference.manifest[key] === message[key]),
      };
      runs.set(message.id, run);
      if (learnedWorkload(message.workload)) {
        offeredBlobs.add(message.model_revision);
        considerPruning(message);
      }
      selectedId ??= message.id;
      if (computeEngine && !source) save(message);
      if (source !== "local") await remember(message, run, cache);
      return true;
    }
    const run = runs.get(message.manifest_id);
    if (!run) return false;
    if (message.type === "claim") return run.state.claim(message, receivedAt);
    const applied = message.type === "lifecycle" ? await run.state.updateLifecycle(message) :
      message.type === "training" ? await run.state.acceptTraining(message) : accept(run, message);
    if (message.type === "result" && learnedWorkload(run.state.manifest.workload)) {
      if (applied || !source) offeredBlobs.add(message.digest);
      considerPruning(run.state.manifest);
      if (applied && message.peer_id !== peerId) queuePrefetch(message.digest);
    }
    if (applied) {
      if (!needsModelBytes(run)) run.modelBytes = undefined;
      if (message.type === "result" && !observedLive) run.observedLive = false;
      if (message.type === "training") {
        rememberTraining(run.state.manifest);
        resetAdvance(run);
        run.trainingError = undefined;
        const { series_id: series, round, workload, width, heads, layers } = run.state.manifest;
        const { model_revision: digest, optimizer_steps: step } = message;
        const candidate = {
          digest, step, series, round, workload, width, heads, layers, strategicStep: message.strategic_optimizer_steps,
        };
        const previous = learnedModels.get(digest);
        offeredBlobs.add(digest);
        if (message.analytics_revision) offeredBlobs.add(message.analytics_revision);
        if (!previous || newestFirst(candidate, previous) < 0) learnedModels.set(digest, candidate);
      }
      if (computeEngine && !source) save(message);
      if (source !== "local") await remember(message, run, cache);
    }
    return applied;
  }

  async function remember(message, { state }, cache) {
    const messages = cache?.messages ?? [];
    const id = state.manifest.id;
    if (message.type !== "manifest" && !cachedManifests.has(id) && !cache?.manifests.has(id)) {
      messages.push(state.manifest);
      cache?.manifests.add(id);
      if (message.type === "result" && state.lifecycle.revision > 0) messages.push(state.lifecycle);
    }
    if (message.type === "manifest") cache?.manifests.add(id);
    messages.push(message);
    if (!cache) await persistCached(messages);
  }

  async function persistCached(messages) {
    if (!messages.length) return;
    try {
      await localStore.persist(messages);
      for (const message of messages) {
        if (message.type === "manifest") cachedManifests.add(message.id);
      }
      localStorageStatus = "Browser cache active for this room, public key, and engine.";
    } catch (reason) {
      localStorageStatus = `Browser cache write failed: ${reason.message}`;
    }
  }

  function considerPruning(manifest) {
    const latest = trainedRounds.get(manifest.series_id) ?? 0;
    if (manifest.round <= latest - Math.min(modelRetentionRounds, tacticalReplayRounds(manifest))) {
      pruneAt = Math.min(pruneAt, Date.now());
    }
  }

  function rememberTraining({ series_id, round }) {
    trainedRounds.set(series_id, Math.max(trainedRounds.get(series_id) ?? 0, round));
    pruneAt = Math.min(pruneAt, Date.now());
  }

  async function pruneBlobs() {
    if (pruning || clearingCache || mesh?.applyingSync || Date.now() < pruneAt) return;
    pruneAt = Infinity;
    const obsolete = obsoleteBlobs(runs.values(), trainedRounds).filter((digest) => offeredBlobs.has(digest));
    if (!obsolete.length) return;
    pruning = true;
    for (const digest of obsolete) offeredBlobs.delete(digest);
    try {
      await localStore.deleteBlobs(obsolete);
      for (const digest of obsolete) {
        if (offeredBlobs.has(digest)) continue;
        learnedModels.delete(digest);
        latestCached.delete(digest);
      }
      for (const run of runs.values()) {
        if (!offeredBlobs.has(run.state.manifest.model_revision)) run.modelBytes = undefined;
      }
    } catch (reason) {
      if (clearingCache) return;
      for (const digest of obsolete) offeredBlobs.add(digest);
      pruneAt = Date.now() + 30_000;
      localStorageStatus = `Browser cache pruning failed: ${reason.message}`;
    } finally {
      pruning = false;
      notify();
    }
  }

  function canClearLocalCache() {
    return Boolean(mesh && !busy && !launching && !initializing && !clearingCache && !learning && !refreshing);
  }

  async function clearLocalCache() {
    if (!canClearLocalCache()) return;
    clearingCache = true;
    notify();
    try {
      replay?.close();
      replay = undefined;
      await mesh.enqueue(async () => {
        peerBlobs.close();
        latestRequest = undefined;
        nextLatestAt = 0;
        latestCached.clear();
        pendingPrefetch.clear();
        prefetching = new Set();
        nextPrefetchAt = 0;
        replica.clear();
        runs.clear();
        pending.clear();
        learnedModels.clear();
        offeredBlobs.clear();
        trainedRounds.clear();
        pruneAt = Infinity;
        selectedId = undefined;
        await localStore.clear();
        cachedManifests.clear();
        localStorageStatus = "Browser cache cleared for this room, public key, and engine.";
      });
    } catch (reason) {
      localStorageStatus = `Browser cache could not be cleared: ${reason.message}`;
    } finally {
      await drainMesh();
      peerBlobs = createPeerBlobs();
      clearingCache = false;
      if (!closed) openMesh();
    }
  }

  function save(message) {
    if (store?.unavailable) return;
    if (learnedWorkload(runs.get(message.id ?? message.manifest_id)?.state.manifest.workload)) return;
    const key = message.id ?? `${message.manifest_id}/${message.chunk_index ?? "lifecycle"}`;
    pending.set(key, message);
  }

  async function restore(messages, source, initial = false) {
    const ordered = [...messages.filter(({ type, engine_version }) =>
      type === "manifest" && engine_version === reference.manifest.engine_version),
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
    if (!store || store.unavailable || refreshing || clearingCache || params.get("storage") === "off") return;
    refreshing = true;
    notify();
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
        if (!run) continue;
        const saved = message.type === "manifest" ? run.storedManifest :
          message.type === "result" ? run.durable.has(message.chunk_index) :
            run.storedLifecycle >= message.revision;
        if (!saved) {
          if (!await store.persist(message)) {
            if (store.unavailable) return;
            continue;
          }
        }
        if (pending.get(key) === message) pending.delete(key);
        if (message.type === "manifest") run.storedManifest = true;
        if (message.type === "result") run.durable.add(message.chunk_index);
      }
      storageStatus = "Durable store checked.";
    } catch (reason) {
      storageStatus = reason.message;
    } finally {
      if (store.unavailable) {
        storageEnabled = false;
        storageStatus = "Durable storage unavailable. Experiments can continue on connected peers.";
        pending.clear();
      }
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
      ...settings, replica,
      apply: (message, cache, receivedAt) => !clearingCache && apply(message, undefined, cache, receivedAt),
      persistSync: persistCached, blobs: peerBlobs, rates: () => computeEngine ? compute.rates() : [],
      hello: {
        peer_id: peerId, workers: computeEngine ? compute.count : 0,
        runtime: computeEngine ? "popcorn" : "control_plane", engine_version: reference.manifest.engine_version,
      },
      onChange: () => { notify(); compute?.schedule(); },
      onError: (reason) => { error = reason.message; notify(); },
      onPeerReady: () => {
        for (const run of runs.values()) {
          resetAdvance(run);
          run.nextModelAt = 0;
        }
        pumpPrefetch();
      },
    });
    notify();
  }

  function createPeerBlobs() {
    return new PeerBlobs(localStore, () => mesh?.blobPeers() ?? [], (digest) => offeredBlobs.has(digest));
  }

  async function connect(input) {
    if (busy || authority) return;
    busy = true;
    error = "";
    notify();
    try {
      const target = input.room || defaultRoom;
      if (!validRoom(target)) throw new Error("Use letters, digits, hyphens, or underscores for the room name.");
      const loadedReference = await referencePromise;
      if (!loadedReference) throw new Error("The native reference is unavailable.");
      const resolved = roomSettings(input.signaling, target, input.ice, defaults);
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
      store = new DurableRoom(resolved.url, authority, loadedReference.manifest.engine_version);
      localStore = new LocalStore({ ...authority, engineVersion: loadedReference.manifest.engine_version });
      peerBlobs = createPeerBlobs();
      if (params.get("storage") === "off") storageStatus = "Peer storage only.";
      try {
        await localStore.prune();
        await restore(await localStore.load(), "local");
        await pruneBlobs();
        localStorageStatus = "Browser cache active for this room, public key, and engine.";
      } catch (reason) {
        localStorageStatus = `Browser cache unavailable: ${reason.message}`;
      }
      await refreshStore(true);
      if (workerInvite) await start(initialWorkerSlots.count);
      if (!mesh) openMesh();
      timer = setInterval(() => {
        void refreshStore();
        void pruneBlobs();
        tickLearning();
      }, 1000);
    } catch (reason) {
      error = reason.message;
    } finally {
      busy = false;
      notify();
    }
  }

  async function start(count) {
    if (initializing || compute || !settings || clearingCache || (busy && !workerInvite)) return;
    if (!Number.isInteger(count) || count < 1 || count > initialWorkerSlots.max) return;
    error = "";
    initializing = true;
    notify();
    try {
      const loadedReference = await referencePromise;
      if (!loadedReference) throw new Error("The native reference is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required.");
      const { createCompute } = await import("./compute.js");
      const runner = createCompute({
        count, peerId, runs, room: () => computeEngine && !clearingCache ? mesh : undefined,
        localStore,
        reference: loadedReference,
        acceptResult: (message) => mesh?.enqueue(async () => {
          if (!clearingCache && await apply(message)) void refreshStore();
        }),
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
    if (initializing || clearingCache || !compute) return;
    compute.close();
    compute = undefined;
    computeEngine = undefined;
    await drainMesh();
    openMesh();
  }

  async function publish(type, body) {
    if (!mesh || !credentials || busy || initializing || clearingCache) return false;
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
        if (message.type === "manifest" && message.phase !== "eval" && !(message.round > 1)) selectedId = message.id;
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

  async function launch({ rounds, starting, ...fields }) {
    const engine_version = snapshot().engineVersion;
    if (!engine_version || launching || busy || clearingCache) return;
    lastLaunch = Math.max(Date.now(), lastLaunch + 1);
    const id = experimentId(lastLaunch);
    if (!learnedWorkload(fields.workload)) return publish("manifest", { id, engine_version, ...fields });
    launching = true;
    error = "";
    notify();
    try {
      const campaign = fields.workload === "campaign_self_play";
      const campaignSettings = campaign ? { character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3 } : {};
      let architecture = {
        width: fields.width ?? defaultArchitecture.width,
        heads: fields.heads ?? defaultArchitecture.heads,
        layers: fields.layers ?? defaultArchitecture.layers,
      };
      const settings = {
        ascension: 0, learning_rate: 0.003, eval_runs: campaign ? 8 : 16, eval_start_seed: 1_000_000,
        ...campaignSettings, ...fields,
      };
      if (Object.hasOwn(settings, "label")) settings.label = settings.label.trim();
      let model_revision;
      if (starting === "fresh") {
        const schema = campaign ? campaignSchemaFor(architecture) : tacticalSchemaFor(architecture);
        const bytes = campaign ? freshCampaignModel(fields.start_seed, schema) :
          encodeBrowserModel(freshWeights(schema, fields.start_seed), undefined, schema);
        model_revision = await localStore.putBlob(bytes);
      } else {
        const revision = starting === "latest" ? revisions().find(({ workload }) => workload === fields.workload) :
          learnedModels.get(starting);
        if (revision?.workload !== fields.workload) throw new Error("Choose a learned revision for this workload.");
        await loadLearnedModel(revision);
        model_revision = revision.digest;
        const { width, heads, layers } = revision;
        architecture = { width, heads, layers };
      }
      return await publish("manifest", {
        ...settings, ...architecture, id: roundId(id, 1), engine_version, round: 1, rounds, series_id: id,
        phase: "train", model_revision,
      });
    } catch (reason) {
      error = reason.message;
      return false;
    } finally {
      launching = false;
      notify();
    }
  }

  async function loadLearnedModel(revision) {
    const { digest, step, strategicStep, workload } = revision;
    const bytes = await peerBlobs.get(digest);
    const model = workload === "campaign_self_play" ? decodeCampaignModel(bytes, campaignSchemaFor(revision)) :
      { tactical: decodeBrowserModel(bytes, tacticalSchemaFor(revision)) };
    if (model.tactical.optimizer.step !== step || model.strategic?.optimizer.step !== strategicStep) {
      throw new Error("Model Adam state differs from the signed training report.");
    }
  }

  function cacheLatestRevision() {
    if (!mesh?.ready.size || latestRequest || clearingCache || Date.now() < nextLatestAt) return;
    const latest = new Map();
    for (const revision of revisions()) {
      if (!latest.has(revision.workload)) latest.set(revision.workload, revision);
    }
    const missing = [...latest.values()].filter(({ digest }) => !latestCached.has(digest));
    if (!missing.length) return;
    const request = Promise.allSettled(missing.map(async (revision) => {
      await loadLearnedModel(revision);
      if (latestRequest === request && offeredBlobs.has(revision.digest)) latestCached.add(revision.digest);
    })).finally(() => {
      if (latestRequest === request) {
        latestRequest = undefined;
        nextLatestAt = Date.now() + modelRetryMs;
      }
    });
    latestRequest = request;
  }

  function queuePrefetch(digest) {
    if (credentials && !prefetching.has(digest)) pendingPrefetch.add(digest);
  }

  function pumpPrefetch() {
    if (!mesh?.ready.size || clearingCache || closed || !credentials || pruning || Date.now() < nextPrefetchAt) return;
    const active = prefetching;
    while (active.size < prefetchLimit && pendingPrefetch.size) {
      const digest = pendingPrefetch.values().next().value;
      pendingPrefetch.delete(digest);
      if (!offeredBlobs.has(digest)) continue;
      active.add(digest);
      void peerBlobs.get(digest, { startTimeoutMs: prefetchStartTimeout }).then(() => {
        if (prefetching !== active || closed) return;
        for (const run of runs.values()) {
          if (run.waitingForExperience === digest) resetAdvance(run);
        }
      }).catch((reason) => {
        if (prefetching !== active || closed) return;
        if (reason.name === "QuotaExceededError") {
          pendingPrefetch.add(digest);
          nextPrefetchAt = Date.now() + modelRetryMs;
          localStorageStatus = reason.message;
          notify();
        }
      }).finally(() => {
        active.delete(digest);
        if (prefetching === active) pumpPrefetch();
      });
    }
  }

  function prepareModel(run) {
    if (run.modelBytes || run.loadingModel || Date.now() < (run.nextModelAt ?? 0)) return;
    run.loadingModel = peerBlobs.get(run.state.manifest.model_revision).then((bytes) => {
      if (closed || runs.get(run.state.manifest.id) !== run || !needsModelBytes(run)) return;
      run.modelBytes = bytes;
      notify();
      compute?.schedule();
    }).catch((reason) => {
      run.nextModelAt = Date.now() + modelRetryMs;
      console.warn("Self-play model pending", reason);
    }).finally(() => {
      run.loadingModel = undefined;
    });
  }

  function train(model, chunks, manifest) {
    const { start_seed: seed, round, workload } = manifest;
    const worker = new Worker("/train_worker.mjs", { type: "module" });
    return new Promise((resolve, reject) => {
      cancelTraining = reject;
      worker.onerror = (event) => reject(new Error(event.message));
      worker.onmessageerror = () => reject(new Error("Invalid self-play training response"));
      worker.onmessage = ({ data }) => {
        if (data.epoch) {
          const brain = workload === "campaign_self_play" ? `${data.brain} ` : "";
          learning.status = `Training Round ${round} → ${brain}epoch ${data.epoch}/3 (loss ${data.loss.toFixed(4)})`;
          notify();
        } else if (data.error) {
          reject(new Error(data.error));
        } else {
          resolve(data);
        }
      };
      const modelCopy = new Uint8Array(model).slice().buffer;
      worker.postMessage({ model: modelCopy, chunks, seed, manifest }, [
        modelCopy, ...chunks.map(({ bytes }) => bytes.buffer),
      ]);
    }).finally(() => {
      worker.terminate();
      cancelTraining = undefined;
    });
  }

  async function advance(run) {
    const { state } = run;
    const { id, series_id, round, rounds, start_seed, chunk_count, chunk_size, eval_runs, eval_start_seed } = state.manifest;
    const current = () => !closed && !clearingCache && runs.get(id) === run;
    learning = { run, status: `Gathering experience for Round ${round}…` };
    run.trainingError = undefined;
    run.waitingForExperience = undefined;
    notify();
    try {
      if (!state.training) {
        const chunks = [];
        for (let number = Math.max(1, round - tacticalReplayRounds(state.manifest) + 1); number <= round; number++) {
          const previous = runs.get(roundId(series_id, number))?.state;
          if (!previous || previous.results.size !== previous.manifest.chunk_count) {
            deferAdvance(run, Date.now(), `Waiting for Round ${number} results`);
            return;
          }
          for (const result of [...previous.results.values()].sort((a, b) => a.chunk_index - b.chunk_index)) {
            const bytes = await localStore.getBlob(result.digest);
            if (!current()) return;
            if (!bytes) {
              run.waitingForExperience = result.digest;
              deferAdvance(run, Date.now(), `Waiting for experience ${result.digest.slice(0, 8)}`);
              queuePrefetch(result.digest);
              pumpPrefetch();
              return;
            }
            const copy = bytes instanceof ArrayBuffer ? new Uint8Array(bytes) : bytes.slice();
            chunks.push({ bytes: copy, manifest: previous.manifest, result });
          }
        }
        if (!current() || !needsModelBytes(run)) return;
        learning.status = `Training Round ${round} → epoch 1/3`;
        notify();
        const { bytes, analyticsBytes, ...report } = await train(run.modelBytes, chunks, state.manifest);
        if (!current()) return;
        const model_revision = await localStore.putBlob(bytes);
        if (analyticsBytes) report.analytics_revision = await localStore.putBlob(analyticsBytes);
        if (!current()) return;
        if (!await publish("training", { manifest_id: id, model_revision, ...report })) throw new Error(error || "Training report pending");
      }
      const { type, protocol_version, room, signature, created_at, ...fields } = state.manifest;
      const next = { ...fields, model_revision: state.training.model_revision };
      const evaluation = evalId(series_id, round);
      if (current() && eval_runs && !runs.has(evaluation)) {
        if (!await publish("manifest", {
          ...next, id: evaluation, phase: "eval", start_seed: eval_start_seed, chunk_size: 1, chunk_count: eval_runs,
        })) throw new Error(error || "Evaluation manifest pending");
      }
      const nextRound = roundId(series_id, round + 1);
      if (current() && round < rounds && !runs.has(nextRound)) {
        if (!await publish("manifest", {
          ...next, id: nextRound, round: round + 1, start_seed: start_seed + chunk_count * chunk_size,
        })) throw new Error(error || "Next round manifest pending");
      }
      if (current()) resetAdvance(run);
    } catch (reason) {
      if (current()) {
        run.trainingError = reason.message;
        deferAdvance(run, Date.now(), `Round ${round} will retry`);
        console.warn(`Self-play Round ${round}`, reason);
      }
    } finally {
      learning = undefined;
      notify();
    }
  }

  function tickLearning() {
    if (clearingCache || mesh?.applyingSync) return;
    cacheLatestRevision();
    pumpPrefetch();
    const now = Date.now();
    for (const run of runs.values()) {
      const { manifest, lifecycle, training } = run.state;
      if (!learnedWorkload(manifest.workload) || lifecycle.status === "canceled") continue;
      const superseded = manifest.round < (trainedRounds.get(manifest.series_id) ?? 0);
      if (needsModelBytes(run) && (run.end == null || (credentials && !superseded))) prepareModel(run);
      if (manifest.phase !== "train" || superseded || closed || !credentials ||
          busy || launching || initializing || learning || !run.end || now < (run.nextAdvanceAt ?? 0)) continue;

      const { series_id, round, rounds, eval_runs } = manifest;
      const pendingEvaluation = eval_runs && !runs.has(evalId(series_id, round));
      const pendingRound = round < rounds && !runs.has(roundId(series_id, round + 1));
      if (training ? pendingEvaluation || pendingRound : run.modelBytes) void advance(run);
    }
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
    if (params.get("storage") === "off") link.searchParams.set("storage", "off");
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
      for (const run of runs.values()) {
        if (!learnedWorkload(run.state.manifest.workload)) continue;
        for (const { digest } of run.state.results.values()) {
          if (offeredBlobs.has(digest)) queuePrefetch(digest);
        }
      }
      pumpPrefetch();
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

  function inspect(manifestId, chunkIndex, seed, { mode = "playback", signal, onFloor }) {
    async function readBlob(digest) {
      signal.throwIfAborted();
      if (!offeredBlobs.has(digest)) throw new Error("This experience or model is outside the retained replay window.");
      const canceled = Promise.withResolvers();
      const abort = () => canceled.reject(signal.reason);
      signal.addEventListener("abort", abort, { once: true });
      try {
        return await Promise.race([peerBlobs.get(digest), canceled.promise]);
      } finally {
        signal.removeEventListener("abort", abort);
      }
    }

    const operation = replays.then(async () => {
      signal.throwIfAborted();
      if (closed || !store || clearingCache) throw new Error("The room is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required for replay.");
      const state = runs.get(manifestId)?.state;
      const result = state?.results.get(chunkIndex);
      if (!result) throw new Error("This chunk has no verified result.");
      if (!replay) {
        const moduleUrl = "/replay.mjs";
        const { ReplayWorker } = await import(/* @vite-ignore */ moduleUrl);
        if (closed || clearingCache || runs.get(manifestId)?.state !== state) throw new Error("The room is unavailable.");
        replay = new ReplayWorker();
      }
      return replay.inspect(state.manifest, result, seed, readBlob, { mode, signal, onFloor });
    });
    replays = operation.catch(() => {});
    return operation;
  }

  addEventListener("pagehide", (event) => {
    if (event.persisted) return;
    closed = true;
    clearTimeout(notification);
    replay?.close();
    cancelTraining?.(new Error("Swarm session closed"));
    peerBlobs?.close();
    clearInterval(timer);
    compute?.close();
    mesh?.close();
  });

  return {
    snapshot, connect, start, stop, launch, lifecycle, invite, select, inspect, importKey, clearLocalCache,
    loadAnalytics: async (digest) => JSON.parse(new TextDecoder().decode(await peerBlobs.get(digest))),
    backup: () => exportBackup(credentials),
    diagnostics: async () => ({
      ...snapshot(), paths: await mesh?.rtc.paths() ?? [], connections: mesh?.rtc.connections() ?? [],
    }),
  };
}
