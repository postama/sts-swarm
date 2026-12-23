import { validRoom } from "../../web/protocol.mjs";
import {
  buildExperimentBehaviorReport,
  fetchBehaviorRollups,
  planBehaviorScope,
} from "./behavior_report.js";
import { buildLaunchPreview } from "./experiment_launch.js";
import {
  deriveObserverConnectionState,
  deriveObserverCoverage,
  deriveObserverReplicaState,
  sanitizeObserverMessage,
} from "./observer.js";
import {
  buildExperimentShowReport,
  buildExperimentsListReport,
  buildRoundProgressReport,
  buildRoundsCompareInputsReport,
  buildRoundsCompareReport,
} from "./observer_reports.js";
import {
  executeRoundReplay,
  executeRoundsAnalyze,
} from "./replay_report.js";

export const controllerSchemaVersion = 1;
export const controllerMethods = Object.freeze([
  "init",
  "status",
  "replica",
  "queryExperimentsList",
  "queryExperimentShow",
  "queryExperimentBehavior",
  "queryRoundsCompare",
  "queryRoundsCompareInputs",
  "queryRoundProgress",
  "queryRoundReplay",
  "queryRoundsAnalyze",
  "queryExperimentPreview",
  "loadAnalytics",
  "setAuthorizedSeries",
  "setPausedSeries",
  "enableProgression",
  "launchExperiment",
  "extendExperiment",
  "applyLifecycleRevisions",
  "reconcileLifecycleRevisions",
  "reconcileLaunch",
  "recoverOutbox",
  "close",
]);

const allowedConfigKeys = new Set([
  "room",
  "admin",
  "engineVersion",
  "signaling",
  "ice",
  "authorizedSeries",
  "pausedSeries",
]);
const hex64 = /^[0-9a-f]{64}$/;

function plainCopy(value) {
  return JSON.parse(JSON.stringify(value));
}

export function validateControllerConfig(config) {
  if (!config || typeof config !== "object" || Array.isArray(config)) {
    throw new Error("Controller configuration must be a plain object.");
  }
  const unknown = Object.keys(config).filter((key) => !allowedConfigKeys.has(key));
  if (unknown.length) {
    throw new Error(`Unexpected controller configuration keys: ${unknown.sort().join(", ")}.`);
  }
  const room = typeof config.room === "string" ? config.room.trim() : "";
  if (!room) throw new Error("Controller requires a room name.");
  if (!validRoom(room)) {
    throw new Error("Controller room must use 1-64 letters, digits, hyphens, or underscores.");
  }
  const admin = typeof config.admin === "string" ? config.admin.trim() : "";
  if (!hex64.test(admin)) {
    throw new Error("Controller requires the swarm's Ed25519 public key (64 lowercase hex digits).");
  }
  const engineVersion = typeof config.engineVersion === "string" ? config.engineVersion.trim() : "";
  if (!hex64.test(engineVersion)) {
    throw new Error("Controller requires an expected engine version (64 lowercase hex digits).");
  }

  let signaling;
  if (config.signaling !== undefined) {
    if (typeof config.signaling !== "string" || !config.signaling.trim()) {
      throw new Error("Controller signaling URL must be a ws:// or wss:// URL.");
    }
    let parsed;
    try {
      parsed = new URL(config.signaling);
    } catch {
      throw new Error("Controller signaling URL must be a valid ws:// or wss:// URL.");
    }
    if (!["ws:", "wss:"].includes(parsed.protocol) || parsed.username || parsed.password) {
      throw new Error("Controller signaling URL must be a ws:// or wss:// URL without embedded credentials.");
    }
    signaling = config.signaling.trim();
  }

  let ice = "";
  if (config.ice !== undefined) {
    if (typeof config.ice !== "string") {
      throw new Error("Controller ice configuration must be a JSON array string.");
    }
    if (config.ice.trim()) {
      let parsed;
      try {
        parsed = JSON.parse(config.ice);
      } catch {
        throw new Error("Controller ice configuration must be a valid JSON array string.");
      }
      if (!Array.isArray(parsed)) {
        throw new Error("Controller ice configuration must be a JSON array string.");
      }
    }
    ice = config.ice;
  }

  let authorizedSeries = [];
  if (config.authorizedSeries !== undefined) {
    if (!Array.isArray(config.authorizedSeries) ||
        config.authorizedSeries.some((id) => typeof id !== "string" || !id.trim())) {
      throw new Error("Controller authorizedSeries must be an array of non-empty series IDs.");
    }
    authorizedSeries = [...new Set(config.authorizedSeries.map((id) => id.trim()))].sort();
  }

  let pausedSeries = [];
  if (config.pausedSeries !== undefined) {
    if (!Array.isArray(config.pausedSeries) ||
        config.pausedSeries.some((id) => typeof id !== "string" || !id.trim())) {
      throw new Error("Controller pausedSeries must be an array of non-empty series IDs.");
    }
    pausedSeries = [...new Set(config.pausedSeries.map((id) => id.trim()))].sort();
  }

  return {
    room,
    admin,
    engineVersion,
    ...(signaling !== undefined ? { signaling } : {}),
    ice,
    authorizedSeries,
    pausedSeries,
  };
}

