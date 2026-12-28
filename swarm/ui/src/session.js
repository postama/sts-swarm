import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "../../web/campaign_model.mjs";
import { inviteLifetimeMs, signInvite } from "../../signaling/invite.mjs";
import { PeerBlobs } from "../../web/peer_blobs.mjs";
import { LocalStore } from "../../web/local_store.mjs";
import { defaultRoom, rememberRoomPin, roomDefaults, roomForbidden, roomSettings, savedRoomPin } from "../../web/room_config.mjs";
import { OtpMesh } from "../../web/otp_mesh.mjs";
import { blobPartBytes, evalId, finalEvalId, maxBlobParts, pinAuthority, roundId, signAdmin, toHex, validRoom } from "../../web/protocol.mjs";
import { sha256 } from "../../web/blobs.mjs";
import { exportBackup, importBackup, keyStorage, roomCredentials, strictRoomCredentials } from "./authority.js";
import {
  compatibleFinalCheckpoints, finalPanelCoverage, finalPanelIssue, planFinalReconciliation,
  prepareExtensionManifest, prepareFinalEvalManifests, prepareLaunchManifest,
} from "./experiment_launch.js";
import { experimentId } from "./metrics.js";
import { workerSlots } from "./worker_slots.js";
import { consumeRejoinWorkers, createEngineUpdateController, fetchEngineMetadata } from "./engine_update.js";

const sessionTarget = "spire_swarm_session";
const prefetchStartTimeout = 15_000;
const modelRetryMs = 5000;

const params = new URLSearchParams(location.search);
export const workerInvite = params.get("mode") === "worker" || location.pathname === "/swarm.html";
export const manual = params.get("manual") === "1";
export const initialWorkerSlots = {
  ...workerSlots(navigator, params.get("workers")),
  suggested: workerSlots(navigator).count,
};
const defaults = roomDefaults(location, params.get("signaling"));
const room = params.get("room") ?? defaultRoom;
const iceKey = (signaling, room) => `spire-ice:${new URL(signaling).origin}/${room}`;
const inviteKey = (origin, room) => `spire-worker-invite:${origin}/${room}`;

export const initialSettings = {
  room, signaling: defaults.signaling, admin: params.get("admin") ?? "",
  ice: localStorage.getItem(iceKey(defaults.signaling, room)) ?? "",
};

function makeRunView(manifest, observedLive) {
  return {
    state: { manifest, results: new Map(), leases: [], reissueChunks: [] },
    start: performance.now(), observedLive, executed: [], duplicates: 0, claimsIssued: 0,
    locallyRecovered: new Set(),
  };
}

function lifecycleView(state) {
  return state.lifecycle.reissue_chunks
    ? { ...state.lifecycle, reissue_chunks: state.reissueChunks }
    : state.lifecycle;
}

function needsModelBytes(run) {
  return run.state.lifecycle.status !== "canceled" &&
    (run.end == null || (run.state.reissueChunks.length > 0) ||
      (run.state.manifest.phase === "train" && !run.state.training));
}

