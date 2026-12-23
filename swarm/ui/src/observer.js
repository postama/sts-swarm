import { validRoom } from "../../web/protocol.mjs";
import {
  buildExperimentBehaviorReport,
  fetchBehaviorRollups,
  planBehaviorScope,
} from "./behavior_report.js";
import { buildLaunchPreview } from "./experiment_launch.js";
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

export const observerSchemaVersion = 1;
export const observerMethods = Object.freeze([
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
  "close",
]);

const allowedConfigKeys = new Set(["room", "admin", "engineVersion", "signaling", "ice", "invite"]);
const hex64 = /^[0-9a-f]{64}$/;

export function sanitizeObserverMessage(message, secretToken = null) {
  let text = typeof message === "string" ? message : String(message ?? "");
  if (secretToken) text = text.split(secretToken).join("[redacted]");
  return text.replace(/([?&]invite=)[^&\s#]+/gi, "$1[redacted]");
}

export function validateObserverConfig(config) {
  if (!config || typeof config !== "object" || Array.isArray(config)) {
    throw new Error("Observer configuration must be a plain object.");
  }
  const unknown = Object.keys(config).filter((key) => !allowedConfigKeys.has(key));
  if (unknown.length) {
    throw new Error(`Unexpected observer configuration keys: ${unknown.sort().join(", ")}.`);
  }
  const room = typeof config.room === "string" ? config.room.trim() : "";
  if (!room) throw new Error("Observer requires a room name.");
  if (!validRoom(room)) {
    throw new Error("Observer room must use 1-64 letters, digits, hyphens, or underscores.");
  }
  const admin = typeof config.admin === "string" ? config.admin.trim() : "";
  if (!hex64.test(admin)) {
    throw new Error("Observer requires the swarm's Ed25519 public key (64 lowercase hex digits).");
  }
  const engineVersion = typeof config.engineVersion === "string" ? config.engineVersion.trim() : "";
  if (!hex64.test(engineVersion)) {
    throw new Error("Observer requires an expected engine version (64 lowercase hex digits).");
  }

  let signaling;
  if (config.signaling !== undefined) {
    if (typeof config.signaling !== "string" || !config.signaling.trim()) {
      throw new Error("Observer signaling URL must be a ws:// or wss:// URL.");
    }
    let parsed;
    try {
      parsed = new URL(config.signaling);
    } catch {
      throw new Error("Observer signaling URL must be a valid ws:// or wss:// URL.");
    }
    if (!["ws:", "wss:"].includes(parsed.protocol) || parsed.username || parsed.password) {
      throw new Error("Observer signaling URL must be a ws:// or wss:// URL without embedded credentials.");
    }
    signaling = config.signaling.trim();
  }

  let ice = "";
  if (config.ice !== undefined) {
    if (typeof config.ice !== "string") {
      throw new Error("Observer ice configuration must be a JSON array string.");
    }
    if (config.ice.trim()) {
      let parsed;
      try {
        parsed = JSON.parse(config.ice);
      } catch {
        throw new Error("Observer ice configuration must be a valid JSON array string.");
      }
      if (!Array.isArray(parsed)) {
        throw new Error("Observer ice configuration must be a JSON array.");
      }
    }
    ice = config.ice;
  }

  let invite;
  if (config.invite !== undefined && config.invite !== null) {
    if (typeof config.invite !== "string" || !config.invite.trim() || /\s/.test(config.invite)) {
      throw new Error("Observer invite must be a non-empty token string.");
    }
    invite = config.invite;
  }

  return {
    room,
    admin,
    engineVersion,
    ...(signaling !== undefined ? { signaling } : {}),
    ice,
    ...(invite !== undefined ? { invite } : {}),
  };
}

function plainCopy(value) {
  return JSON.parse(JSON.stringify(value));
}

export function deriveObserverCoverage(experiments = []) {
  let trackedManifests = 0;
  let expectedResultChunks = 0;
  let observedResultChunks = 0;
  let completedManifests = 0;
  for (const entry of experiments) {
    trackedManifests += 1;
    const expected = Number.isInteger(entry?.manifest?.chunk_count) && entry.manifest.chunk_count >= 0
      ? entry.manifest.chunk_count
      : 0;
    const observed = Array.isArray(entry?.results) ? entry.results.length : 0;
    expectedResultChunks += expected;
    observedResultChunks += observed;
    if (expected > 0 && observed >= expected) completedManifests += 1;
  }
  return {
    trackedManifests,
    expectedResultChunks,
    observedResultChunks,
    completedManifests,
  };
}

export function deriveObserverConnectionState(snap, { initialized, initializing, closed, error }) {
  if (closed) return "closed";
  if (!initialized) {
    if (initializing) return "starting";
    return error ? "failed" : "uninitialized";
  }
  if (snap?.controlFailed) return "control_failed";
  if (snap?.engineMismatch) return "engine_mismatch";
  if (snap?.locked) return "admission_rejected";
  const relayAdmitted = Boolean(snap?.joined);
  const readyPeerCount = snap?.connected ?? 0;
  const applyingSync = Boolean(snap?.applyingSync);
  const receivedSyncBatches = snap?.sync?.receivedBatches ?? 0;
  if (applyingSync) return "syncing";
  if (relayAdmitted && readyPeerCount > 0 && receivedSyncBatches > 0) return "synced";
  if (!relayAdmitted && readyPeerCount > 0) return "direct_peers_only";
  if (relayAdmitted && readyPeerCount > 0) return "connected_peers";
  if (relayAdmitted) return "relay_only";
  if (snap?.connecting) return "connecting";
  return "disconnected";
}

export function deriveObserverReplicaState(connectionState, coverage, snap) {
  if (coverage.trackedManifests === 0) return "empty";
  if (snap?.applyingSync) return "syncing";
  const readyPeerCount = snap?.connected ?? 0;
  const receivedSyncBatches = snap?.sync?.receivedBatches ?? 0;
  if (readyPeerCount > 0 && receivedSyncBatches > 0) return "synced";
  if (!snap?.joined && readyPeerCount === 0 && connectionState !== "starting") return "cached_offline";
  return "cached";
}

export function createObserverAdapter({ createSession, now = () => Date.now() }) {
  let session;
  let initialized = false;
  let initializing = false;
  let closed = false;
  let expectedEngineVersion = null;
  let secretToken = null;
  let lastError = "";
  const closeController = new AbortController();

  function ensureSession() {
    if (!session) session = createSession(() => {}, { mode: "observer" });
    return session;
  }

  function buildStatusFromSnapshot(snap, observedAt = now()) {
    const rawError = snap?.error || (snap?.locked ? "Private room admission was rejected." : lastError);
    const sanitizedError = sanitizeObserverMessage(rawError, secretToken);
    const coverage = deriveObserverCoverage(snap?.experiments ?? []);
    const connectionState = deriveObserverConnectionState(snap, {
      initialized,
      initializing,
      closed,
      error: sanitizedError,
    });
    const replicaState = deriveObserverReplicaState(connectionState, coverage, snap);
    return plainCopy({
      schemaVersion: observerSchemaVersion,
      mode: "observer",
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
      hasBackup: Boolean(snap?.hasBackup),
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

  async function init(config) {
    if (closed) throw new Error("Observer session is closed.");
    if (initialized || initializing) throw new Error("Observer session is already initialized.");
    const validated = validateObserverConfig(config);
    initializing = true;
    expectedEngineVersion = validated.engineVersion;
    secretToken = validated.invite ?? null;
    lastError = "";
    try {
      const target = ensureSession();
      await target.connect(validated);
      if (closed) {
        target.close?.();
        secretToken = null;
        throw new Error("Observer session is closed.");
      }
      initialized = true;
      return buildStatus();
    } catch (reason) {
      if (closed) {
        session?.close?.();
        secretToken = null;
        throw new Error("Observer session is closed.");
      }
      const message = sanitizeObserverMessage(reason?.message ?? "Observer initialization failed.", secretToken);
      lastError = message;
      throw new Error(message);
    } finally {
      initializing = false;
    }
  }

  function status() {
    return buildStatus();
  }

  function replica() {
    if (closed) throw new Error("Observer session is closed.");
    if (!initialized || !session) throw new Error("Observer session is not initialized.");
    const snap = session.snapshot();
    return plainCopy({
      schemaVersion: observerSchemaVersion,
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
    if (closed) throw new Error("Observer session is closed.");
    if (!initialized || !session) throw new Error("Observer session is not initialized.");
    if (typeof digest !== "string" || !hex64.test(digest)) {
      throw new Error("Analytics digest must be 64 lowercase hex digits.");
    }
    try {
      return plainCopy(await session.loadAnalytics(digest));
    } catch (reason) {
      throw new Error(sanitizeObserverMessage(reason?.message ?? "Analytics unavailable.", secretToken));
    }
  }

  function requireInitializedSnapshot() {
    if (closed) throw new Error("Observer session is closed.");
    if (!initialized || !session) throw new Error("Observer session is not initialized.");
    const observedAt = now();
    const snap = session.snapshot();
    return { observedAt, snap, status: buildStatusFromSnapshot(snap, observedAt) };
  }

  function queryExperimentsList(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = buildExperimentsListReport(snap, {
      limit: options?.limit,
      peers: snap.compute ?? [],
    });
    return plainCopy({ status: observerStatus, ...result });
  }

  function queryExperimentShow(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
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
    return plainCopy({ status: observerStatus, ...result });
  }

  async function queryExperimentBehavior(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const planned = planBehaviorScope(snap, options);
    if (!planned.ok) {
      return plainCopy({ status: observerStatus, ...planned });
    }
    const { rollupOutcomes, fetchMeta } = await fetchBehaviorRollups({
      digests: planned.scope.digestsToFetch,
      loadAnalytics: (digest, opts) => session.loadAnalytics(digest, opts),
      timeoutMs: planned.scope.params.timeoutMs,
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Observer session is closed.");
    const result = buildExperimentBehaviorReport(planned.scope, { rollupOutcomes, fetchMeta });
    return plainCopy({ status: observerStatus, ...result });
  }

  function queryRoundsCompare(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = buildRoundsCompareReport(snap, {
      seriesId: options?.seriesId,
      baselineRound: options?.baselineRound,
      comparisonRound: options?.comparisonRound,
      seed: options?.seed,
    });
    return plainCopy({ status: observerStatus, ...result });
  }

  async function queryRoundsCompareInputs(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = await buildRoundsCompareInputsReport(snap, {
      seriesId: options?.seriesId,
      baselineRound: options?.baselineRound,
      comparisonRound: options?.comparisonRound,
      offset: options?.offset,
      limit: options?.limit,
    });
    return plainCopy({ status: observerStatus, ...result });
  }

  function queryRoundProgress(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = buildRoundProgressReport(snap, {
      seriesId: options?.seriesId,
      round: options?.round,
    });
    return plainCopy({ status: observerStatus, ...result });
  }

  async function queryRoundReplay(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = await executeRoundReplay({
      replica: snap,
      options,
      replayAvailability: (digest) => Boolean(session.replayAvailability?.(digest)),
      inspect: (manifestId, chunkIndex, seed, opts) => session.inspect(manifestId, chunkIndex, seed, opts),
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Observer session is closed.");
    return plainCopy({ status: observerStatus, ...result });
  }

  async function queryRoundsAnalyze(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
    const result = await executeRoundsAnalyze({
      replica: snap,
      options,
      replayAvailability: (digest) => Boolean(session.replayAvailability?.(digest)),
      inspect: (manifestId, chunkIndex, seed, opts) => session.inspect(manifestId, chunkIndex, seed, opts),
      signal: closeController.signal,
      now,
    });
    if (closed) throw new Error("Observer session is closed.");
    return plainCopy({ status: observerStatus, ...result });
  }

  function queryExperimentPreview(options = {}) {
    const { snap, status: observerStatus } = requireInitializedSnapshot();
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
          replicaState: observerStatus.replica?.state,
          connectionState: observerStatus.connection?.state,
          applyingSync: Boolean(observerStatus.connection?.applyingSync),
        },
      });
      return plainCopy({
        status: observerStatus,
        ok: true,
        report: { preview },
      });
    } catch (reason) {
      const field = reason?.field ?? null;
      const code = reason?.code ?? "INVALID_LAUNCH_PROPOSAL";
      const message = sanitizeObserverMessage(reason?.message ?? "Launch proposal is invalid.", secretToken);
      return plainCopy({
        status: observerStatus,
        ok: false,
        error: {
          code,
          message,
          details: field ? { issues: [{ field, code, message }] } : undefined,
        },
      });
    }
  }

  function close() {
    if (closed) return { closed: true };
    closed = true;
    initialized = false;
    closeController.abort(new Error("Observer session is closed."));
    session?.close?.();
    secretToken = null;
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
    close,
  });
}
