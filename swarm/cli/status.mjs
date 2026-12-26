import { DAEMON_SCHEMA_VERSION, redactSecret } from "./config.mjs";
import { BUDGET_CAVEATS } from "./controller_budget.mjs";

export function deriveOverallState({ daemonState, browserState, observerStatus, error }) {
  if (daemonState === "stopped") return "stopped";
  if (daemonState === "stopping") return "stopping";
  if (daemonState === "starting" || daemonState === "reconnecting") return "starting";
  if (browserState === "unavailable" || browserState === "stopped") return "browser_unavailable";
  if (error?.code === "ENGINE_MISMATCH" || observerStatus?.connection?.engineMismatch) return "engine_mismatch";
  if (observerStatus?.controlFailed) return "browser_unavailable";
  if (observerStatus?.connection?.admissionRejected) return "admission_rejected";
  if (!observerStatus?.initialized) return "starting";

  const connState = observerStatus.connection?.state;
  const tracked = observerStatus.replica?.trackedManifests ?? observerStatus.replica?.experimentCount ?? 0;

  if (connState === "syncing") return "syncing";
  if (connState === "synced") return "synced_live";
  if (connState === "direct_peers_only") return "direct_peers_only";
  if (connState === "connected_peers" || connState === "relay_only") {
    return tracked > 0 ? "cached_online" : "empty_replica";
  }
  if (connState === "connecting" || connState === "disconnected") {
    if (tracked > 0) return "cached_offline";
    return connState === "connecting" ? "relay_unavailable" : "empty_replica";
  }
  return tracked > 0 ? "cached_offline" : "empty_replica";
}

export function buildDaemonStatus({
  now = () => Date.now(),
  config,
  paths,
  daemonState,
  daemonPid,
  startedAt,
  browserState,
  browserPid,
  pageLoaded,
  observerStatus,
  controllerSummary = null,
  error = null,
  secret = null,
}) {
  const sanitizedError = error
    ? {
      code: error.code ?? "INTERNAL_ERROR",
      message: redactSecret(error.message ?? String(error), secret),
    }
    : (observerStatus?.error
      ? {
        code: observerStatus.connection?.admissionRejected
          ? "ADMISSION_REJECTED"
          : (observerStatus.connection?.engineMismatch ? "ENGINE_MISMATCH" : "OBSERVER_ERROR"),
        message: redactSecret(observerStatus.error, secret),
      }
      : null);

  const trackedManifests = observerStatus?.replica?.trackedManifests ?? observerStatus?.replica?.experimentCount ?? 0;
  const expectedResultChunks = observerStatus?.replica?.expectedResultChunks ?? 0;
  const observedResultChunks = observerStatus?.replica?.observedResultChunks ?? 0;
  const completedManifests = observerStatus?.replica?.completedManifests ?? 0;
  const readyPeers = Array.isArray(observerStatus?.connection?.readyPeers)
    ? observerStatus.connection.readyPeers.slice(0, 128)
    : [];

  const mode = config?.mode ?? observerStatus?.mode ?? "observer";
  const overallState = deriveOverallState({
    daemonState,
    browserState,
    observerStatus,
    error: sanitizedError,
  });

  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    mode,
    observedAt: now(),
    state: overallState,
    engineUpdate: observerStatus?.engineUpdate ?? { status: "idle", targetVersion: null },
    updatingPeers: observerStatus?.updatingPeers ?? {},
    scope: {
      origin: config?.origin ?? null,
      room: config?.room ?? observerStatus?.room ?? null,
      admin: config?.admin ?? observerStatus?.publicKey ?? null,
      engineVersion: observerStatus?.engineVersion ?? null,
      expectedEngineVersion: config?.engineVersion ?? observerStatus?.expectedEngineVersion ?? null,
    },
    daemon: {
      state: daemonState,
      pid: daemonPid ?? null,
      stateDir: paths.stateDir,
      profileDir: config?.profileDir ?? paths.defaultProfileDir,
      socketPath: paths.socketPath,
      startedAt: startedAt ?? null,
    },
    browser: {
      state: browserState,
      pid: browserPid ?? null,
      pageLoaded: Boolean(pageLoaded),
      observerReady: Boolean(observerStatus?.initialized),
      controllerReady: mode === "controller"
        ? Boolean(observerStatus?.initialized && observerStatus?.canSign && observerStatus?.otpReady && !observerStatus?.controlFailed)
        : false,
      otpReady: Boolean(observerStatus?.otpReady),
      controlFailed: Boolean(observerStatus?.controlFailed),
      workers: observerStatus?.workers ?? 0,
      canSign: Boolean(observerStatus?.canSign),
    },
    ...(mode === "controller"
      ? {
        controller: {
          ready: Boolean(observerStatus?.initialized && observerStatus?.canSign && observerStatus?.otpReady && !observerStatus?.controlFailed),
          progressionEnabled: Boolean(observerStatus?.progressionEnabled),
          limits: config?.limits ?? null,
          authorizedSeries: controllerSummary?.authorizedSeries ?? observerStatus?.authorizedSeries ?? [],
          pausedSeries: controllerSummary?.pausedSeries ?? observerStatus?.pausedSeries ?? [],
          occupancy: controllerSummary?.occupancy ?? null,
          pendingLaunches: controllerSummary?.pendingLaunches ?? [],
          recentPublications: controllerSummary?.recentPublications ?? [],
          caveats: BUDGET_CAVEATS,
        },
      }
      : {}),
    connection: {
      state: observerStatus?.connection?.state ?? (browserState === "unavailable" ? "browser_unavailable" : "uninitialized"),
      relayAdmitted: Boolean(observerStatus?.connection?.relayAdmitted),
      connecting: Boolean(observerStatus?.connection?.connecting),
      admissionRejected: Boolean(observerStatus?.connection?.admissionRejected),
      readyPeerCount: observerStatus?.connection?.readyPeerCount ?? 0,
      readyPeers,
      applyingSync: Boolean(observerStatus?.connection?.applyingSync),
      receivedSyncBatches: observerStatus?.connection?.receivedSyncBatches ?? 0,
      lastSyncBatchAt: observerStatus?.connection?.lastSyncBatchAt ?? null,
      engineMismatch: Boolean(observerStatus?.connection?.engineMismatch),
    },
    sync: {
      completedBatches: observerStatus?.connection?.receivedSyncBatches ?? 0,
      lastBatchAt: observerStatus?.connection?.lastSyncBatchAt ?? null,
      applying: Boolean(observerStatus?.connection?.applyingSync),
      schedulerTicks: observerStatus?.schedulerTicks ?? 0,
      lastSchedulerTickAt: observerStatus?.lastSchedulerTickAt ?? null,
      globalCompleteness: "unknown",
    },
    coverage: {
      state: observerStatus?.replica?.state ?? (trackedManifests > 0 ? "cached_offline" : "empty"),
      trackedManifests,
      expectedResultChunks,
      observedResultChunks,
      completedManifests,
      learnedModels: observerStatus?.replica?.learnedModelCount ?? 0,
      localStorageStatus: redactSecret(observerStatus?.replica?.localStorageStatus ?? "", secret),
    },
    error: sanitizedError,
  };
}