export function createSession(onChange, { mode = "app" } = {}) {
  const observer = mode === "observer";
  const controller = mode === "controller";
  const headless = observer || controller;
  const peerId = crypto.randomUUID();
  const runs = new Map();
  let authorizedSeries = controller ? new Set() : null;
  let pausedSeries = new Set();
  let controllerMutationQueue = Promise.resolve();
  let progressionEnabled = !headless;
  let settings;
  let mesh;
  let localStore;
  let peerBlobs;
  const offeredBlobs = new Set();
  const learnedModels = new Map();
  const finalPanels = new Map();
  const finalConflicts = new Map();
  const latestCached = new Set();
  let latestRequest;
  let nextLatestAt = 0;
  let learnerView;
  let cancelTraining;
  const cachedManifests = new Set();
  let localStorageStatus = "Connect to use the browser cache.";
  let connecting = false;
  let clearingCache = false;
  let authority;
  let credentials;
  let workerToken;
  let adminToken;
  let autoStartCount = !headless && workerInvite ? initialWorkerSlots.count : 0;
  let reconnectAfterUpdate = false;
  let locked = false;
  let engineVersion;
  let expectedEngineVersion;
  let engineUpdate;
  let announcedMesh;
  let rustWasmSha256;
  let schemaSha256;
  let trainerSha256;
  let compute;
  let computeEngine;
  let controlVm;
  let otpStatus;
  let controlFailure;
  let schedulerTicks = 0;
  let lastSchedulerTickAt = null;
  let observerTickTimer;
  let observerTickInFlight = false;
  const stoppedMessage = "The swarm runtime stopped. Reload to reconnect.";
  let unsubscribeSession;
  let projectionWork = Promise.resolve();
  let replay;
  let replays = Promise.resolve();
  const replaySession = new AbortController();
  let closed = false;
  let initializing = false;
  let busy = false;
  let launching = false;
  let notification;
  let error = "";
  let selectedId;
  let previousRejected = 0;
  let prefetchOutcome;
  let lastLaunch = 0;

  const updateStorage = (() => {
    try { return headless ? undefined : globalThis.sessionStorage; } catch { return undefined; }
  })();

  const engineVersionPromise = fetchEngineMetadata().then((loaded) => {
    if (typeof loaded?.engine_version !== "string" || !/^[a-f0-9]{64}$/.test(loaded.engine_version)) {
      throw new Error("Invalid engine version metadata.");
    }
    engineVersion = loaded.engine_version;
    rustWasmSha256 = /^[a-f0-9]{64}$/.test(loaded?.rust_wasm_sha256) ? loaded.rust_wasm_sha256 : undefined;
    schemaSha256 = /^[a-f0-9]{64}$/.test(loaded?.schema_sha256) ? loaded.schema_sha256 : undefined;
    trainerSha256 = /^[a-f0-9]{64}$/.test(loaded?.trainer_sha256) ? loaded.trainer_sha256 : undefined;
    if (!headless) {
      const workers = consumeRejoinWorkers(updateStorage, engineVersion);
      if (workers !== null) {
        reconnectAfterUpdate = true;
        autoStartCount = Math.min(workers, initialWorkerSlots.max);
      }
    }
    engineUpdate = createEngineUpdateController({
      currentVersion: engineVersion,
      autoReload: !headless,
      storage: updateStorage,
      announce: announceUpdate,
      async beginDrain() {
        progressionEnabled = false;
        await Promise.all([
          compute?.drain(),
          !observer && controlVm?.call(sessionTarget, ["set_auto_tick", false], { timeoutMs: 5000 }),
        ]);
      },
      isIdle: () => !initializing && !busy && !launching && !clearingCache && !learnerView &&
        (!compute || compute.isDrained()),
      isClosed: () => closed || Boolean(controlFailure),
      async flushBeforeReload() {
        await controllerMutationQueue;
        await projectionWork;
        await mesh?.enqueue(() => {}, { notify: false });
        await mesh?.flush();
      },
      getWorkers: () => compute?.count ?? autoStartCount,
      async reload() {
        let timeout;
        try {
          await Promise.race([
            Promise.resolve().then(async () => (await navigator.serviceWorker?.getRegistration())?.update()),
            new Promise((resolve) => { timeout = setTimeout(resolve, 400); }),
          ]);
        } catch {} finally { clearTimeout(timeout); }
        if (!closed) location.reload();
      },
      onChange: notify,
      onError: (reason) => { error = reason.message; notify(); },
    });
    notify();
    return engineVersion;
  }).catch((reason) => { error = reason.message; notify(); });

  function updatePending() {
    return Boolean(engineUpdate?.status().targetVersion);
  }

  function announceUpdate(version) {
    if (!mesh || announcedMesh === mesh) return;
    announcedMesh = mesh;
    mesh.announceEngineUpdate(version);
  }

  function syncSessionFlags() {
    if (!controlVm || closed || controlFailure) return;
    void controlVm.cast(sessionTarget, ["set_flags", {
      can_sign: !observer && Boolean(credentials),
      locked,
      clearing: clearingCache,
      applying_sync: Boolean(mesh?.applyingSync),
      busy: busy || launching || initializing,
      updating: updatePending(),
      has_ready_peers: Boolean(mesh?.ready.size),
    }]);
  }

  function notify() {
    syncSessionFlags();
    void engineUpdate?.maybeFinishDrain();
    if (closed || notification !== undefined) return;
    notification = setTimeout(() => {
      notification = undefined;
      if (!updatePending() && !busy && autoStartCount && mesh?.joined) {
        const count = autoStartCount;
        autoStartCount = 0;
        void start(count);
      }
      onChange();
    }, 32);
  }

  const newestFirst = (a, b) => b.series.localeCompare(a.series) || b.round - a.round;
  const revisions = () => [...learnedModels.values()].sort(newestFirst);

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
    let contributedRuns = 0;
    let leaseCount = 0;
    const leasesByPeer = Object.create(null);
    const leasesByManifest = new Map();
    const observedAt = Date.now();
    for (const entry of runs.values()) {
      if (entry.state.lifecycle.status === "active") {
        const leases = entry.state.leases.filter(({ expires_at }) => expires_at > observedAt);
        leasesByManifest.set(entry.state.manifest.id, leases.length);
        leaseCount += leases.length;
        for (const { peer_id } of leases) leasesByPeer[peer_id] = (leasesByPeer[peer_id] ?? 0) + 1;
      }
      for (const result of entry.state.results.values()) {
        chunkCounts[result.peer_id] = (chunkCounts[result.peer_id] ?? 0) + 1;
        if (result.peer_id === peerId) contributedRuns += result.summary.count;
      }
    }
    for (const result of results) byPeer[result.peer_id] = (byPeer[result.peer_id] ?? 0) + 1;
    const seconds = run ? ((run.end ?? now) - run.start) / 1000 : 0;
    const totalSims = results.reduce((sum, { summary }) => sum + summary.count, 0);
    const selectedAdvanceStatus = run?.state.lifecycle.status === "active" ? run.advanceStatus : undefined;
    const update = engineUpdate?.status() ?? { status: "idle", targetVersion: null };
    return {
      peerId, mode, room: authority?.room ?? initialSettings.room, publicKey: authority?.publicHex,
      progressionEnabled,
      authorizedSeries: controller ? [...authorizedSeries].sort() : null,
      pausedSeries: controller ? [...pausedSeries].sort() : [],
      joined: mesh?.joined ?? false,
      connecting: !locked && Boolean(connecting || (mesh && (!mesh.rtc.socket || mesh.rtc.socket.readyState === WebSocket.CONNECTING))),
      connected: mesh?.ready.size ?? 0,
      readyPeers: [...(mesh?.ready.keys() ?? [])],
      applyingSync: Boolean(mesh?.applyingSync),
      runtime: workers ? "popcorn" : "control_plane", workers, initializing, busy: busy || launching, error: controlFailure ? stoppedMessage : error, locked,
      canSign: !observer && Boolean(credentials && !locked && !controlFailure), hasBackup: !headless && Boolean(credentials), selectedId,
      engineVersion, expectedEngineVersion, rustWasmSha256, schemaSha256, trainerSha256, engineMismatch: mesh?.engineMismatch,
      engineUpdate: update,
      updatingPeers: {
        ...mesh?.updatingPeers(),
        ...(update.targetVersion ? { [peerId]: update.targetVersion } : {}),
      },
      controlFailed: Boolean(controlFailure), otpReady: Boolean(controlVm && otpStatus), otpRelease: otpStatus?.otp_release,
      schedulerTicks, lastSchedulerTickAt,
      source: peers.length ? "live" : "stale/store-only", compute: peers, chunkCounts, contributedRuns,
      activeWorkers: peers.reduce((sum, peer) => sum + peer.workers, 0),
      simsPerSec: peers.flatMap(({ slotSimsPerSec }) => slotSimsPerSec).reduce((sum, rate) => sum + rate, 0),
      activeLeases: leaseCount > 0, leaseCount, leasesByPeer, trainingActive: Boolean(learnerView), trainingStatus: learnerView?.status ?? selectedAdvanceStatus,
      trainingManifestId: learnerView?.manifestId,
      learnedModels: revisions(),
      finalPanels: Object.fromEntries(finalPanels),
      finalConflicts: Object.fromEntries(finalConflicts),
      experiments: [...runs.values()].map(({ state, modelBytes, trainingError,
        observedLive, start, end, claimsIssued }) => ({
        manifest: state.manifest, lifecycle: lifecycleView(state), results: [...state.results.values()],
        leaseCount: leasesByManifest.get(state.manifest.id) ?? 0,
        training: state.training, modelReady: Boolean(modelBytes), trainingError, claimsIssued,
        elapsedSeconds: observedLive ? ((end ?? now) - start) / 1000 : null,
      })),
      manifest: run?.state.manifest, lifecycle: run && lifecycleView(run.state), results, byPeer, seconds,
      leases: run?.state.leases.filter(({ expires_at }) => expires_at > observedAt) ?? [], localStorageStatus, clearingCache,
      canClearCache: canClearLocalCache(),
      locallyRecoveredChunks: [...(run?.locallyRecovered ?? [])],
      locallyExecuted: run?.executed.length ?? 0, executedChunks: run?.executed ?? [],
      duplicates: run?.duplicates ?? 0, done: run?.end != null, claimsIssued: run?.claimsIssued ?? 0,
      sync: mesh ? {
        ...mesh.sync,
        receivedBatches: mesh.receivedSyncBatches,
        lastBatchAt: mesh.lastSyncBatchAt,
      } : undefined, rejected: previousRejected + (mesh?.rejected ?? 0),
      runSimsPerSec: seconds > 0 ? totalSims / seconds : 0,
      ...compute?.status(),
    };
  }

  function isSeriesAuthorized(seriesId) {
    if (!controller) return true;
    return typeof seriesId === "string" && authorizedSeries.has(seriesId);
  }

  function isSeriesPaused(seriesId) {
    return typeof seriesId === "string" && pausedSeries.has(seriesId);
  }

  function isProgressionBlocked(run) {
    if (!controller) return false;
    if (!run) return true;
    const seriesId = run.state.manifest.series_id;
    return !progressionEnabled ||
      !isSeriesAuthorized(seriesId) ||
      isSeriesPaused(seriesId) ||
      run.state.lifecycle.status === "paused" ||
      run.state.lifecycle.status === "canceled";
  }

  function serializeControllerOp(fn) {
    const run = controllerMutationQueue.then(fn, fn);
    controllerMutationQueue = run.catch(() => {});
    return run;
  }

  function handleOtpSessionEvent(payload) {
    if (closed || controlFailure || !payload || typeof payload !== "object") return;
    if (payload.event === "replica_changes") {
      if (!clearingCache) projectReplicaChanges(payload);
    } else if (payload.event === "session_gradient_batch") {
      mesh?.broadcast(payload.message);
    } else if (payload.event === "gradient_batch_expired") {
      peerBlobs?.closeTransient(payload.manifest_id);
    } else if (payload.event === "session_prune_blobs") {
      void handlePruneBlobs(payload.digests ?? []);
    } else if (payload.event === "session_prefetch") {
      void handlePrefetch(payload.digest);
    } else if (payload.event === "session_prepare_model") {
      const run = runs.get(payload.manifest_id);
      if (run && needsModelBytes(run)) {
        if (controller && run.end != null && isProgressionBlocked(run)) return;
        prepareModel(run);
      }
    } else if (payload.event === "session_reissue") {
      if (observer || updatePending()) return;
      if (controller) {
        const run = runs.get(payload.manifest_id);
        if (isProgressionBlocked(run)) return;
      }
      void handleReissueChunk(payload.manifest_id, payload.chunk_index, payload.digest);
    } else if (payload.event === "session_advance") {
      cacheLatestRevision();
      const run = runs.get(payload.manifest_id);
      if (run) {
        run.advanceStatus = undefined;
        run.trainingError = undefined;
        learnerView = {
          jobId: payload.job_id,
          manifestId: payload.manifest_id,
          status: payload.kind === "train"
            ? `Gathering experience for Round ${run.state.manifest.round}…`
            : `Publishing Round ${run.state.manifest.round} progression…`,
        };
        notify();
      }
      void executeLearnerJob(payload, run);
    } else if (payload.event === "session_learner_status") {
      if (learnerView?.jobId === payload.job_id) learnerView = undefined;
      const run = runs.get(payload.manifest_id);
      if (run) {
        run.advanceStatus = payload.status ?? undefined;
        run.trainingError = payload.error ?? undefined;
      }
      notify();
    }
  }

  async function handlePruneBlobs(obsolete) {
    if (!obsolete.length || clearingCache) return;
    for (const digest of obsolete) offeredBlobs.delete(digest);
    try {
      await localStore.deleteBlobs(obsolete);
      for (const digest of obsolete) {
        if (offeredBlobs.has(digest)) continue;
        learnedModels.delete(digest);
        latestCached.delete(digest);
      }
      for (const run of runs.values()) {
        if (!offeredBlobs.has(run.state.manifest.model_revision)) {
          run.modelBytes = undefined;
          void controlVm.cast(sessionTarget, ["mark_model_loaded", run.state.manifest.id, false]);
        }
      }
      void controlVm.cast(sessionTarget, ["prune_done", obsolete, true]);
    } catch (reason) {
      if (clearingCache) return;
      for (const digest of obsolete) offeredBlobs.add(digest);
      localStorageStatus = `Browser cache pruning failed: ${reason.message}`;
      void controlVm.cast(sessionTarget, ["prune_done", obsolete, false]);
    } finally {
      notify();
    }
  }

  async function handleReissueChunk(manifestId, chunkIndex, digest) {
    if (observer || closed || clearingCache || locked || !credentials || !localStore || !mesh) return;
    const doReissue = async () => {
      if (closed || updatePending() || clearingCache || locked || !credentials || !localStore || !mesh) return;
      const run = runs.get(manifestId);
      if (!run || run.state.lifecycle.status !== "active" || run.state.training) return;
      if (controller && isProgressionBlocked(run)) return;
      const existing = await localStore.getBlob(digest);
      if (updatePending()) return;
      if (existing) {
        void controlVm.cast(sessionTarget, ["prefetch_done", digest, "ok"]);
        return;
      }
      const current = run.state.reissueChunks;
      const nextChunks = [...new Set([...current, chunkIndex])].sort((a, b) => a - b);
      const nextRevision = run.state.lifecycle.revision + 1;
      const body = {
        manifest_id: manifestId,
        status: "active",
        revision: nextRevision,
        reissue_chunks: nextChunks,
      };
      if (controller) {
        await publishDurable(`lifecycle:${manifestId}:${nextRevision}`, "lifecycle", body, {
          check: () => {
            if (isProgressionBlocked(run) || run.state.lifecycle.revision + 1 !== nextRevision) {
              throw new Error("Lifecycle state changed before chunk reissue signing.");
            }
          },
        });
      } else {
        await publish("lifecycle", body);
      }
    };
    if (controller) {
      await serializeControllerOp(doReissue);
    } else {
      await doReissue();
    }
  }

  async function handlePrefetch(digest) {
    if (!offeredBlobs.has(digest) || clearingCache || closed) {
      void controlVm.cast(sessionTarget, ["prefetch_done", digest, "error"]);
      return;
    }
    try {
      await peerBlobs.get(digest, { startTimeoutMs: prefetchStartTimeout, kind: "prefetch" });
      if (closed || clearingCache) return;
      prefetchOutcome = "ok";
      void controlVm.cast(sessionTarget, ["prefetch_done", digest, "ok"]);
    } catch (reason) {
      if (closed || clearingCache) return;
      prefetchOutcome = reason.name === "QuotaExceededError" ? "quota" : "error";
      if (prefetchOutcome === "quota") {
        localStorageStatus = reason.message;
        notify();
        void controlVm.cast(sessionTarget, ["prefetch_done", digest, "quota"]);
      } else {
        void controlVm.cast(sessionTarget, ["prefetch_done", digest, "error"]);
      }
    }
  }

  function projectReplicaChanges({ changes, source, remote_id: remoteId }) {
    const observedLive = source !== "restore" && source !== "sync";
    const messages = [];
    const manifests = new Set();
    const records = [];

    for (const change of changes) {
      const { message, duplicate, lifecycle, leases, reissue_chunks: reissueChunks } = change;
      const id = message.id ?? message.manifest_id;
      if (duplicate) {
        const run = runs.get(id);
        run.duplicates++;
        if (message.type === "result") records.push([message, change.received_at, true]);
        continue;
      }

      if (message.type === "manifest") {
        runs.set(id, makeRunView(message, observedLive));
        offeredBlobs.add(message.model_revision);
        selectedId ??= id;
      }
      const run = runs.get(id);
      const { state } = run;
      if (lifecycle) state.lifecycle = lifecycle;
      if (leases) state.leases = leases;
      if (reissueChunks) state.reissueChunks = reissueChunks;

      if (message.type === "claim") {
        if (source === "scheduler") run.claimsIssued++;
        continue;
      }
      if (message.type === "result") {
        state.results.set(message.chunk_index, message);
        if (change.all_results) run.end ??= performance.now();
        offeredBlobs.add(message.digest);
        if (!observedLive) run.observedLive = false;
        if (source === "restore") run.locallyRecovered.add(message.chunk_index);
      }
      if (message.type === "training") {
        state.training = message;
        run.advanceStatus = undefined;
        run.trainingError = undefined;
        const { series_id: series, round, width, heads, layers } = state.manifest;
        const { model_revision: digest, optimizer_steps: step } = message;
        const candidate = {
          digest, step, series, round, width, heads, layers, strategicStep: message.strategic_optimizer_steps,
        };
        const previous = learnedModels.get(digest);
        offeredBlobs.add(digest);
        offeredBlobs.add(message.analytics_revision);
        if (!previous || newestFirst(candidate, previous) < 0) learnedModels.set(digest, candidate);
      }
      if (run.modelBytes && !needsModelBytes(run)) {
        run.modelBytes = undefined;
        void controlVm.cast(sessionTarget, ["mark_model_loaded", id, false]);
      }

      records.push([message, change.received_at]);
      if (source === "restore") {
        if (message.type === "manifest") cachedManifests.add(id);
      } else if (source !== "durable") {
        if (message.type !== "manifest" && !cachedManifests.has(id) && !manifests.has(id)) {
          messages.push(state.manifest);
          if (message.type !== "lifecycle" && state.lifecycle.revision > 0) messages.push(state.lifecycle);
        }
        manifests.add(id);
        messages.push(message);
      }
    }

    if (records.length) {
      projectionWork = projectionWork.then(() =>
        controlVm?.call(sessionTarget, ["record_messages", records, peerId])
      ).catch((reason) => {
        error = reason.message;
        notify();
      });
    }
    if (source === "sync" && mesh) mesh.cacheSync(remoteId, messages);
    else if (messages.length) projectionWork = projectionWork.then(() => persistCached(messages));
    if (source !== "restore") notify();
  }

  async function apply(message, source = "live") {
    const res = await controlVm.controlCall(["apply_message", message, Date.now(), source]);
    if (!res?.ok) throw new Error(res?.error ?? "invalid_message");
    await projectionWork;
    return res.outcome === "applied" || res.outcome === "reissued";
  }

  async function persistCached(messages) {
    if (!messages.length) return;
    try {
      await localStore.persist(messages);
      for (const message of messages) {
        if (message.type === "manifest") cachedManifests.add(message.id);
      }
      localStorageStatus = "Browser cache active.";
    } catch (reason) {
      localStorageStatus = `Browser cache write failed: ${reason.message}`;
    }
  }

  function canClearLocalCache() {
    return Boolean(!headless && mesh && !updatePending() && !controlFailure && !locked && !busy && !launching && !initializing && !clearingCache && !learnerView);
  }

  async function clearLocalCache() {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot clear the local cache.`);
    if (!canClearLocalCache()) return;
    clearingCache = true;
    notify();
    try {
      replay?.close();
      replay = undefined;
      await drainMesh();
      await projectionWork;
      peerBlobs.close();
      latestRequest = undefined;
      nextLatestAt = 0;
      latestCached.clear();
      runs.clear();
      learnedModels.clear();
      finalPanels.clear();
      finalConflicts.clear();
      offeredBlobs.clear();
      prefetchOutcome = undefined;
      selectedId = undefined;
      await localStore.clear();
      cachedManifests.clear();
      if (controlVm && authority && engineVersion) {
        await controlVm.controlCall(["configure_replica", authority.room, authority.publicHex, engineVersion]);
        await controlVm.call(sessionTarget, ["reset"]);
      }
      localStorageStatus = "Browser cache cleared.";
    } catch (reason) {
      localStorageStatus = `Browser cache could not be cleared: ${reason.message}`;
    } finally {
      peerBlobs = createPeerBlobs();
      clearingCache = false;
      if (!closed) openMesh();
    }
  }

  async function restore(messages) {
    const order = { manifest: 0, lifecycle: 1, result: 2, training: 3 };
    const ordered = messages.toSorted((left, right) => order[left.type] - order[right.type]);
    for (const message of ordered) {
      try {
        await apply(message, "restore");
      } catch (reason) {
        console.warn("Rejected cached swarm message", reason);
      }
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
    if (closed || controlFailure) return;
    mesh = new OtpMesh({
      ...settings, controlVm,
      persistSync: persistCached, blobs: peerBlobs, rates: () => computeEngine ? compute.rates() : [],
      hello: {
        peer_id: peerId, workers: computeEngine ? compute.count : 0,
        runtime: computeEngine ? "popcorn" : "control_plane", engine_version: engineVersion,
      },
      onChange: () => {
        notify();
        const target = engineUpdate?.status().targetVersion;
        if (target && announcedMesh !== mesh) announceUpdate(target);
        compute?.schedule();
      },
      onEngineUpdate: (notice) => engineUpdate?.onNotice(notice),
      onEngineMismatch: () => engineUpdate?.onEngineMismatch(),
      onReconnected: () => engineUpdate?.onReconnect(),
      onError: (reason) => { error = reason.message; notify(); },
      onLocked: () => {
        locked = true;
        compute?.close();
        compute = undefined;
        computeEngine = undefined;
        notify();
      },
      onPeerReady: () => {
        for (const run of runs.values()) {
          run.nextModelAt = 0;
        }
        void controlVm.cast(sessionTarget, ["on_peer_ready"]);
      },
    });
    notify();
  }

  function createPeerBlobs() {
    return new PeerBlobs(localStore, () => mesh?.blobPeers() ?? [], (digest) => offeredBlobs.has(digest), { controlVm });
  }

  function admissionToken() {
    if (observer || !credentials) return workerToken;
    const now = Date.now();
    if (!adminToken || adminToken.exp <= now + 60_000) {
      const exp = now + inviteLifetimeMs;
      adminToken = { exp, token: signInvite({ room: authority.room, exp }, credentials.privateKey) };
    }
    return adminToken.token;
  }

  async function runObserverSchedulerTick() {
    if (!observer || !controlVm || closed || controlFailure || observerTickInFlight) return;
    observerTickInFlight = true;
    try {
      await controlVm.call(sessionTarget, controlVm.tuple(controlVm.atom("tick"), Date.now()), { timeoutMs: 5000 });
      if (closed || controlFailure) return;
      schedulerTicks += 1;
      lastSchedulerTickAt = Date.now();
      notify();
    } catch {
      // Ignore tick errors during teardown or VM failure.
    } finally {
      observerTickInFlight = false;
    }
  }

  async function connect(input) {
    if (closed) {
      if (headless) throw new Error(`${controller ? "Controller" : "Observer"} session is closed.`);
      return;
    }
    if (busy || authority) {
      if (headless) throw new Error(`${controller ? "Controller" : "Observer"} session is already initialized.`);
      return;
    }
    busy = true;
    connecting = true;
    error = "";
    locked = false;
    notify();
    try {
      if (headless) {
        const label = controller ? "Controller" : "Observer";
        if (!input || typeof input !== "object" || Array.isArray(input)) {
          throw new Error(`${label} configuration must be an object.`);
        }
        const target = typeof input.room === "string" ? input.room.trim() : "";
        if (!target) throw new Error(`${label} requires a room name.`);
        if (!validRoom(target)) throw new Error("Use letters, digits, hyphens, or underscores for the swarm channel.");
        const publicKey = typeof input.admin === "string" ? input.admin.trim() : "";
        if (!publicKey) {
          throw new Error(`${label} requires the swarm’s Ed25519 public key (64 lowercase hex digits).`);
        }
        if (!/^[0-9a-f]{64}$/.test(publicKey)) {
          throw new Error("Enter the swarm’s Ed25519 public key (64 lowercase hex digits).");
        }
        const requestedEngine = typeof input.engineVersion === "string" ? input.engineVersion.trim() : "";
        if (!/^[0-9a-f]{64}$/.test(requestedEngine)) {
          throw new Error(`${label} requires an expected engine version (64 lowercase hex digits).`);
        }
        const signaling = input.signaling ?? defaults.signaling;
        if (typeof signaling !== "string" || !signaling.trim()) {
          throw new Error("Use a ws:// or wss:// signaling URL");
        }
        const ice = input.ice ?? "";
        if (typeof ice !== "string") throw new Error("ICE servers must be a JSON array");
        let inviteToken = null;
        if (observer && input.invite !== undefined && input.invite !== null) {
          if (typeof input.invite !== "string" || !input.invite.trim() || /\s/.test(input.invite)) {
            throw new Error("Observer invite must be a non-empty token string.");
          }
          inviteToken = input.invite;
        }
        const resolved = roomSettings(signaling, target, ice, defaults, admissionToken);
        const loadedVersion = await engineVersionPromise;
        if (closed) throw new Error(`${label} session is closed.`);
        if (!loadedVersion) throw new Error("Engine version metadata is unavailable.");
        if (loadedVersion !== requestedEngine) {
          throw new Error(`Engine version mismatch: expected ${requestedEngine}, loaded ${loadedVersion}.`);
        }
        if (controller) {
          const access = await strictRoomCredentials(resolved.url.origin, target, publicKey);
          if (closed) throw new Error("Controller session is closed.");
          authorizedSeries = new Set(
            Array.isArray(input.authorizedSeries)
              ? input.authorizedSeries.filter((s) => typeof s === "string" && s.length > 0)
              : [],
          );
          pausedSeries = new Set(
            Array.isArray(input.pausedSeries)
              ? input.pausedSeries.filter((s) => typeof s === "string" && s.length > 0)
              : [],
          );
          progressionEnabled = false;
          workerToken = undefined;
          settings = resolved;
          authority = access.pin;
          credentials = access;
          expectedEngineVersion = requestedEngine;
        } else {
          const pin = await pinAuthority(target, publicKey);
          if (closed) throw new Error("Observer session is closed.");
          workerToken = inviteToken;
          settings = resolved;
          authority = pin;
          credentials = undefined;
          expectedEngineVersion = requestedEngine;
        }
      } else {
        const target = input.room || defaultRoom;
        if (!validRoom(target)) throw new Error("Use letters, digits, hyphens, or underscores for the swarm channel.");
        const loadedVersion = await engineVersionPromise;
        if (!loadedVersion) throw new Error("Engine version metadata is unavailable.");
        const resolved = roomSettings(input.signaling, target, input.ice, defaults, admissionToken);
        const tokenKey = inviteKey(resolved.url.origin, target);
        const sharedToken = target === room && resolved.url.origin === new URL(defaults.signaling).origin
          ? params.get("invite") : null;
        workerToken = sharedToken ?? localStorage.getItem(tokenKey);
        const publicKey = input.admin.trim();
        if (publicKey && !/^[0-9a-f]{64}$/.test(publicKey)) {
          throw new Error("Enter the swarm’s Ed25519 public key (64 lowercase hex digits).");
        }
        let access;
        if (workerInvite) {
          const pin = publicKey || savedRoomPin(resolved.url.origin, target);
          if (!pin) {
            locked = await roomForbidden(resolved.url);
            if (locked) return;
            throw new Error("Open a worker invite to connect to the swarm.");
          }
          access = await roomCredentials(resolved.url.origin, target, pin);
        } else {
          access = await roomCredentials(resolved.url.origin, target, publicKey);
        }
        settings = resolved;
        authority = access.pin;
        credentials = access.privateKey ? access : undefined;
        if (sharedToken) localStorage.setItem(tokenKey, sharedToken);
        rememberRoomPin(resolved.url.origin, authority);
        localStorage.setItem(iceKey(input.signaling, target), input.ice);
        const page = new URL(location.href);
        page.searchParams.set("room", target);
        page.searchParams.set("admin", authority.publicHex);
        page.searchParams.delete("manual");
        if (!sharedToken) page.searchParams.delete("invite");
        if (input.signaling !== defaults.originSignaling) page.searchParams.set("signaling", input.signaling);
        else page.searchParams.delete("signaling");
        history.replaceState(null, "", page);
      }
      const loadedVersion = engineVersion;
      localStore = new LocalStore({ ...authority, engineVersion: loadedVersion });
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required.");
      if (!controlVm) {
        const controlVmUrl = "/control_vm.mjs";
        const { bootControlVm } = await import(/* @vite-ignore */ controlVmUrl);
        if (closed) {
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        let vm;
        vm = await bootControlVm({
          // The replica and scheduler can exhaust 128 MiB during a 1,024-run round.
          maxMemory: { mobile: "64M", desktop: "256M" },
          onError: () => queueMicrotask(() => {
            if (closed || !vm || controlVm !== vm || controlFailure) return;
            controlFailure = vm.diagnostics().trim() || "Popcorn control VM exited.";
            releaseRuntime();
            notify();
          }),
        });
        if (closed) {
          vm.deinit();
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        const status = await vm.controlCall(vm.atom("status"), { timeoutMs: 10_000 });
        if (closed) {
          vm.deinit();
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        const configured = await vm.controlCall(
          ["configure_replica", authority.room, authority.publicHex, loadedVersion],
          { timeoutMs: 10_000 },
        );
        if (closed) {
          vm.deinit();
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        if (!configured?.ok) {
          vm.deinit();
          throw new Error(`Popcorn replica configuration failed: ${configured?.error ?? "unknown"}`);
        }
        await vm.call(sessionTarget, ["configure", {
          can_sign: !observer && Boolean(credentials),
          auto_tick: !headless,
          ...(controller ? { authorized_series: [...authorizedSeries], paused_series: [...pausedSeries] } : {}),
        }], { timeoutMs: 10_000 });
        if (closed) {
          vm.deinit();
          if (headless) throw new Error(`${controller ? "Controller" : "Observer"} session is closed.`);
          return;
        }
        unsubscribeSession = vm.onEvent(handleOtpSessionEvent);
        controlVm = vm;
        otpStatus = status;
        if (observer) {
          observerTickTimer = setInterval(() => { void runObserverSchedulerTick(); }, 1000);
        }
      }
      if (closed) {
        if (observer) throw new Error("Observer session is closed.");
        return;
      }
      peerBlobs = createPeerBlobs();
      try {
        await localStore.prune();
        if (closed) {
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        await restore(await localStore.load());
        if (closed) {
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        await restoreFinalPanels();
        if (closed) {
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        const obsolete = await controlVm.call(sessionTarget, ["obsolete_blobs"]);
        if (closed) {
          if (observer) throw new Error("Observer session is closed.");
          return;
        }
        if (obsolete?.length) await handlePruneBlobs(obsolete);
        localStorageStatus = "Browser cache active.";
      } catch (reason) {
        if (closed && observer) throw reason;
        localStorageStatus = `Browser cache unavailable: ${reason.message}`;
      }
      if (closed) {
        if (observer) throw new Error("Observer session is closed.");
        return;
      }
      if (!mesh) openMesh();
      if (observer) void runObserverSchedulerTick();
    } catch (reason) {
      error = reason.message;
      if (closed) releaseRuntime();
      if (headless) throw reason;
    } finally {
      busy = false;
      connecting = false;
      notify();
    }
    if (!headless && !closed && !controlFailure && !locked && credentials && mesh && engineVersion) {
      void reconcileFinalComparisons();
    }
  }

  async function start(count) {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot start compute workers.`);
    if (updatePending() || controlFailure || initializing || compute || !settings || locked || clearingCache || busy) return;
    if (!Number.isInteger(count) || count < 1 || count > initialWorkerSlots.max) return;
    error = "";
    initializing = true;
    notify();
    try {
      const loadedVersion = await engineVersionPromise;
      if (!loadedVersion) throw new Error("Engine version metadata is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required.");
      const { createCompute } = await import("./compute.js");
      if (updatePending()) {
        autoStartCount = count;
        return;
      }
      const runner = createCompute({
        count, peerId, runs, room: () => computeEngine && !locked && !clearingCache ? mesh : undefined,
        controlVm,
        localStore,
        peerBlobs,
        expectedEngineVersion: loadedVersion,
        flushResults: () => projectionWork,
        onChange: notify,
        onError: (reason) => { void stop().then(() => { error = reason.message; notify(); }); },
      });
      compute = runner;
      const version = await runner.boot();
      if (closed || locked) return;
      await drainMesh();
      computeEngine = version;
      openMesh();
    } catch (reason) {
      compute?.close();
      compute = undefined;
      if (updatePending()) autoStartCount = count;
      error = reason.message;
    } finally {
      initializing = false;
      notify();
    }
  }

  async function stop() {
    if (observer) return;
    if (updatePending() || initializing || clearingCache || !compute) return;
    compute.close();
    compute = undefined;
    computeEngine = undefined;
    await drainMesh();
    openMesh();
  }