export function createControllerAdapter({ createSession, now = () => Date.now() }) {
  let session;
  let initialized = false;
  let initializing = false;
  let closed = false;
  let expectedEngineVersion = null;
  let lastError = "";
  const closeController = new AbortController();

  function ensureSession() {
    if (!session) session = createSession(() => {}, { mode: "controller" });
    return session;
  }

  function buildStatusFromSnapshot(snap, observedAt = now()) {
    const rawError = snap?.error || (snap?.locked ? "Private room admission was rejected." : lastError);
    const sanitizedError = sanitizeObserverMessage(rawError);
    const coverage = deriveObserverCoverage(snap?.experiments ?? []);
    const connectionState = deriveObserverConnectionState(snap, {
      initialized,
      initializing,
      closed,
      error: sanitizedError,
    });
    const replicaState = deriveObserverReplicaState(connectionState, coverage, snap);
    return plainCopy({
      schemaVersion: controllerSchemaVersion,
      mode: "controller",
      observedAt,
      initialized,
      initializing,
      closed,
      peerId: snap?.peerId ?? null,
      room: initialized ? (snap?.room ?? null) : null,
      publicKey: snap?.publicKey ?? null,
      engineVersion: snap?.engineVersion ?? null,
      expectedEngineVersion: expectedEngineVersion ?? snap?.expectedEngineVersion ?? null,
      runtime: snap?.runtime ?? "control_plane",
      workers: snap?.workers ?? 0,
      canSign: Boolean(snap?.canSign),
      hasBackup: false,
      progressionEnabled: Boolean(snap?.progressionEnabled),
      authorizedSeries: Array.isArray(snap?.authorizedSeries) ? [...snap.authorizedSeries] : [],
      pausedSeries: Array.isArray(snap?.pausedSeries) ? [...snap.pausedSeries] : [],
      otpReady: Boolean(snap?.otpReady),
      controlFailed: Boolean(snap?.controlFailed),
      schedulerTicks: snap?.schedulerTicks ?? 0,
      lastSchedulerTickAt: snap?.lastSchedulerTickAt ?? null,
      error: sanitizedError,
      connection: {
        state: connectionState,
        relayAdmitted: Boolean(snap?.joined),
        connecting: Boolean(snap?.connecting),
        admissionRejected: Boolean(snap?.locked),
        readyPeerCount: snap?.connected ?? 0,
        readyPeers: [...(snap?.readyPeers ?? [])],
        applyingSync: Boolean(snap?.applyingSync),
        receivedSyncBatches: snap?.sync?.receivedBatches ?? 0,
        lastSyncBatchAt: snap?.sync?.lastBatchAt ?? null,
        engineMismatch: Boolean(snap?.engineMismatch),
      },
      replica: {
        state: replicaState,
        experimentCount: coverage.trackedManifests,
        trackedManifests: coverage.trackedManifests,
        expectedResultChunks: coverage.expectedResultChunks,
        observedResultChunks: coverage.observedResultChunks,
        completedManifests: coverage.completedManifests,
        learnedModelCount: snap?.learnedModels?.length ?? 0,
        localStorageStatus: snap?.localStorageStatus ?? "",
      },
    });
  }

  function buildStatus() {
    return buildStatusFromSnapshot(session?.snapshot(), now());
  }

  function requireInitializedSnapshot() {
    if (closed) throw new Error("Controller session is closed.");
    if (!initialized || !session) throw new Error("Controller session is not initialized.");
    const observedAt = now();
    const snap = session.snapshot();
    return { observedAt, snap, status: buildStatusFromSnapshot(snap, observedAt) };
  }

  async function init(config) {
    if (closed) throw new Error("Controller session is closed.");
    if (initialized || initializing) throw new Error("Controller session is already initialized.");
    const validated = validateControllerConfig(config);
    initializing = true;
    expectedEngineVersion = validated.engineVersion;
    lastError = "";
    try {
      const target = ensureSession();
      await target.connect(validated);
      if (closed) {
        target.close?.();
        throw new Error("Controller session is closed.");
      }
      initialized = true;
      return buildStatus();
    } catch (reason) {
      if (closed) {
        session?.close?.();
        throw new Error("Controller session is closed.");
      }
      const code = reason?.code ? `[${reason.code}] ` : "";
      const message = sanitizeObserverMessage(reason?.message ?? "Controller initialization failed.");
      lastError = message;
      throw new Error(`${code}${message}`);
    } finally {
      initializing = false;
    }
  }

  function status() {
    return buildStatus();
  }

  function replica() {
    const { snap } = requireInitializedSnapshot();
    return plainCopy({
      schemaVersion: controllerSchemaVersion,
      observedAt: now(),
      room: snap.room,
      publicKey: snap.publicKey ?? null,
      engineVersion: snap.engineVersion ?? null,
      connection: {
        relayAdmitted: Boolean(snap.joined),
        admissionRejected: Boolean(snap.locked),
        readyPeerCount: snap.connected ?? 0,
        applyingSync: Boolean(snap.applyingSync),
        receivedSyncBatches: snap.sync?.receivedBatches ?? 0,
        lastSyncBatchAt: snap.sync?.lastBatchAt ?? null,
      },
      experiments: (snap.experiments ?? []).map(({ manifest, lifecycle, results, training, leaseCount }) => ({
        manifest,
        lifecycle,
        results,
        training: training ?? null,
        leaseCount,
      })),
      learnedModels: snap.learnedModels ?? [],
      finalPanels: snap.finalPanels ?? {},
      finalConflicts: snap.finalConflicts ?? {},
    });
  }

  async function loadAnalytics(digest) {
    requireInitializedSnapshot();
    if (typeof digest !== "string" || !hex64.test(digest)) {
      throw new Error("Analytics digest must be 64 lowercase hex digits.");
    }
    try {
      return plainCopy(await session.loadAnalytics(digest));
    } catch (reason) {
      throw new Error(sanitizeObserverMessage(reason?.message ?? "Analytics unavailable."));
    }
  }

  function queryExperimentsList(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = buildExperimentsListReport(snap, {
      limit: options?.limit,
      peers: snap.compute ?? [],
    });
    return plainCopy({ status: controllerStatus, ...result });
  }

  function queryExperimentShow(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = buildExperimentShowReport(snap, {
      seriesId: options?.seriesId,
      limit: options?.limit,
      beforeRound: options?.beforeRound,
      peers: snap.compute ?? [],
      runtime: {
        engineVersion: snap.engineVersion,
        rustWasmSha256: snap.rustWasmSha256,
        schemaSha256: snap.schemaSha256,
        trainerSha256: snap.trainerSha256,
      },
    });
    return plainCopy({ status: controllerStatus, ...result });
  }

  async function queryExperimentBehavior(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const planned = planBehaviorScope(snap, options);
    if (!planned.ok) {
      return plainCopy({ status: controllerStatus, ...planned });
    }
    const { rollupOutcomes, fetchMeta } = await fetchBehaviorRollups({
      digests: planned.scope.digestsToFetch,
      loadAnalytics: (digest, opts) => session.loadAnalytics(digest, opts),
      timeoutMs: planned.scope.params.timeoutMs,
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Controller session is closed.");
    const result = buildExperimentBehaviorReport(planned.scope, { rollupOutcomes, fetchMeta });
    return plainCopy({ status: controllerStatus, ...result });
  }

  function queryRoundsCompare(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = buildRoundsCompareReport(snap, {
      seriesId: options?.seriesId,
      baselineRound: options?.baselineRound,
      comparisonRound: options?.comparisonRound,
      seed: options?.seed,
    });
    return plainCopy({ status: controllerStatus, ...result });
  }

  async function queryRoundsCompareInputs(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = await buildRoundsCompareInputsReport(snap, {
      seriesId: options?.seriesId,
      baselineRound: options?.baselineRound,
      comparisonRound: options?.comparisonRound,
      offset: options?.offset,
      limit: options?.limit,
    });
    return plainCopy({ status: controllerStatus, ...result });
  }

  function queryRoundProgress(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = buildRoundProgressReport(snap, {
      seriesId: options?.seriesId,
      round: options?.round,
    });
    return plainCopy({ status: controllerStatus, ...result });
  }

  async function queryRoundReplay(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = await executeRoundReplay({
      replica: snap,
      options,
      replayAvailability: (digest) => Boolean(session.replayAvailability?.(digest)),
      inspect: (manifestId, chunkIndex, seed, opts) => session.inspect(manifestId, chunkIndex, seed, opts),
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Controller session is closed.");
    return plainCopy({ status: controllerStatus, ...result });
  }

  async function queryRoundsAnalyze(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const result = await executeRoundsAnalyze({
      replica: snap,
      options,
      replayAvailability: (digest) => Boolean(session.replayAvailability?.(digest)),
      inspect: (manifestId, chunkIndex, seed, opts) => session.inspect(manifestId, chunkIndex, seed, opts),
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Controller session is closed.");
    return plainCopy({ status: controllerStatus, ...result });
  }

  function queryExperimentPreview(options = {}) {
    const { snap, status: controllerStatus } = requireInitializedSnapshot();
    const revisions = snap.learnedModels ?? [];
    const learnedModels = new Map(revisions.map((rev) => [rev.digest, rev]));
    try {
      const preview = buildLaunchPreview({
        config: options?.config,
        revisions,
        learnedModels,
        experiments: snap.experiments ?? [],
        scheduleLimit: options?.scheduleLimit,
        observation: {
          replicaState: controllerStatus.replica?.state,
          connectionState: controllerStatus.connection?.state,
          applyingSync: Boolean(controllerStatus.connection?.applyingSync),
        },
      });
      return plainCopy({
        status: controllerStatus,
        ok: true,
        report: { preview },
      });
    } catch (reason) {
      const field = reason?.field ?? null;
      const code = reason?.code ?? "INVALID_LAUNCH_PROPOSAL";
      const message = sanitizeObserverMessage(reason?.message ?? "Launch proposal is invalid.");
      return plainCopy({
        status: controllerStatus,
        ok: false,
        error: {
          code,
          message,
          details: field ? { issues: [{ field, code, message }] } : undefined,
        },
      });
    }
  }

  async function setAuthorizedSeries(seriesIds) {
    requireInitializedSnapshot();
    const updated = await session.setAuthorizedSeries(seriesIds);
    return plainCopy({
      ok: true,
      authorizedSeries: updated,
      status: buildStatus(),
    });
  }

  async function setPausedSeries(seriesIds) {
    requireInitializedSnapshot();
    const updated = await session.setPausedSeries(seriesIds);
    return plainCopy({
      ok: true,
      pausedSeries: updated,
      status: buildStatus(),
    });
  }

  async function enableProgression(enabled) {
    requireInitializedSnapshot();
    const active = await session.enableProgression(enabled);
    return plainCopy({
      ok: true,
      progressionEnabled: active,
      status: buildStatus(),
    });
  }

  async function launchExperiment(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.prepareAndPublishLaunch({
        seriesId: options?.seriesId,
        config: options?.config,
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: result.status === "applied" || result.status === "already_applied_exact",
        status: buildStatus(),
        publication: result,
        ...(result.status === "applied" || result.status === "already_applied_exact"
          ? {}
          : {
            error: {
              code: result.code ?? "PUBLICATION_FAILED",
              message: sanitizeObserverMessage(result.message ?? "Launch publication failed."),
            },
          }),
      });
    } catch (reason) {
      const field = reason?.field ?? null;
      const code = reason?.code ?? "INVALID_LAUNCH_PROPOSAL";
      const message = sanitizeObserverMessage(reason?.message ?? "Launch failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: {
          code,
          message,
          details: field ? { issues: [{ field, code, message }] } : undefined,
        },
      });
    }
  }

  async function extendExperiment(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.prepareAndPublishExtension({
        seriesId: options?.seriesId,
        extraRounds: options?.extraRounds,
        expectedNextManifestId: options?.expectedNextManifestId,
        expectedBaseRound: options?.expectedBaseRound,
        expectedModelRevision: options?.expectedModelRevision,
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: result.status === "applied" || result.status === "already_applied_exact",
        status: buildStatus(),
        publication: result,
        ...(result.status === "applied" || result.status === "already_applied_exact"
          ? {}
          : {
            error: {
              code: result.code ?? "EXTENSION_FAILED",
              message: sanitizeObserverMessage(result.message ?? "Extension publication failed."),
            },
          }),
      });
    } catch (reason) {
      const code = reason?.code ?? "INVALID_EXTENSION";
      const message = sanitizeObserverMessage(reason?.message ?? "Series extension failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: { code, message },
      });
    }
  }

  async function applyLifecycleRevisions(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.applyLifecycleRevisions({
        seriesId: options?.seriesId,
        status: options?.status,
        targets: options?.targets,
        holdAfter: options?.holdAfter,
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: Boolean(result.allApplied),
        status: buildStatus(),
        publication: result,
        ...(result.allApplied
          ? {}
          : {
            error: {
              code: result.code ?? "LIFECYCLE_INCOMPLETE",
              message: sanitizeObserverMessage(result.message ?? "Lifecycle update did not complete for all targets."),
            },
          }),
      });
    } catch (reason) {
      const code = reason?.code ?? "LIFECYCLE_FAILED";
      const message = sanitizeObserverMessage(reason?.message ?? "Lifecycle update failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: { code, message },
      });
    }
  }

  async function reconcileLifecycleRevisions(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.reconcileLifecycleRevisions({
        seriesId: options?.seriesId,
        status: options?.status,
        targets: options?.targets,
        holdAfter: options?.holdAfter,
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: true,
        status: buildStatus(),
        reconciliation: result,
      });
    } catch (reason) {
      const code = reason?.code ?? "RECONCILIATION_FAILED";
      const message = sanitizeObserverMessage(reason?.message ?? "Lifecycle reconciliation failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: { code, message },
      });
    }
  }

  async function reconcileLaunch(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.reconcileLaunch({
        manifestId: options?.manifestId,
        seriesId: options?.seriesId,
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: true,
        status: buildStatus(),
        reconciliation: result,
      });
    } catch (reason) {
      const code = reason?.code ?? "RECONCILIATION_FAILED";
      const message = sanitizeObserverMessage(reason?.message ?? "Launch reconciliation failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: { code, message },
      });
    }
  }

  async function recoverOutbox(options = {}) {
    requireInitializedSnapshot();
    try {
      const result = await session.recoverOutbox({
        faultHook: options?.faultHook,
      });
      return plainCopy({
        ok: true,
        status: buildStatus(),
        recovery: result,
      });
    } catch (reason) {
      const code = reason?.code ?? "OUTBOX_RECOVERY_FAILED";
      const message = sanitizeObserverMessage(reason?.message ?? "Outbox recovery failed.");
      return plainCopy({
        ok: false,
        status: buildStatus(),
        error: { code, message },
      });
    }
  }

  function close() {
    if (closed) return { closed: true };
    closed = true;
    initialized = false;
    closeController.abort(new Error("Controller session is closed."));
    session?.close?.();
    return { closed: true };
  }

  return Object.freeze({
    init,
    status,
    replica,
    queryExperimentsList,
    queryExperimentShow,
    queryExperimentBehavior,
    queryRoundsCompare,
    queryRoundsCompareInputs,
    queryRoundProgress,
    queryRoundReplay,
    queryRoundsAnalyze,
    queryExperimentPreview,
    loadAnalytics,
    setAuthorizedSeries,
    setPausedSeries,
    enableProgression,
    launchExperiment,
    extendExperiment,
    applyLifecycleRevisions,
    reconcileLifecycleRevisions,
    reconcileLaunch,
    recoverOutbox,
    close,
  });
}