export function buildStoppedStatus({ paths, profileDir = null, alreadyStopped = false, now = () => Date.now() }) {
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    observedAt: now(),
    state: "stopped",
    alreadyStopped,
    engineUpdate: { status: "idle", targetVersion: null },
    updatingPeers: {},
    scope: {
      origin: null,
      room: null,
      admin: null,
      engineVersion: null,
      expectedEngineVersion: null,
    },
    daemon: {
      state: "stopped",
      pid: null,
      stateDir: paths.stateDir,
      profileDir: profileDir ?? paths.defaultProfileDir,
      socketPath: paths.socketPath,
      startedAt: null,
    },
    browser: {
      state: "stopped",
      pid: null,
      pageLoaded: false,
      observerReady: false,
      otpReady: false,
      controlFailed: false,
      workers: 0,
      canSign: false,
    },
    connection: {
      state: "closed",
      relayAdmitted: false,
      connecting: false,
      admissionRejected: false,
      readyPeerCount: 0,
      readyPeers: [],
      applyingSync: false,
      receivedSyncBatches: 0,
      lastSyncBatchAt: null,
      engineMismatch: false,
    },
    sync: {
      completedBatches: 0,
      lastBatchAt: null,
      applying: false,
      schedulerTicks: 0,
      lastSchedulerTickAt: null,
      globalCompleteness: "unknown",
    },
    coverage: {
      state: "empty",
      trackedManifests: 0,
      expectedResultChunks: 0,
      observedResultChunks: 0,
      completedManifests: 0,
      learnedModels: 0,
      localStorageStatus: "",
    },
    error: null,
  };
}

export function buildErrorResponse(code, message, extra = {}, details = undefined) {
  return {
    ok: false,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    observedAt: Date.now(),
    error: {
      code,
      message: redactSecret(message),
      ...(details !== undefined ? { details } : {}),
    },
    ...extra,
  };
}

export function buildReportResponse({ statusPayload, report }) {
  return {
    ok: true,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    observedAt: statusPayload.observedAt,
    state: statusPayload.state,
    scope: statusPayload.scope,
    connection: statusPayload.connection,
    sync: statusPayload.sync,
    coverage: statusPayload.coverage,
    ...report,
  };
}

export function buildReportErrorResponse({ statusPayload = null, code, message, details = undefined, lastKnown = null }) {
  const base = {
    ok: false,
    schemaVersion: DAEMON_SCHEMA_VERSION,
    observedAt: statusPayload?.observedAt ?? Date.now(),
    ...(statusPayload ? {
      state: statusPayload.state,
      scope: statusPayload.scope,
      connection: statusPayload.connection,
      sync: statusPayload.sync,
      coverage: statusPayload.coverage,
    } : {}),
    ...(lastKnown ? { lastKnown } : {}),
    error: {
      code,
      message: redactSecret(message),
      ...(details !== undefined ? { details } : {}),
    },
  };
  return base;
}