const ENVELOPE_KEYS = new Set(["type", "protocol_version", "room", "signature", "created_at", "completed_at"]);

function canonicalJson(value) {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map((item) => canonicalJson(item)).join(",")}]`;
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalJson(value[k])}`).join(",")}}`;
}

function recordMatchesBody(record, type, body) {
  if (!record || record.type !== type) return false;
  if (!body || typeof body !== "object") return false;
  if (type === "lifecycle") {
    if (record.manifest_id !== body.manifest_id) return false;
    if (record.status !== body.status) return false;
    if (record.revision !== body.revision) return false;
    const recReissues = Array.isArray(record.reissue_chunks) ? record.reissue_chunks : [];
    const bodyReissues = Array.isArray(body.reissue_chunks) ? body.reissue_chunks : [];
    return canonicalJson(recReissues) === canonicalJson(bodyReissues);
  }
  for (const [key, val] of Object.entries(body)) {
    if (ENVELOPE_KEYS.has(key) || val === undefined) continue;
    if (canonicalJson(record[key]) !== canonicalJson(val)) return false;
  }
  return true;
}

  function existingExactOrConflict(message) {
    if (message.type === "manifest") {
      const existing = runs.get(message.id)?.state.manifest;
      if (!existing) return { state: "absent" };
      if (existing.signature === message.signature && existing.created_at === message.created_at) {
        return { state: "exact", existing };
      }
      return { state: "conflict", existing };
    }
    if (message.type === "training") {
      const existing = runs.get(message.manifest_id)?.state.training;
      if (!existing) return { state: "absent" };
      if (existing.signature === message.signature && existing.completed_at === message.completed_at) {
        return { state: "exact", existing };
      }
      return { state: "conflict", existing };
    }
    if (message.type === "lifecycle") {
      const existing = runs.get(message.manifest_id)?.state.lifecycle;
      if (!existing || existing.revision < message.revision) return { state: "absent" };
      if (existing.revision === message.revision && existing.signature === message.signature) {
        return { state: "exact", existing };
      }
      if (existing.revision > message.revision) {
        return { state: "superseded", existing };
      }
      return { state: "conflict", existing };
    }
    return { state: "absent" };
  }

  async function publishDurable(transitionKey, type, body, { authorize, check, faultHook } = {}) {
    if (observer) throw new Error("Observer mode cannot sign or publish swarm records.");
    if (!mesh || !credentials || !localStore || locked || closed || controlFailure || clearingCache) {
      return {
        status: "uncertain",
        code: "SESSION_UNAVAILABLE",
        message: "Controller session is not ready to publish.",
        durableLocal: false,
      };
    }
    const channel = mesh;
    return await channel.enqueue(async () => {
      if (closed || controlFailure || locked || clearingCache || channel !== mesh) {
        return {
          status: "uncertain",
          code: "SESSION_UNAVAILABLE",
          message: "Controller session changed before publication.",
          durableLocal: false,
        };
      }
      let message;
      let reusedOutbox = false;
      try {
        const existingOutbox = await localStore.getOutboxRecord(transitionKey);
        if (authorize && !await authorize()) return { status: "skipped", durableLocal: false };
        if (existingOutbox?.message) {
          if (!recordMatchesBody(existingOutbox.message, type, body)) {
            return {
              status: "rejected",
              code: "OUTBOX_BODY_CONFLICT",
              message: `Controller outbox already holds a different signed ${type} record for ${transitionKey}.`,
              durableLocal: false,
              reusedOutbox: true,
              existingRecord: existingOutbox.message,
            };
          }
          message = existingOutbox.message;
          reusedOutbox = true;
        } else {
          check?.();
          if (faultHook === "before_outbox_write") {
            throw new Error("Injected storage failure before durable outbox write.");
          }
          const signed = await signAdmin(controlVm, type, body, authority.room, credentials.privateKey);
          const stored = await localStore.putOutboxRecord(transitionKey, signed);
          if (!stored.written && !recordMatchesBody(stored.record.message, type, body)) {
            return {
              status: "rejected",
              code: "OUTBOX_BODY_CONFLICT",
              message: `Controller outbox already holds a different signed ${type} record for ${transitionKey}.`,
              durableLocal: false,
              reusedOutbox: true,
              existingRecord: stored.record.message,
            };
          }
          message = stored.record.message;
          reusedOutbox = !stored.written;
        }
      } catch (reason) {
        error = reason?.message ?? "Failed to persist signed record to controller outbox.";
        notify();
        return {
          status: "uncertain",
          code: "STORAGE_FAILURE",
          message: error,
          durableLocal: false,
        };
      }

      if (faultHook === "after_outbox_before_apply") {
        return {
          status: "uncertain",
          code: "INJECTED_INTERRUPTION",
          message: "Injected interruption after durable outbox write and before replica application.",
          durableLocal: false,
          outboxStored: true,
          reusedOutbox,
          signedRecord: message,
        };
      }

      const preCheck = existingExactOrConflict(message);
      if (preCheck.state === "superseded") {
        return {
          status: "superseded",
          code: "LIFECYCLE_SUPERSEDED",
          message: `Replica already holds a newer lifecycle revision (${preCheck.existing.revision}) for ${message.manifest_id}.`,
          durableLocal: false,
          reusedOutbox,
          signedRecord: message,
          existingRecord: preCheck.existing,
        };
      }
      if (preCheck.state === "conflict") {
        return {
          status: "rejected",
          code: "SIGNATURE_CONFLICT",
          message: `Replica already holds a conflicting signed ${message.type} record for ${message.id ?? message.manifest_id}.`,
          durableLocal: false,
          reusedOutbox,
          signedRecord: message,
          existingRecord: preCheck.existing,
        };
      }

      let appliedStatus = "applied";
      if (preCheck.state === "exact") {
        appliedStatus = "already_applied_exact";
      } else {
        try {
          const applied = await apply(message, "durable");
          if (!applied) {
            const postCheck = existingExactOrConflict(message);
            if (postCheck.state === "exact") {
              appliedStatus = "already_applied_exact";
            } else {
              return {
                status: "rejected",
                code: postCheck.state === "conflict" ? "SIGNATURE_CONFLICT" : "REPLICA_REJECTED",
                message: `Replica rejected signed ${message.type} record for ${message.id ?? message.manifest_id}.`,
                durableLocal: false,
                reusedOutbox,
                signedRecord: message,
              };
            }
          }
        } catch (reason) {
          return {
            status: "rejected",
            code: "REPLICA_REJECTED",
            message: reason?.message ?? "Replica rejected signed record.",
            durableLocal: false,
            reusedOutbox,
            signedRecord: message,
          };
        }
      }

      try {
        await localStore.persist([message]);
        if (message.type === "manifest") {
          cachedManifests.add(message.id);
          if (message.phase !== "eval" && !(message.round > 1)) selectedId = message.id;
        }
        localStorageStatus = "Browser cache active.";
      } catch (reason) {
        const msg = reason?.message ?? "Failed to durably persist signed record to tier1 storage.";
        localStorageStatus = `Browser cache write failed: ${msg}`;
        notify();
        return {
          status: "uncertain",
          code: "STORAGE_FAILURE",
          message: msg,
          durableLocal: false,
          outboxStored: true,
          reusedOutbox,
          signedRecord: message,
        };
      }

      if (faultHook === "after_apply_before_broadcast") {
        notify();
        return {
          status: "uncertain",
          code: "INJECTED_INTERRUPTION",
          message: "Injected interruption after durable local apply and before peer broadcast.",
          durableLocal: true,
          reusedOutbox,
          signedRecord: message,
          remoteReceipt: {
            broadcastAttempted: false,
            readyPeerCount: channel.ready.size,
            confirmedByPeer: false,
          },
        };
      }

      channel.broadcast(message);
      notify();
      return {
        status: appliedStatus,
        durableLocal: true,
        reusedOutbox,
        signedRecord: message,
        remoteReceipt: {
          broadcastAttempted: true,
          readyPeerCount: channel.ready.size,
          confirmedByPeer: false,
        },
      };
    });
  }

  async function publish(type, body, check) {
    if (observer) throw new Error("Observer mode cannot sign or publish swarm records.");
    if (!mesh || !credentials || locked || busy || initializing || clearingCache) return false;
    busy = true;
    error = "";
    notify();
    try {
      const channel = mesh;
      await channel.enqueue(async () => {
        check?.();
        const message = await signAdmin(controlVm, type, body, authority.room, credentials.privateKey);
        if (!await apply(message)) return;
        channel.broadcast(message);
        if (message.type === "manifest" && message.phase !== "eval" && !(message.round > 1)) selectedId = message.id;
      });
      return true;
    } catch (reason) {
      error = reason.message;
      return false;
    } finally {
      busy = false;
      notify();
    }
  }

  async function launch(config) {
    if (observer) throw new Error("Observer mode cannot launch experiments.");
    if (updatePending()) return false;
    const engine_version = snapshot().engineVersion;
    if (!engine_version || !mesh || !credentials || locked || launching || busy || clearingCache) return;
    lastLaunch = Math.max(Date.now(), lastLaunch + 1);
    const id = experimentId(lastLaunch);
    launching = true;
    error = "";
    notify();
    try {
      const experiments = [...runs.values()].map(({ state }) => state);
      const manifest = await prepareLaunchManifest({
        config, id, engineVersion: engine_version,
        revisions: revisions(), learnedModels, experiments,
        createFreshCheckpoint: async (initSeed, architecture) => {
          const bytes = freshCampaignModel(initSeed, campaignSchemaFor(architecture));
          return await localStore.putBlob(bytes);
        },
        loadLearnedCheckpoint: (revision) => loadLearnedModel(revision),
      });
      return await publish("manifest", manifest);
    } catch (reason) {
      error = reason.message;
      return false;
    } finally {
      launching = false;
      notify();
    }
  }

  async function restoreFinalPanels() {
    const records = await localStore.loadFinalPanels();
    for (const record of records) finalPanels.set(record.series_id, record);
  }

  function seriesLatestTrainManifest(seriesId) {
    const trainRuns = [...runs.values()]
      .filter(({ state }) => state.manifest.series_id === seriesId && state.manifest.phase === "train")
      .sort((a, b) => a.state.manifest.round - b.state.manifest.round);
    return trainRuns.at(-1)?.state.manifest;
  }

  let reconcilingFinal = false;

  async function reconcileFinalComparisons() {
    if (headless || reconcilingFinal || !credentials || locked || closed || controlFailure || !mesh || !engineVersion) return;
    reconcilingFinal = true;
    try {
      let conflictMessage = "";
      let publishFailure = "";
      for (const record of finalPanels.values()) {
        const comparison = record.comparison;
        if (!comparison) continue;
        const seriesManifest = seriesLatestTrainManifest(record.series_id);
        if (!seriesManifest) continue;
        const existingByRole = {
          baseline: runs.get(finalEvalId(record.series_id, "baseline"))?.state.manifest,
          candidate: runs.get(finalEvalId(record.series_id, "candidate"))?.state.manifest,
        };
        const plan = planFinalReconciliation(record, seriesManifest, existingByRole, engineVersion);
        if (plan.status === "conflict") {
          finalConflicts.set(record.series_id, plan.error);
          conflictMessage ||= plan.error;
          continue;
        }
        finalConflicts.delete(record.series_id);
        for (const { role, manifest } of plan.toPublish) {
          if (closed || controlFailure || locked || !mesh) return;
          const published = await publish("manifest", manifest);
          if (!published) {
            publishFailure ||= error || `Could not publish final ${role} evaluation (${manifest.id}).`;
          }
        }
      }
      const visibleError = conflictMessage || publishFailure;
      if (visibleError) {
        error = visibleError;
        notify();
      }
    } finally {
      reconcilingFinal = false;
    }
  }

  async function reserveFinalPanel(seriesId, panelConfig) {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot reserve a final panel.`);
    if (!credentials || locked) throw new Error("Only the swarm admin can reserve a final panel.");
    if (closed || !localStore || busy || launching || initializing || clearingCache) {
      throw new Error("The swarm is busy. Try again in a moment.");
    }
    const existing = finalPanels.get(seriesId);
    if (existing?.comparison || runs.has(finalEvalId(seriesId, "baseline")) || runs.has(finalEvalId(seriesId, "candidate"))) {
      throw new Error("A frozen final comparison is already recorded for this series and cannot be replaced.");
    }
    const seriesManifest = seriesLatestTrainManifest(seriesId);
    if (!seriesManifest) throw new Error("Series training manifests are unavailable.");
    const panel = {
      start_seed: panelConfig.start_seed,
      eval_runs: panelConfig.eval_runs,
      simulations: panelConfig.simulations,
      character: panelConfig.character,
      ascension: panelConfig.ascension,
    };
    const experiments = [...runs.values()].map(({ state }) => state);
    const problem = finalPanelIssue(seriesId, panel, experiments);
    if (problem) throw new Error(problem[1]);
    const record = {
      version: 1,
      series_id: seriesId,
      panel,
      reserved_at: Date.now(),
      comparison: null,
    };
    const result = await localStore.putFinalPanel(record);
    if (!result.written) {
      finalPanels.set(seriesId, result.record);
      notify();
      throw new Error("A frozen final comparison is already recorded for this series and cannot be replaced.");
    }
    finalPanels.set(seriesId, record);
    notify();
    return record;
  }

  async function startFinalComparison(seriesId, { baselineRevision, candidateRevision }) {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot start a final comparison.`);
    if (!credentials || locked) throw new Error("Only the swarm admin can start a final comparison.");
    if (closed || !mesh || !localStore || !engineVersion || busy || launching || initializing || clearingCache) {
      throw new Error("The swarm is busy. Try again in a moment.");
    }
    const existing = finalPanels.get(seriesId);
    if (!existing?.panel) throw new Error("Reserve a final held-out panel before scheduling a comparison.");
    if (existing.comparison || runs.has(finalEvalId(seriesId, "baseline")) || runs.has(finalEvalId(seriesId, "candidate"))) {
      throw new Error("A frozen final comparison is already recorded for this series and cannot be replaced.");
    }
    if (!baselineRevision || !candidateRevision) {
      throw new Error("Select both a baseline and a candidate checkpoint.");
    }
    if (baselineRevision === candidateRevision) {
      throw new Error("Baseline and candidate checkpoints must be different model revisions.");
    }
    const seriesManifest = seriesLatestTrainManifest(seriesId);
    if (!seriesManifest) throw new Error("Series training manifests are unavailable.");
    const experiments = [...runs.values()].map(({ state }) => state);
    const available = compatibleFinalCheckpoints(seriesManifest, experiments, revisions());
    const baseline = available.find((item) => item.model_revision === baselineRevision);
    const candidate = available.find((item) => item.model_revision === candidateRevision);
    if (!baseline || !candidate) {
      throw new Error("Both checkpoints must exist and match this series’s model architecture.");
    }
    const problem = finalPanelIssue(seriesId, existing.panel, experiments, {
      baseline: baseline.model_revision,
      candidate: candidate.model_revision,
    });
    if (problem) throw new Error(problem[1]);
    const coverage = finalPanelCoverage(seriesId, existing.panel, experiments, {
      baseline: baseline.model_revision,
      candidate: candidate.model_revision,
    });

    const store = localStore;
    launching = true;
    notify();
    try {
      for (const checkpoint of [baseline, candidate]) {
        try {
          await peerBlobs.get(checkpoint.model_revision, {
            startTimeoutMs: mesh.ready.size ? prefetchStartTimeout : 0,
            kind: "model",
          });
        } catch (reason) {
          throw new Error(`Checkpoint ${checkpoint.model_revision.slice(0, 8)} is unavailable. ${reason.message}`);
        }
      }
      if (store !== localStore || closed) throw new Error("The swarm session changed. Try again.");
      if (finalPanels.get(seriesId)?.comparison ||
          runs.has(finalEvalId(seriesId, "baseline")) ||
          runs.has(finalEvalId(seriesId, "candidate"))) {
        throw new Error("A frozen final comparison is already recorded for this series and cannot be replaced.");
      }

      const manifests = prepareFinalEvalManifests({
        seriesManifest,
        panel: existing.panel,
        baseline,
        candidate,
        engineVersion,
      });
      const frozenRecord = {
        ...existing,
        comparison: {
          frozen_at: Date.now(),
          baseline: {
            manifest_id: manifests.baseline.id,
            model_revision: baseline.model_revision,
            label: baseline.label,
            series_id: baseline.series_id,
            round: baseline.round,
            source: baseline.source,
            width: baseline.width,
            layers: baseline.layers,
            heads: baseline.heads,
          },
          candidate: {
            manifest_id: manifests.candidate.id,
            model_revision: candidate.model_revision,
            label: candidate.label,
            series_id: candidate.series_id,
            round: candidate.round,
            source: candidate.source,
            width: candidate.width,
            layers: candidate.layers,
            heads: candidate.heads,
          },
          ancestry: {
            status: coverage.status,
            complete: coverage.ancestryComplete,
            series: coverage.series,
            baseline: coverage.baseline,
            candidate: coverage.candidate,
          },
        },
      };

      // Persist both exact frozen checkpoint revisions atomically BEFORE scheduling either final evaluation.
      const result = await localStore.putFinalPanel(frozenRecord);
      if (!result.written) {
        finalPanels.set(seriesId, result.record);
        notify();
        const prevBase = result.record.comparison?.baseline?.model_revision?.slice(0, 8) ?? "unknown";
        const prevCand = result.record.comparison?.candidate?.model_revision?.slice(0, 8) ?? "unknown";
        throw new Error(
          `A frozen final comparison is already recorded for this series (${prevBase} vs ${prevCand}) and cannot be replaced.`,
        );
      }
      finalPanels.set(seriesId, frozenRecord);
      notify();

      launching = false;
      for (const role of ["baseline", "candidate"]) {
        const published = await publish("manifest", manifests[role]);
        if (!published) throw new Error(error || `Could not schedule final ${role} evaluation.`);
      }
      return frozenRecord;
    } finally {
      launching = false;
      notify();
    }
  }

  function completedSeries(seriesId) {
    const series = [...runs.values()].filter(({ state }) =>
      state.manifest.series_id === seriesId && state.manifest.eval_panel !== "final");
    if (series.some(({ state }) => state.lifecycle.status === "canceled")) {
      throw new Error("This series was canceled.");
    }
    if (series.some(({ state }) => state.reissueChunks.length > 0)) {
      throw new Error("Wait for reissued chunks in this series to finish.");
    }
    const training = series.filter(({ state }) => state.manifest.phase === "train")
      .sort((a, b) => a.state.manifest.round - b.state.manifest.round);
    const last = training.at(-1);
    if (!last || training.length !== last.state.manifest.rounds || training.some(({ state, end }, index) => {
      const { round, eval_runs } = state.manifest;
      const evalRun = eval_runs ? runs.get(evalId(seriesId, round)) : null;
      return round !== index + 1 || end == null || !state.training ||
        (eval_runs && (!evalRun || evalRun.end == null ||
          (evalRun.state.reissueChunks.length > 0)));
    }) || series.some(({ end }) => end == null)) {
      throw new Error("Wait for this series to finish training and evaluation.");
    }
    return last;
  }

  async function extendSeries(seriesId, extraRounds) {
    if (observer) throw new Error("Observer mode cannot add rounds.");
    if (updatePending()) throw new Error("Wait for the engine update before adding rounds.");
    if (!credentials || locked) throw new Error("Only the swarm admin can add rounds.");
    if (closed || !mesh || busy || launching || initializing || clearingCache) {
      throw new Error("The swarm is busy. Try again in a moment.");
    }
    const last = completedSeries(seriesId);
    const experiments = [...runs.values()].map(({ state }) => state);
    const next = prepareExtensionManifest(
      last.state.manifest, last.state.training, extraRounds, experiments, finalPanels.get(seriesId),
    );
    const { width, layers, heads } = last.state.manifest;
    const { model_revision, optimizer_steps, strategic_optimizer_steps } = last.state.training;

    const store = localStore;
    launching = true;
    notify();
    try {
      try {
        await loadLearnedModel({
          digest: model_revision, width, layers, heads, step: optimizer_steps, strategicStep: strategic_optimizer_steps,
        }, { startTimeoutMs: mesh.ready.size ? prefetchStartTimeout : 0 });
      } catch (reason) {
        throw new Error(`The trained model is unavailable. ${reason.message}`);
      }
      if (store !== localStore || closed) throw new Error("The swarm session changed. Try again.");
      const published = await publish("manifest", next, () => {
        if (completedSeries(seriesId) !== last) throw new Error("This series has already advanced.");
      });
      if (!published) throw new Error(error || "Could not extend this series.");
      return true;
    } finally {
      launching = false;
      notify();
    }
  }

  async function loadLearnedModel(revision, options) {
    const { digest, step, strategicStep } = revision;
    const bytes = await peerBlobs.get(digest, { ...options, kind: "model" });
    const model = decodeCampaignModel(bytes, campaignSchemaFor(revision));
    if (model.tactical.optimizer.step !== step || model.strategic.optimizer.step !== strategicStep) {
      throw new Error("Model Adam state differs from the signed training report.");
    }
  }

  function cacheLatestRevision() {
    if (!mesh?.ready.size || latestRequest || clearingCache || Date.now() < nextLatestAt) return;
    const revision = revisions()[0];
    if (!revision || latestCached.has(revision.digest)) return;
    const request = loadLearnedModel(revision).then(() => {
      if (latestRequest === request && offeredBlobs.has(revision.digest)) latestCached.add(revision.digest);
    }).catch(() => {}).finally(() => {
      if (latestRequest === request) {
        latestRequest = undefined;
        nextLatestAt = Date.now() + modelRetryMs;
      }
    });
    latestRequest = request;
  }

  function prepareModel(run) {
    if (run.modelBytes || run.loadingModel || Date.now() < (run.nextModelAt ?? 0)) return;
    const id = run.state.manifest.id;
    run.loadingModel = peerBlobs.get(run.state.manifest.model_revision, { kind: "model" }).then((bytes) => {
      if (closed || runs.get(id) !== run || !needsModelBytes(run)) return;
      run.modelBytes = bytes;
      void controlVm.cast(sessionTarget, ["mark_model_loaded", id, true]);
      notify();
      compute?.schedule();
    }).catch((reason) => {
      run.nextModelAt = Date.now() + modelRetryMs;
      console.warn("Self-play model pending", reason);
    }).finally(() => {
      run.loadingModel = undefined;
    });
  }

  function train(model, chunks, manifest, onProgress, requestGradient) {
    if (observer || !credentials) return Promise.reject(new Error("Observer mode cannot run training."));
    const { start_seed: seed, round, engine_version: manifestEngine } = manifest;
    if (!manifestEngine || manifestEngine !== engineVersion) {
      return Promise.reject(new Error(`Refusing to train manifest engine ${manifestEngine ?? "unknown"} with runtime ${engineVersion ?? "unknown"}`));
    }
    const pinnedUrl = `/engine/${manifestEngine}/train_worker.mjs`;
    const worker = new Worker(pinnedUrl, { type: "module" });
    return new Promise((resolve, reject) => {
      cancelTraining = reject;
      worker.onerror = (event) => reject(new Error(event.message || `Failed to load pinned trainer ${pinnedUrl}`));
      worker.onmessageerror = () => reject(new Error("Invalid self-play training response"));
      worker.onmessage = ({ data }) => {
        if (data.gradientPort && requestGradient) {
          void requestGradient(data.bytes).then((bytes) => {
            data.gradientPort.postMessage(bytes, bytes ? [bytes] : []);
          }).catch(() => data.gradientPort.postMessage(null))
            .finally(() => data.gradientPort.close());
        } else if (data.epoch) {
          onProgress(`Training Round ${round} → ${data.brain} epoch ${data.epoch}/3 (loss ${data.loss.toFixed(4)})`);
        } else if (data.error) {
          reject(new Error(data.error));
        } else {
          const { __pinned: pinned, ...rest } = data;
          if (!pinned || pinned.trainerUrl !== pinnedUrl || pinned.engineVersion !== manifestEngine) {
            reject(new Error("Trainer worker failed pinned engine verification before signing."));
            return;
          }
          resolve(rest);
        }
      };
      const modelCopy = new Uint8Array(model).slice().buffer;
      worker.postMessage({
        model: modelCopy, chunks, seed, manifest, expectedEngineVersion: manifestEngine,
        remoteGradients: Boolean(requestGradient),
      }, [
        modelCopy, ...chunks.map(({ bytes }) => bytes.buffer),
      ]);
    }).finally(() => {
      worker.terminate();
      cancelTraining = undefined;
    });
  }

  async function requestGradientBatch(vm, jobId, bytes) {
    if (bytes.byteLength > blobPartBytes * maxBlobParts) return null;
    const id = toHex(crypto.getRandomValues(new Uint8Array(32)));
    const digest = await sha256(bytes);
    const body = await vm.call(sessionTarget, ["plan_gradient_batch", jobId, id, digest]);
    if (!body) return null;
    const scope = peerBlobs.openTransient(id);
    scope.offer(digest, bytes);
    try {
      const batch = await signAdmin(controlVm, "gradient_batch", body, authority.room, credentials.privateKey);
      const output = await vm.call(sessionTarget, ["run_gradient_batch", jobId, batch], {
        timeoutMs: body.ttl_ms + 5000,
      });
      if (!output) return null;
      const result = await peerBlobs.get(output, { kind: "gradient", signal: scope.signal });
      return result instanceof ArrayBuffer ? result.slice(0) : result.slice().buffer;
    } finally {
      scope.close();
    }
  }

  async function executeLearnerJob({
    job_id: jobId, kind, replay_ids: replayIds, target_id: targetId, remote_gradients: remoteGradients,
  }, run) {
    const vm = controlVm;
    let outcome = {};
    try {
      if (!run || closed || clearingCache || locked || !credentials || !mesh) {
        throw new Error("Swarm session is unavailable for training progression.");
      }
      const { manifest, training } = run.state;
      const type = kind === "train" ? "training" : "manifest";
      const key = `${type}:${targetId ?? manifest.id}`;
      let body = (await localStore.getOutboxRecord(key))?.message;

      if (!body && kind === "train") {
        const chunks = [];
        for (const replayId of replayIds) {
          const previous = runs.get(replayId).state;
          for (const result of [...previous.results.values()].sort((a, b) => a.chunk_index - b.chunk_index)) {
            const bytes = await localStore.getBlob(result.digest);
            if (closed || vm !== controlVm) return;
            if (!bytes) {
              outcome = {
                missing_digest: result.digest,
                missing_chunk: { manifest_id: replayId, chunk_index: result.chunk_index },
              };
              return;
            }
            const copy = bytes instanceof ArrayBuffer
              ? new Uint8Array(bytes)
              : (bytes.byteOffset === 0 && bytes.byteLength === bytes.buffer.byteLength ? bytes : bytes.slice());
            chunks.push({ bytes: copy, manifest: previous.manifest, result });
          }
        }
        const progress = (status) => {
          if (learnerView?.jobId !== jobId) return;
          learnerView.status = status;
          notify();
        };
        const requestGradient = remoteGradients ? (bytes) => requestGradientBatch(vm, jobId, bytes) : undefined;
        const { bytes, analyticsBytes, ...report } = await train(run.modelBytes, chunks, manifest, progress, requestGradient);
        if (closed || vm !== controlVm) return;
        body = {
          ...report,
          manifest_id: manifest.id,
          model_revision: await localStore.putBlob(bytes),
          analytics_revision: await localStore.putBlob(analyticsBytes),
        };
      } else if (!body) {
        const { type, protocol_version, room, signature, created_at, ...fields } = manifest;
        const next = { ...fields, id: targetId, model_revision: training.model_revision };
        body = kind === "eval"
          ? { ...next, phase: "eval", start_seed: manifest.eval_start_seed, chunk_count: manifest.eval_runs }
          : { ...next, round: manifest.round + 1, start_seed: manifest.start_seed + manifest.chunk_count };
      }

      const publishJob = () => publishDurable(key, type, body, {
        authorize: () => !closed && vm === controlVm &&
          vm.call(sessionTarget, ["publish_learner_job", jobId], { timeoutMs: 5000 }),
      });
      const result = await (controller ? serializeControllerOp(publishJob) : publishJob());
      if (!["applied", "already_applied_exact", "skipped"].includes(result.status)) {
        throw new Error(result.message ?? "Training progression could not be published.");
      }
    } catch (reason) {
      outcome = { error: reason.message };
    } finally {
      if (!closed && vm === controlVm) {
        void vm.cast(sessionTarget, ["learner_job_done", jobId, outcome, Date.now()]);
      }
    }
  }

  function lifecycle(id, status) {
    if (observer) throw new Error("Observer mode cannot publish lifecycle changes.");
    const run = runs.get(id);
    if (!run || run.end || run.state.lifecycle.status === "canceled") return;
    return publish("lifecycle", { manifest_id: id, status, revision: run.state.lifecycle.revision + 1 });
  }

  async function invite() {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot sign invites.`);
    if (!credentials) return "";
    const link = new URL("/", location.origin);
    link.searchParams.set("mode", "worker");
    link.searchParams.set("room", authority.room);
    link.searchParams.set("admin", authority.publicHex);
    if (!defaults.hosted || settings.url.origin !== defaults.originSignaling) {
      link.searchParams.set("signaling", settings.url.origin);
    }
    link.searchParams.set("invite", await signInvite(
      { room: authority.room, exp: Date.now() + inviteLifetimeMs }, credentials.privateKey,
    ));
    return link.href;
  }

  async function importKey(file) {
    if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode cannot import an admin key.`);
    try {
      if (!file || file.size > 4096) throw new Error("Invalid admin key backup.");
      const imported = await importBackup(JSON.parse(await file.text()));
      const { pin } = imported;
      if ((!authority || locked) && pin.room === (authority?.room ?? initialSettings.room)) {
        const origin = settings?.url.origin ?? new URL(initialSettings.signaling).origin;
        localStorage.setItem(keyStorage(origin, pin.room), JSON.stringify(await exportBackup(imported)));
        const page = new URL(location.href);
        page.searchParams.set("admin", pin.publicHex);
        page.searchParams.delete("invite");
        page.searchParams.delete("manual");
        location.replace(page);
        return;
      }
      if (!authority || pin.room !== authority.room || pin.publicHex !== authority.publicHex) {
        throw new Error("The backup does not match this swarm’s admin key.");
      }
      localStorage.setItem(keyStorage(settings.url.origin, pin.room), JSON.stringify(await exportBackup(imported)));
      credentials = imported;
      adminToken = undefined;
      syncSessionFlags();
      for (const run of runs.values()) {
        for (const { digest } of run.state.results.values()) {
          if (offeredBlobs.has(digest)) void controlVm.cast(sessionTarget, ["queue_prefetch", digest]);
        }
      }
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

  function inspect(manifestId, chunkIndex, seed, { mode = "playback", signal, onFloor, onProgress, kind = "replay", startTimeoutMs } = {}) {
    if (headless && mode !== "playback") {
      return Promise.reject(new Error(`${controller ? "Controller" : "Observer"} mode only supports recorded-action playback.`));
    }
    const active = signal ? AbortSignal.any([signal, replaySession.signal]) : replaySession.signal;
    const started = performance.now();
    const progress = (status) => {
      if (!active.aborted) onProgress?.({ ...status, started });
    };
    let workerStage;
    progress({ stage: "queued" });

    const operation = replays.then(async () => {
      active.throwIfAborted();
      if (locked || (!headless && workerInvite && !credentials) || closed || controlFailure || !localStore || clearingCache) throw new Error("The swarm is unavailable.");
      if (!crossOriginIsolated) throw new Error("Cross-origin isolation is required for replay.");
      const state = runs.get(manifestId)?.state;
      const result = state?.results.get(chunkIndex);
      if (!result) throw new Error("This chunk has no verified result.");
      if (!offeredBlobs.has(result.digest)) throw new Error("This experience is outside the retained replay window.");
      if (!replay) {
        progress({ stage: "opening" });
        const moduleUrl = "/replay.mjs";
        let ReplayWorker;
        try {
          ({ ReplayWorker } = await import(/* @vite-ignore */ moduleUrl));
        } catch (reason) {
          if (active.aborted) throw active.reason;
          const err = new Error(`Pinned playback assets are unavailable: ${reason?.message ?? "failed to load replay module"}`, { cause: reason });
          err.code = "PLAYBACK_ASSET_UNAVAILABLE";
          throw err;
        }
        active.throwIfAborted();
        if (closed || clearingCache || runs.get(manifestId)?.state !== state) throw new Error("The swarm is unavailable.");
        replay = new ReplayWorker({ engineVersion, expectedWasmSha256: rustWasmSha256 });
      }
      async function readBlob(digest, readSignal = active) {
        const model = digest === state.manifest.model_revision && mode === "verify";
        workerStage = undefined;
        readSignal.throwIfAborted();
        if (!offeredBlobs.has(digest)) {
          throw new Error(model ? "The pinned replay model is unavailable." : "This experience is outside the retained replay window.");
        }
        try {
          const blobOpts = {
            signal: readSignal, kind: model ? "model" : kind,
            onProgress: (status) => progress({ ...status, model }),
          };
          if (Number.isFinite(startTimeoutMs) && startTimeoutMs > 0) {
            blobOpts.startTimeoutMs = startTimeoutMs;
          }
          const bytes = await peerBlobs.get(digest, blobOpts);
          workerStage = mode === "verify" ? "audit" : "reconstructing";
          progress({ stage: workerStage });
          return bytes;
        } catch (reason) {
          if (reason.name === "QuotaExceededError") {
            localStorageStatus = reason.message;
            notify();
          }
          if (model && !readSignal.aborted) throw new Error("The pinned replay model could not be retrieved.", { cause: reason });
          throw reason;
        }
      }
      try {
        const trace = await replay.inspect(state.manifest, result, seed, readBlob, { mode, signal: active, onFloor });
        progress({ stage: "ready" });
        return trace;
      } catch (reason) {
        const message = reason?.message ?? String(reason ?? "");
        if (workerStage === "reconstructing" && !active.aborted && !/SHA-256 mismatch/.test(message)) {
          if (/Failed to fetch|NetworkError|Replay worker failed|Worker engine differs|Failed to load|ERR_FAILED|Load failed|dynamically imported module/i.test(message)) {
            const err = new Error(`Pinned playback assets are unavailable: ${message}`, { cause: reason });
            err.code = "PLAYBACK_ASSET_UNAVAILABLE";
            throw err;
          }
          throw new Error("Gameplay reconstruction failed.", { cause: reason });
        }
        throw reason;
      }
    });
    replays = operation.catch(() => {});
    // Return promptly on cancellation, even if another replay owns the worker.
    const canceled = Promise.withResolvers();
    const abort = () => canceled.reject(active.reason);
    if (active.aborted) abort();
    else active.addEventListener("abort", abort, { once: true });
    return Promise.race([operation, canceled.promise]).finally(() => active.removeEventListener("abort", abort));
  }

  function releaseRuntime() {
    clearInterval(observerTickTimer);
    observerTickTimer = undefined;
    workerToken = undefined;
    adminToken = undefined;
    unsubscribeSession?.();
    unsubscribeSession = undefined;
    const reason = new Error(controlFailure ? stoppedMessage : "Swarm session closed");
    replaySession.abort(reason);
    replay?.close();
    cancelTraining?.(reason);
    learnerView = undefined;
    peerBlobs?.close();
    compute?.close();
    mesh?.close();
    controlVm?.deinit();
    controlVm = undefined;
    mesh = compute = computeEngine = otpStatus = undefined;
  }

  addEventListener("pagehide", (event) => {
    if (event.persisted) return;
    closed = true;
    clearTimeout(notification);
    releaseRuntime();
  });

  async function validateLaunchConfig(config, seriesId) {
    if (!controlVm) throw new Error("OTP control plane is not ready.");
    const request = ["validate_launch_config", config];
    if (seriesId !== undefined) request.push(seriesId);
    const response = await controlVm.controlCall(request);
    if (!response?.ok) {
      const error = response?.message || "Launch config is invalid.";
      const failure = new Error(error);
      failure.code = response?.error;
      failure.details = response?.details;
      throw failure;
    }
    return { normalizedConfig: response.normalizedConfig, manifestConfig: response.manifestConfig, manifestId: response.manifestId };
  }

  async function previewLaunch(options) {
    if (!controlVm) throw new Error("OTP control plane is not ready.");
    const response = await controlVm.controlCall(["preview_launch", options]);
    if (!response?.ok) {
      const failure = new Error(response?.error?.message || "Launch preview is invalid.");
      Object.assign(failure, response?.error || {});
      throw failure;
    }
    return response.preview;
  }

  async function inspectFinalPanel(seriesId, options) {
    if (!controlVm) throw new Error("OTP control plane is not ready.");
    return controlVm.controlCall(["inspect_final_panel", seriesId, options]);
  }

  return {
    snapshot, connect, start, stop, launch, extendSeries, reserveFinalPanel, startFinalComparison,
    validateLaunchConfig, previewLaunch, inspectFinalPanel,
    async reconnectAfterEngineUpdate() {
      await engineVersionPromise;
      return reconnectAfterUpdate;
    },
    lifecycle, invite, select, inspect, importKey, clearLocalCache,
    dismissError: () => { error = ""; notify(); },
    async retrievalStatus() {
      if (!credentials || locked || controlFailure || !controlVm || !otpStatus || clearingCache) return;
      const state = await controlVm.call(sessionTarget, controlVm.atom("state_snapshot"), { timeoutMs: 3000 });
      if (Number.isInteger(state?.prefetching) && Number.isInteger(state?.pending_prefetch)) {
        return { active: state.prefetching, pending: state.pending_prefetch, outcome: prefetchOutcome };
      }
    },
    runtimeDiagnostics: () => controlFailure,
    retrievalActivity: () => peerBlobs?.activity() ?? {},
    replayAvailability: (digest) => offeredBlobs.has(digest),
    replayWorkerStarted: () => Boolean(replay),
    async loadAnalytics(digest, { signal, startTimeoutMs } = {}) {
      if (locked || (!observer && workerInvite && !credentials)) throw new Error("Analytics is unavailable in contributor mode.");
      if (!peerBlobs) throw new Error("Swarm session is not connected.");
      const opts = { kind: "analytics" };
      if (signal) opts.signal = signal;
      if (Number.isFinite(startTimeoutMs) && startTimeoutMs > 0) opts.startTimeoutMs = startTimeoutMs;
      return JSON.parse(new TextDecoder().decode(await peerBlobs.get(digest, opts)));
    },
    backup: () => {
      if (headless) throw new Error(`${controller ? "Controller" : "Observer"} mode has no admin key backup export.`);
      return exportBackup(credentials);
    },
    async setAuthorizedSeries(seriesIds) {
      if (!controller) throw new Error("Only controller sessions support setAuthorizedSeries.");
      if (closed || controlFailure || !controlVm) throw new Error("Controller session is not ready.");
      authorizedSeries = new Set(
        Array.isArray(seriesIds) ? seriesIds.filter((s) => typeof s === "string" && s.length > 0) : [],
      );
      await controlVm.call(sessionTarget, ["set_authorized_series", [...authorizedSeries]], { timeoutMs: 5000 });
      notify();
      return [...authorizedSeries].sort();
    },
    async setPausedSeries(seriesIds) {
      if (!controller) throw new Error("Only controller sessions support setPausedSeries.");
      if (closed || controlFailure || !controlVm) throw new Error("Controller session is not ready.");
      pausedSeries = new Set(
        Array.isArray(seriesIds) ? seriesIds.filter((s) => typeof s === "string" && s.length > 0) : [],
      );
      await controlVm.call(sessionTarget, ["set_paused_series", [...pausedSeries]], { timeoutMs: 5000 });
      notify();
      return [...pausedSeries].sort();
    },
    async enableProgression(enabled) {
      if (!controller) throw new Error("Only controller sessions support enableProgression.");
      if (closed || controlFailure || !controlVm) throw new Error("Controller session is not ready.");
      progressionEnabled = Boolean(enabled) && !updatePending();
      await controlVm.call(sessionTarget, ["set_auto_tick", progressionEnabled], { timeoutMs: 5000 });
      notify();
      return progressionEnabled;
    },
    async prepareAndPublishLaunch({ seriesId, config, faultHook } = {}) {
      if (!controller) throw new Error("Only controller sessions support prepareAndPublishLaunch.");
      if (updatePending()) throw new Error("Wait for the engine update before launching experiments.");
      if (closed || controlFailure || !mesh || !credentials || !localStore || !engineVersion || locked || clearingCache) {
        const err = new Error("Controller session is not ready to publish.");
        err.code = "SESSION_UNAVAILABLE";
        throw err;
      }
      if (typeof seriesId !== "string" || !seriesId.trim()) {
        const err = new Error("Controller launch requires a non-empty seriesId.");
        err.code = "INVALID_LAUNCH_CONFIG";
        throw err;
      }
      const manifestId = roundId(seriesId, 1);
      const transitionKey = `manifest:${manifestId}`;
      const existingOutbox = await localStore.getOutboxRecord(transitionKey);
      if (existingOutbox?.message) {
        return await publishDurable(transitionKey, "manifest", existingOutbox.message, { faultHook });
      }
      const experiments = [...runs.values()].map(({ state }) => state);
      const manifest = await prepareLaunchManifest({
        config,
        id: seriesId,
        engineVersion,
        revisions: revisions(),
        learnedModels,
        experiments,
        strictResumeArchitecture: true,
        requireConcreteCheckpoint: true,
        createFreshCheckpoint: async (initSeed, architecture) => {
          const bytes = freshCampaignModel(initSeed, campaignSchemaFor(architecture));
          return await localStore.putBlob(bytes);
        },
        loadLearnedCheckpoint: async (revision) => {
          try {
            await loadLearnedModel(revision, { startTimeoutMs: mesh.ready.size ? prefetchStartTimeout : 0 });
          } catch (reason) {
            const msg = reason?.message ?? "Checkpoint bytes failed verification.";
            const isValidation = /Adam state|magic|schema|mismatch|invalid|corrupt|decode|version/i.test(msg);
            const err = new Error(`Checkpoint ${revision.digest.slice(0, 8)} ${isValidation ? "failed validation" : "is unavailable"}: ${msg}`);
            err.code = isValidation ? "CHECKPOINT_INVALID" : "CHECKPOINT_UNAVAILABLE";
            err.field = "starting";
            throw err;
          }
        },
      });
      return await publishDurable(transitionKey, "manifest", manifest, { faultHook });
    },
    async reconcileLaunch({ manifestId, seriesId = null, faultHook } = {}) {
      if (!controller) throw new Error("Only controller sessions support reconcileLaunch.");
      if (closed || controlFailure || !mesh || !credentials || !localStore) {
        return { status: "uncertain", code: "SESSION_UNAVAILABLE", durableLocal: false };
      }
      const transitionKey = `manifest:${manifestId}`;
      const outbox = await localStore.getOutboxRecord(transitionKey);
      if (outbox?.message) {
        if (seriesId && outbox.message.series_id !== seriesId) {
          return {
            status: "rejected",
            code: "IDENTITY_CONFLICT",
            message: `Outbox manifest ${manifestId} belongs to series '${outbox.message.series_id}', not '${seriesId}'.`,
            durableLocal: false,
          };
        }
        return await publishDurable(transitionKey, "manifest", outbox.message, { faultHook });
      }
      const existing = runs.get(manifestId)?.state.manifest;
      if (existing) {
        if (seriesId && existing.series_id !== seriesId) {
          return {
            status: "rejected",
            code: "IDENTITY_CONFLICT",
            message: `Replica manifest ${manifestId} belongs to series '${existing.series_id}', not '${seriesId}'.`,
            durableLocal: false,
          };
        }
        return {
          status: "reconciled_from_replica",
          durableLocal: true,
          reusedOutbox: false,
          signedRecord: existing,
          remoteReceipt: {
            broadcastAttempted: false,
            readyPeerCount: mesh.ready.size,
            confirmedByPeer: false,
          },
        };
      }
      return {
        status: "absent",
        durableLocal: false,
        reusedOutbox: false,
        readyPeerCount: mesh.ready.size,
        receivedSyncBatches: mesh.receivedSyncBatches ?? 0,
      };
    },
    async recoverOutbox({ faultHook } = {}) {
      if (!controller) throw new Error("Only controller sessions support recoverOutbox.");
      if (closed || controlFailure || !mesh || !credentials || !localStore) {
        return { status: "uncertain", code: "SESSION_UNAVAILABLE", entries: [] };
      }
      const records = await localStore.loadOutboxRecords();
      const typeOrder = { manifest: 0, training: 1, lifecycle: 2 };
      records.sort((a, b) => {
        const ta = typeOrder[a.message.type] ?? 9;
        const tb = typeOrder[b.message.type] ?? 9;
        if (ta !== tb) return ta - tb;
        if (a.message.type === "manifest") {
          const ra = a.message.round ?? 0;
          const rb = b.message.round ?? 0;
          if (ra !== rb) return ra - rb;
          const pa = a.message.phase === "train" ? 0 : 1;
          const pb = b.message.phase === "train" ? 0 : 1;
          if (pa !== pb) return pa - pb;
          return (a.message.id ?? "").localeCompare(b.message.id ?? "");
        }
        if (a.message.type === "lifecycle") {
          const idCmp = (a.message.manifest_id ?? "").localeCompare(b.message.manifest_id ?? "");
          if (idCmp !== 0) return idCmp;
          return (a.message.revision ?? 0) - (b.message.revision ?? 0);
        }
        return (a.message.manifest_id ?? "").localeCompare(b.message.manifest_id ?? "");
      });

      const entries = [];
      for (const { transitionKey, message } of records) {
        if (closed || controlFailure) break;
        let seriesId = null;
        let isFinal = false;
        if (message.type === "manifest") {
          seriesId = message.series_id ?? null;
          isFinal = message.eval_panel === "final";
        } else {
          const run = runs.get(message.manifest_id);
          if (!run) {
            entries.push({ transitionKey, type: message.type, status: "skipped_missing_manifest" });
            continue;
          }
          seriesId = run.state.manifest.series_id ?? null;
          isFinal = run.state.manifest.eval_panel === "final";
        }
        if (isFinal) {
          entries.push({ transitionKey, type: message.type, seriesId, status: "skipped_forbidden_final" });
          continue;
        }
        if (!isSeriesAuthorized(seriesId)) {
          entries.push({ transitionKey, type: message.type, seriesId, status: "skipped_unauthorized" });
          continue;
        }
        const check = existingExactOrConflict(message);
        if (check.state === "exact") {
          entries.push({
            transitionKey,
            type: message.type,
            seriesId,
            status: "already_applied_exact",
            rebroadcast: false,
          });
          continue;
        }
        if (check.state === "superseded") {
          entries.push({
            transitionKey,
            type: message.type,
            seriesId,
            status: "superseded",
            currentRevision: check.existing?.revision ?? null,
            outboxRevision: message.revision ?? null,
            rebroadcast: false,
          });
          continue;
        }
        if (check.state === "conflict") {
          entries.push({
            transitionKey,
            type: message.type,
            seriesId,
            status: "conflict",
            code: "SIGNATURE_CONFLICT",
            rebroadcast: false,
          });
          continue;
        }
        const res = await publishDurable(transitionKey, message.type, message, {
          faultHook,
          authorize: message.type === "training"
            ? () => controlVm.call(sessionTarget, ["recover_learner_report", message.manifest_id], { timeoutMs: 5000 })
            : undefined,
        });
        entries.push({
          transitionKey,
          type: message.type,
          seriesId,
          status: res.status,
          durableLocal: Boolean(res.durableLocal),
          reusedOutbox: Boolean(res.reusedOutbox),
          rebroadcast: Boolean(res.remoteReceipt?.broadcastAttempted),
          ...(res.code ? { code: res.code } : {}),
        });
      }
      return {
        status: "ok",
        recoveredCount: entries.filter((e) => e.status === "applied").length,
        entries,
      };
    },
    async prepareAndPublishExtension({
      seriesId,
      extraRounds,
      expectedNextManifestId = null,
      expectedBaseRound = null,
      expectedModelRevision = null,
      faultHook,
    } = {}) {
      if (!controller) throw new Error("Only controller sessions support prepareAndPublishExtension.");
      if (updatePending()) throw new Error("Wait for the engine update before adding rounds.");
      if (closed || controlFailure || !mesh || !credentials || !localStore || !engineVersion || locked || clearingCache) {
        const err = new Error("Controller session is not ready to publish.");
        err.code = "SESSION_UNAVAILABLE";
        throw err;
      }
      if (!isSeriesAuthorized(seriesId)) {
        const err = new Error(`Series '${seriesId}' is not authorized for this controller.`);
        err.code = "UNAUTHORIZED_SERIES";
        throw err;
      }
      if (isSeriesPaused(seriesId)) {
        const err = new Error(`Series '${seriesId}' is paused; resume it before extending.`);
        err.code = "SERIES_PAUSED";
        throw err;
      }
      return await serializeControllerOp(async () => {
        if (updatePending()) throw new Error("Wait for the engine update before adding rounds.");
        if (closed || controlFailure || !mesh || !credentials || !localStore || locked || clearingCache) {
          const err = new Error("Controller session is not ready to publish.");
          err.code = "SESSION_UNAVAILABLE";
          throw err;
        }
        if (isSeriesPaused(seriesId)) {
          const err = new Error(`Series '${seriesId}' is paused; resume it before extending.`);
          err.code = "SERIES_PAUSED";
          throw err;
        }
        let last;
        try {
          last = completedSeries(seriesId);
        } catch (reason) {
          const msg = reason?.message ?? "Series is not eligible for extension.";
          const err = new Error(msg);
          err.code = /canceled/i.test(msg)
            ? "SERIES_CANCELED"
            : (/reissue/i.test(msg) ? "SERIES_REISSUING" : "SERIES_INCOMPLETE");
          throw err;
        }
        if (expectedBaseRound != null && last.state.manifest.round !== expectedBaseRound) {
          const err = new Error(`Series '${seriesId}' latest completed round is ${last.state.manifest.round}, expected ${expectedBaseRound}.`);
          err.code = "SERIES_STATE_CHANGED";
          throw err;
        }
        if (expectedModelRevision && last.state.training?.model_revision !== expectedModelRevision) {
          const err = new Error(`Series '${seriesId}' latest trained checkpoint changed before extension publication.`);
          err.code = "SERIES_STATE_CHANGED";
          throw err;
        }
        const experiments = [...runs.values()].map(({ state }) => state);
        let next;
        try {
          next = prepareExtensionManifest(
            last.state.manifest,
            last.state.training,
            extraRounds,
            experiments,
            finalPanels.get(seriesId),
          );
        } catch (reason) {
          const msg = reason?.message ?? "Invalid extension manifest.";
          const err = new Error(msg);
          err.code = /overlap|seed|range|disjoint/i.test(msg) ? "INVALID_SEED_RANGE" : "INVALID_EXTENSION";
          throw err;
        }
        if (expectedNextManifestId && next.id !== expectedNextManifestId) {
          const err = new Error(`Computed extension manifest '${next.id}' does not match intended target '${expectedNextManifestId}'.`);
          err.code = "SERIES_STATE_CHANGED";
          throw err;
        }
        const transitionKey = `manifest:${next.id}`;
        const existingOutbox = await localStore.getOutboxRecord(transitionKey);
        if (existingOutbox?.message) {
          return await publishDurable(transitionKey, "manifest", next, { faultHook });
        }
        const { width, layers, heads } = last.state.manifest;
        const { model_revision, optimizer_steps, strategic_optimizer_steps } = last.state.training;
        try {
          await loadLearnedModel({
            digest: model_revision,
            width,
            layers,
            heads,
            step: optimizer_steps,
            strategicStep: strategic_optimizer_steps,
          }, { startTimeoutMs: mesh.ready.size ? prefetchStartTimeout : 0 });
        } catch (reason) {
          const msg = reason?.message ?? "Trained checkpoint failed verification.";
          const isValidation = /Adam state|magic|schema|mismatch|invalid|corrupt|decode|version/i.test(msg);
          const err = new Error(`Trained checkpoint ${model_revision.slice(0, 8)} ${isValidation ? "failed validation" : "is unavailable"}: ${msg}`);
          err.code = isValidation ? "CHECKPOINT_INVALID" : "CHECKPOINT_UNAVAILABLE";
          throw err;
        }
        return await publishDurable(transitionKey, "manifest", next, {
          faultHook,
          check: () => {
            if (isSeriesPaused(seriesId)) {
              throw new Error("Series was paused before extension signing.");
            }
            if (completedSeries(seriesId) !== last) {
              throw new Error("Series state changed before extension signing.");
            }
          },
        });
      });
    },
    async applyLifecycleRevisions({ seriesId, status, targets = [], holdAfter = null, faultHook } = {}) {
      if (!controller) throw new Error("Only controller sessions support applyLifecycleRevisions.");
      if (status !== "paused" && status !== "active") {
        const err = new Error("Controller lifecycle mutations only support 'paused' or 'active' status.");
        err.code = "BAD_ARGS";
        throw err;
      }
      if (closed || controlFailure || !mesh || !credentials || !localStore || locked || clearingCache) {
        return {
          status: "uncertain",
          code: "SESSION_UNAVAILABLE",
          message: "Controller session is not ready to publish lifecycle revisions.",
          results: [],
          allApplied: false,
          anyDurableLocal: false,
        };
      }
      if (!isSeriesAuthorized(seriesId)) {
        return {
          status: "rejected",
          code: "UNAUTHORIZED_SERIES",
          message: `Series '${seriesId}' is not authorized for this controller.`,
          results: [],
          allApplied: false,
          anyDurableLocal: false,
        };
      }
      return await serializeControllerOp(async () => {
        if (holdAfter === true && !pausedSeries.has(seriesId)) {
          pausedSeries.add(seriesId);
          await controlVm.call(sessionTarget, ["set_paused_series", [...pausedSeries]], { timeoutMs: 5000 });
          notify();
        }
        const sortedTargets = [...targets].sort((a, b) => a.manifestId.localeCompare(b.manifestId));
        const results = [];
        let halted = false;
        let haltedStatus = null;
        let haltedCode = null;
        let haltedMessage = null;

        for (let i = 0; i < sortedTargets.length; i++) {
          const target = sortedTargets[i];
          const run = runs.get(target.manifestId);
          if (!run) {
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: "absent",
              durableLocal: false,
              code: "MANIFEST_NOT_FOUND",
              message: `Manifest '${target.manifestId}' is not in the current replica.`,
            });
            halted = true;
            haltedStatus = "uncertain";
            haltedCode = "MANIFEST_NOT_FOUND";
            haltedMessage = `Manifest '${target.manifestId}' is not in the current replica.`;
            break;
          }
          if (run.state.manifest.series_id !== seriesId || run.state.manifest.eval_panel === "final") {
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: "rejected",
              durableLocal: false,
              code: "INVALID_TARGET",
              message: `Manifest '${target.manifestId}' is not an eligible development manifest for series '${seriesId}'.`,
            });
            halted = true;
            haltedStatus = "rejected";
            haltedCode = "INVALID_TARGET";
            haltedMessage = `Manifest '${target.manifestId}' is not an eligible development manifest for series '${seriesId}'.`;
            break;
          }
          if (run.state.lifecycle.status === "canceled") {
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: "rejected",
              durableLocal: false,
              code: "SERIES_CANCELED",
              message: `Manifest '${target.manifestId}' is already canceled.`,
            });
            halted = true;
            haltedStatus = "rejected";
            haltedCode = "SERIES_CANCELED";
            haltedMessage = `Manifest '${target.manifestId}' is already canceled.`;
            break;
          }
          const reissueChunks = status === "active" && Array.isArray(target.reissueChunks) && target.reissueChunks.length > 0
            ? [...target.reissueChunks].sort((a, b) => a - b)
            : [];
          const body = {
            manifest_id: target.manifestId,
            status,
            revision: target.revision,
            ...(status === "active" && reissueChunks.length > 0 ? { reissue_chunks: reissueChunks } : {}),
          };
          const transitionKey = `lifecycle:${target.manifestId}:${target.revision}`;
          const perTargetFault = (faultHook === "after_first_lifecycle_manifest" && i === 1)
            ? "after_outbox_before_apply"
            : (faultHook === "after_first_lifecycle_before_second_sign" && i === 1)
              ? "before_outbox_write"
              : (i === 0 ? faultHook : undefined);
          const pub = await publishDurable(transitionKey, "lifecycle", body, {
            faultHook: perTargetFault,
            check: () => {
              if (run.state.lifecycle.status === "canceled") {
                throw new Error(`Manifest '${target.manifestId}' was canceled before signing.`);
              }
              if (run.state.lifecycle.revision + 1 !== target.revision) {
                throw new Error(
                  `Manifest '${target.manifestId}' lifecycle revision is ${run.state.lifecycle.revision}, expected ${target.revision - 1}.`,
                );
              }
            },
          });
          results.push({
            manifestId: target.manifestId,
            revision: target.revision,
            status: pub.status,
            durableLocal: Boolean(pub.durableLocal),
            reusedOutbox: Boolean(pub.reusedOutbox),
            signature: pub.signedRecord?.signature ?? null,
            reissueChunks,
            remoteReceipt: pub.remoteReceipt ?? {
              broadcastAttempted: false,
              readyPeerCount: mesh?.ready?.size ?? 0,
              confirmedByPeer: false,
            },
            ...(pub.code ? { code: pub.code } : {}),
            ...(pub.message ? { message: pub.message } : {}),
          });
          if (pub.status !== "applied" && pub.status !== "already_applied_exact") {
            halted = true;
            haltedStatus = pub.status;
            haltedCode = pub.code ?? "LIFECYCLE_INCOMPLETE";
            haltedMessage = pub.message ?? `Lifecycle revision for '${target.manifestId}' did not complete.`;
            break;
          }
        }

        const allApplied = !halted && results.length === sortedTargets.length &&
          results.every((r) => r.status === "applied" || r.status === "already_applied_exact");
        const anyDurableLocal = results.some((r) => r.durableLocal);
        if (allApplied && holdAfter === false && pausedSeries.has(seriesId)) {
          pausedSeries.delete(seriesId);
          await controlVm.call(sessionTarget, ["set_paused_series", [...pausedSeries]], { timeoutMs: 5000 });
          notify();
        }
        return {
          status: allApplied ? "applied" : (anyDurableLocal ? "partial" : (haltedStatus ?? "uncertain")),
          ...(haltedCode ? { code: haltedCode } : {}),
          ...(haltedMessage ? { message: haltedMessage } : {}),
          allApplied,
          anyDurableLocal,
          results,
          remoteReceipt: {
            broadcastAttempted: results.some((r) => r.remoteReceipt?.broadcastAttempted),
            readyPeerCount: mesh?.ready?.size ?? 0,
            confirmedByPeer: false,
          },
        };
      });
    },
    async reconcileLifecycleRevisions({ seriesId, status, targets = [], holdAfter = null, faultHook } = {}) {
      if (!controller) throw new Error("Only controller sessions support reconcileLifecycleRevisions.");
      if (closed || controlFailure || !mesh || !credentials || !localStore) {
        return { status: "uncertain", code: "SESSION_UNAVAILABLE", results: [], allApplied: false };
      }
      return await serializeControllerOp(async () => {
        const sortedTargets = [...targets].sort((a, b) => a.manifestId.localeCompare(b.manifestId));
        const results = [];
        for (const target of sortedTargets) {
          const transitionKey = `lifecycle:${target.manifestId}:${target.revision}`;
          const reissueChunks = status === "active" && Array.isArray(target.reissueChunks) && target.reissueChunks.length > 0
            ? [...target.reissueChunks].sort((a, b) => a - b)
            : [];
          const expectedBody = {
            manifest_id: target.manifestId,
            status,
            revision: target.revision,
            ...(status === "active" && reissueChunks.length > 0 ? { reissue_chunks: reissueChunks } : {}),
          };
          const outbox = await localStore.getOutboxRecord(transitionKey);
          if (outbox?.message) {
            const pub = await publishDurable(transitionKey, "lifecycle", expectedBody, { faultHook });
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: pub.status,
              durableLocal: Boolean(pub.durableLocal),
              reusedOutbox: Boolean(pub.reusedOutbox),
              signature: pub.signedRecord?.signature ?? null,
              reissueChunks,
              remoteReceipt: pub.remoteReceipt ?? {
                broadcastAttempted: false,
                readyPeerCount: mesh?.ready?.size ?? 0,
                confirmedByPeer: false,
              },
              ...(pub.code ? { code: pub.code } : {}),
              ...(pub.message ? { message: pub.message } : {}),
            });
            continue;
          }
          const existing = runs.get(target.manifestId)?.state.lifecycle;
          if (existing && existing.revision === target.revision && recordMatchesBody(existing, "lifecycle", expectedBody)) {
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: "reconciled_from_replica",
              durableLocal: true,
              reusedOutbox: false,
              signature: existing.signature ?? null,
              reissueChunks,
              remoteReceipt: {
                broadcastAttempted: false,
                readyPeerCount: mesh?.ready?.size ?? 0,
                confirmedByPeer: false,
              },
            });
            continue;
          }
          if (existing && existing.revision > target.revision) {
            results.push({
              manifestId: target.manifestId,
              revision: target.revision,
              status: "superseded",
              durableLocal: false,
              reusedOutbox: false,
              currentRevision: existing.revision,
            });
            continue;
          }
          results.push({
            manifestId: target.manifestId,
            revision: target.revision,
            status: "absent",
            durableLocal: false,
            reusedOutbox: false,
          });
        }
        const allApplied = results.length === sortedTargets.length &&
          results.every((r) =>
            r.status === "applied" || r.status === "already_applied_exact" || r.status === "reconciled_from_replica");
        if (allApplied && holdAfter === false && pausedSeries.has(seriesId)) {
          pausedSeries.delete(seriesId);
          await controlVm.call(sessionTarget, ["set_paused_series", [...pausedSeries]], { timeoutMs: 5000 });
          notify();
        }
        return {
          status: allApplied ? "applied" : (results.some((r) => r.durableLocal) ? "partial" : "absent"),
          allApplied,
          results,
          remoteReceipt: {
            broadcastAttempted: results.some((r) => r.remoteReceipt?.broadcastAttempted),
            readyPeerCount: mesh?.ready?.size ?? 0,
            confirmedByPeer: false,
          },
        };
      });
    },
    close: () => {
      if (closed) return;
      closed = true;
      clearTimeout(notification);
      notification = undefined;
      releaseRuntime();
    },
    schedulerTick: async (nowMs = Date.now()) => {
      if (!controlVm || closed || controlFailure) return null;
      return await controlVm.call(sessionTarget, controlVm.tuple(controlVm.atom("tick"), nowMs), { timeoutMs: 5000 });
    },
    diagnostics: async () => ({
      ...snapshot(), controlFailure, paths: await mesh?.rtc.paths() ?? [], connections: mesh?.rtc.connections() ?? [],
    }),
    renewComputeLeases: (nowMs) => compute?.renewLeases(nowMs),
  };
}
