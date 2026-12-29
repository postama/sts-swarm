import { randomUUID } from "node:crypto";
import { chmod, mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import { launchObserverChrome } from "./chrome_pipe.mjs";
import {
  DAEMON_SCHEMA_VERSION,
  profileLockPath,
  readInviteFile,
  redactSecret,
  SpireError,
  statePaths,
  validateConfigObject,
} from "./config.mjs";
import {
  DEFAULT_ANALYZE_TIMEOUT_MS,
  DEFAULT_BEHAVIOR_TIMEOUT_MS,
  DEFAULT_REPLAY_TIMEOUT_MS,
} from "../ui/src/operation_rules.js";
import {
  BUDGET_CAVEATS,
  computeConcurrencyOccupancy,
  evaluateExtensionBudget,
  evaluateLaunchBudget,
  hasPendingReissues,
  isManifestCompleteInReplica,
  isSeriesCompleteInReplica,
} from "./controller_budget.mjs";
import {
  computeLaunchRequestHash,
  computeMutationRequestHash,
  ControllerStore,
} from "./controller_store.mjs";
import { createIpcServer, probeDaemonSocket } from "./ipc.mjs";
import { acquireLock } from "./lock.mjs";
import {
  buildDaemonStatus,
  buildReportErrorResponse,
  buildReportResponse,
  buildStoppedStatus,
} from "./status.mjs";
import {
  checkFollowUpLaunchBudget,
  validateFollowUpBudget,
  WatchLedger,
} from "./watch_ledger.mjs";

const PAUSE_REMOTE_WORKER_CAVEAT =
  "Remote compute workers may still be finishing previously leased work or may observe the pause only once connected.";
const MANIFEST_BROWSER_FAULTS = new Set([
  "before_outbox_write",
  "after_outbox_before_apply",
  "after_apply_before_broadcast",
]);
const LIFECYCLE_BROWSER_FAULTS = new Set([
  ...MANIFEST_BROWSER_FAULTS,
  "after_first_lifecycle_manifest",
  "after_first_lifecycle_before_second_sign",
]);
const LAUNCH_PRE_SIGN_ERROR_CODES = new Set([
  "CHECKPOINT_UNAVAILABLE",
  "CHECKPOINT_INVALID",
  "ARCHITECTURE_MISMATCH",
  "CONCRETE_CHECKPOINT_REQUIRED",
  "INVALID_LAUNCH_PROPOSAL",
]);
const EXTEND_PRE_SIGN_ERROR_CODES = new Set([
  "INVALID_EXTENSION",
  "INVALID_SEED_RANGE",
  "CHECKPOINT_UNAVAILABLE",
  "CHECKPOINT_INVALID",
  "SERIES_INCOMPLETE",
  "SERIES_REISSUING",
  "SERIES_CANCELED",
  "SERIES_PAUSED",
  "SERIES_STATE_CHANGED",
  "UNAUTHORIZED_SERIES",
]);

function signedManifestSummary(record, fallback = null) {
  if (!record) return fallback;
  return {
    id: record.id,
    signature: record.signature,
    created_at: record.created_at,
    model_revision: record.model_revision,
  };
}

function isReconciledManifestStatus(status) {
  return status === "applied" || status === "already_applied_exact" || status === "reconciled_from_replica";
}

function isControllerSessionReady(status) {
  return Boolean(
    status?.initialized &&
    status?.canSign &&
    status?.otpReady &&
    !status?.controlFailed &&
    !status?.connection?.admissionRejected,
  );
}

function selectPauseTargets(seriesId, replicaExperiments) {
  const entries = replicaExperiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (entries.length === 0) {
    return { error: { code: "SERIES_NOT_FOUND", message: `Experiment series '${seriesId}' was not found in the observed replica.` } };
  }
  if (entries.every((entry) => entry.lifecycle?.status === "canceled")) {
    return { error: { code: "SERIES_CANCELED", message: `Series '${seriesId}' is already canceled.` } };
  }
  if (isSeriesCompleteInReplica(seriesId, replicaExperiments)) {
    return { error: { code: "SERIES_ALREADY_COMPLETE", message: `Series '${seriesId}' has already completed all planned rounds and evaluations.` } };
  }
  const phaseRounds = new Set(entries.map(({ manifest }) => `${manifest.phase}:${manifest.round}`));
  const targets = [];
  const coveredManifestIds = [];

  for (const entry of entries) {
    if (entry.lifecycle?.status === "canceled") continue;
    const m = entry.manifest;
    let eligible = false;
    if (m.phase === "eval") {
      eligible = !isManifestCompleteInReplica(entry);
    } else if (m.phase === "train") {
      const complete = isManifestCompleteInReplica(entry);
      const needsEval = m.eval_runs > 0 && !phaseRounds.has(`eval:${m.round}`);
      const needsNextRound = m.round < m.rounds && !phaseRounds.has(`train:${m.round + 1}`);
      eligible = !complete || !entry.training || needsEval || needsNextRound;
    }
    if (!eligible) continue;
    coveredManifestIds.push(m.id);
    if (entry.lifecycle?.status !== "paused") {
      const currentRev = entry.lifecycle?.revision ?? 0;
      const reissueChunks = Array.isArray(entry.lifecycle?.reissue_chunks)
        ? [...entry.lifecycle.reissue_chunks].sort((a, b) => a - b)
        : [];
      targets.push({
        manifestId: m.id,
        phase: m.phase,
        round: m.round,
        fromRevision: currentRev,
        revision: currentRev + 1,
        reissueChunks,
      });
    }
  }
  targets.sort((a, b) => a.manifestId.localeCompare(b.manifestId));
  coveredManifestIds.sort();
  return { targets, coveredManifestIds };
}

function selectResumeTargets(seriesId, hold, replicaExperiments) {
  const entries = replicaExperiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (entries.length === 0) {
    return { error: { code: "SERIES_NOT_FOUND", message: `Experiment series '${seriesId}' was not found in the observed replica.` } };
  }
  if (entries.every((entry) => entry.lifecycle?.status === "canceled")) {
    return { error: { code: "SERIES_CANCELED", message: `Series '${seriesId}' is canceled and cannot be resumed.` } };
  }
  const byId = new Map(entries.map((entry) => [entry.manifest.id, entry]));
  const savedReissues = hold.reissueObligations ?? {};
  const targets = [];
  for (const manifestId of hold.manifestIds ?? []) {
    const entry = byId.get(manifestId);
    if (!entry || entry.lifecycle?.status !== "paused") continue;
    const currentRev = entry.lifecycle.revision ?? 0;
    const fromLifecycle = Array.isArray(entry.lifecycle.reissue_chunks) ? entry.lifecycle.reissue_chunks : [];
    const fromHold = Array.isArray(savedReissues[manifestId]) ? savedReissues[manifestId] : [];
    const reissueChunks = [...new Set([...fromLifecycle, ...fromHold])].sort((a, b) => a - b);
    targets.push({
      manifestId,
      phase: entry.manifest.phase,
      round: entry.manifest.round,
      fromRevision: currentRev,
      revision: currentRev + 1,
      reissueChunks,
    });
  }
  targets.sort((a, b) => a.manifestId.localeCompare(b.manifestId));
  return { targets };
}

function inspectExtendEligibility(seriesId, replicaExperiments) {
  const entries = replicaExperiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (entries.length === 0) {
    return { error: { code: "SERIES_NOT_FOUND", message: `Experiment series '${seriesId}' was not found in the observed replica.` } };
  }
  if (entries.some((entry) => entry.lifecycle?.status === "canceled")) {
    return { error: { code: "SERIES_CANCELED", message: `Series '${seriesId}' was canceled and cannot be extended.` } };
  }
  if (entries.some((entry) => entry.lifecycle?.status === "paused")) {
    return { error: { code: "SERIES_PAUSED", message: `Series '${seriesId}' has paused manifests; resume and complete it before extending.` } };
  }
  if (entries.some((entry) => hasPendingReissues(entry))) {
    return { error: { code: "SERIES_REISSUING", message: `Series '${seriesId}' has pending chunk reissues and cannot be extended yet.` } };
  }
  if (!isSeriesCompleteInReplica(seriesId, replicaExperiments)) {
    return { error: { code: "SERIES_INCOMPLETE", message: `Series '${seriesId}' has not finished training and scheduled development evaluation.` } };
  }
  const trainEntries = entries
    .filter((entry) => entry.manifest.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round);
  const last = trainEntries.at(-1);
  if (!last || !last.training) {
    return { error: { code: "SERIES_INCOMPLETE", message: `Series '${seriesId}' is missing its latest training report.` } };
  }
  return { lastManifest: last.manifest, lastTraining: last.training };
}

function generateSeriesId(timestamp = Date.now()) {
  const timeHex = timestamp.toString(16).padStart(12, "0");
  const random = randomUUID();
  return `${timeHex.slice(0, 8)}-${timeHex.slice(8)}-7${random.slice(15)}`;
}

async function consumeTestFault() {
  const faultFile = process.env.SPIRE_TEST_FAULT_FILE;
  if (!faultFile) return null;
  try {
    const raw = await readFile(faultFile, "utf8");
    await unlink(faultFile).catch(() => {});
    const parsed = JSON.parse(raw);
    return typeof parsed?.stage === "string" ? parsed.stage : null;
  } catch {
    return null;
  }
}

function extractTaggedErrorCode(message) {
  const match = /^\[([A-Z0-9_]+)\]\s*(.*)$/.exec(message ?? "");
  if (!match) return { code: null, message };
  return { code: match[1], message: match[2] };
}

async function writeStartupError(path, code, message) {
  try {
    await writeFile(path, JSON.stringify({ code, message: redactSecret(message) }), { mode: 0o600 });
    await chmod(path, 0o600).catch(() => {});
  } catch {
    // Best effort.
  }
}

export async function runDaemon(runtimeConfigPath) {
  const rawText = await readFile(runtimeConfigPath, "utf8");
  await unlink(runtimeConfigPath).catch(() => {});
  const payload = JSON.parse(rawText);
  const paths = statePaths(payload.stateDir);
  const startupErrorFile = payload.startupErrorPath ?? paths.startupErrorPath;
  const config = validateConfigObject(payload.config, {
    baseDir: payload.stateDir,
    stateDir: paths.stateDir,
  });

  await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
  await chmod(paths.runtimeDir, 0o700).catch(() => {});
  await unlink(startupErrorFile).catch(() => {});

  const instanceId = randomUUID();
  const startedAt = Date.now();
  const lockRecord = {
    pid: process.pid,
    instanceId,
    startedAt,
    stateDir: paths.stateDir,
    profileDir: config.profileDir,
    socketPath: paths.socketPath,
  };

  let stateLock;
  let profileLock;
  let ipcServer;
  let chrome = null;
  let activeTab = null;
  let daemonState = "starting";
  let browserState = "starting";
  let pageLoaded = false;
  let lastObserverStatus = null;
  let lastError = null;
  let activeSecret = null;
  let lifecyclePromise = null;
  let shutdownPromise = null;
  const shutdownController = new AbortController();
  const isController = config.mode === "controller";
  const adapterGlobal = isController ? "window.spireController" : "window.spireObserver";
  const scope = {
    origin: config.origin,
    room: config.room,
    admin: config.admin,
    engineVersion: config.engineVersion,
  };
  let controllerStore = null;
  let watchStore = null;
  let watchEventQueue = Promise.resolve();
  const pendingTerminalWatches = new Map();
  const interactiveWaiters = new Map();
  const decisionInFlight = new Map();
  let launchQueue = Promise.resolve();
  const inFlightLaunches = new Map();
  let lastReplicaExperiments = [];
  let lastReplicaFresh = false;

  async function releaseLocksAndSocket() {
    if (ipcServer) {
      const server = ipcServer;
      ipcServer = null;
      await server.close().catch(() => {});
    }
    if (profileLock) {
      const lock = profileLock;
      profileLock = null;
      await lock.release().catch(() => {});
    }
    if (stateLock) {
      const lock = stateLock;
      stateLock = null;
      await lock.release().catch(() => {});
    }
  }

  async function closeActiveTab() {
    const tab = activeTab;
    activeTab = null;
    pageLoaded = false;
    if (!tab || !chrome?.isAlive()) return;
    await chrome.devtools.evaluate(tab.sessionId, `${adapterGlobal}?.close?.()`, { timeoutMs: 3_000 }).catch(() => {});
    await chrome.devtools.closeTarget(tab.targetId).catch(() => {});
  }

  async function ensureChrome() {
    if (chrome?.isAlive()) return chrome;
    browserState = "starting";
    chrome = await launchObserverChrome({
      profileDir: config.profileDir,
      chromePath: config.chrome,
      onExit: () => {
        if (daemonState === "stopping" || daemonState === "stopped") return;
        settleInteractiveWaits("Observer browser process exited unexpectedly.");
        browserState = "unavailable";
        activeTab = null;
        pageLoaded = false;
        lastError = { code: "BROWSER_UNAVAILABLE", message: "Observer browser process exited unexpectedly." };
      },
    });
    chrome.devtools.onEvent(handleWatchBinding);
    if (shutdownController.signal.aborted) {
      await chrome.shutdown();
      chrome = null;
      throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
    }
    browserState = "ready";
    return chrome;
  }

  async function fetchFreshReplicaExperiments() {
    if (!chrome?.isAlive() || !activeTab) {
      lastReplicaFresh = false;
      return { fresh: false, experiments: [] };
    }
    try {
      const rep = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.replica()`, { timeoutMs: 10_000 });
      if (Array.isArray(rep?.experiments)) {
        lastReplicaExperiments = rep.experiments;
        lastReplicaFresh = true;
        return { fresh: true, experiments: rep.experiments };
      }
    } catch {
      // Do not silently substitute stale replica data.
    }
    lastReplicaFresh = false;
    return { fresh: false, experiments: [] };
  }

  async function refreshObserverStatus() {
    if (!chrome?.isAlive() || !activeTab) {
      lastReplicaFresh = false;
      return lastObserverStatus;
    }
    try {
      const snap = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.status()`, { timeoutMs: 5_000 });
      if (snap && typeof snap === "object") {
        lastObserverStatus = snap;
      }
      if (isController && snap?.initialized) {
        await fetchFreshReplicaExperiments();
      }
    } catch (error) {
      lastReplicaFresh = false;
      if (daemonState !== "stopping" && daemonState !== "stopped") {
        lastError = { code: "BROWSER_UNAVAILABLE", message: redactSecret(error.message, activeSecret) };
      }
    }
    return lastObserverStatus;
  }

  async function evaluateController(
    method,
    payload,
    { timeoutMs = 15_000, browser = chrome, tab = activeTab, ignoreErrors = false, updateStatus = true } = {},
  ) {
    const arg = payload === undefined ? "" : JSON.stringify(payload);
    const expr = `window.spireController.${method}(${arg})`;
    const run = browser.devtools.evaluate(tab.sessionId, expr, { timeoutMs });
    const res = ignoreErrors ? await run.catch(() => null) : await run;
    if (updateStatus && res?.status) {
      lastObserverStatus = res.status;
    }
    return res;
  }

  async function syncControllerSeries({
    authorized = false,
    paused = false,
    browser = chrome,
    tab = activeTab,
    ignoreErrors = false,
  } = {}) {
    if (authorized) {
      await evaluateController("setAuthorizedSeries", controllerStore.authorizedSeries, {
        timeoutMs: 10_000,
        browser,
        tab,
        ignoreErrors,
        updateStatus: false,
      });
    }
    if (paused) {
      await evaluateController("setPausedSeries", controllerStore.pausedSeriesIds, {
        timeoutMs: 10_000,
        browser,
        tab,
        ignoreErrors,
        updateStatus: false,
      });
    }
  }

  async function reconcileManifestEntry(
    entry,
    { kind = entry.kind ?? "launch", faultStage = null, browser = chrome, tab = activeTab, updateStatus = true } = {},
  ) {
    const recRes = await evaluateController("reconcileLaunch", {
      manifestId: entry.manifestId,
      seriesId: entry.seriesId,
      ...(faultStage ? { faultHook: faultStage } : {}),
    }, { timeoutMs: 15_000, browser, tab, ignoreErrors: true, updateStatus });
    const rec = recRes?.reconciliation;
    if (!recRes?.ok || !rec) return { outcome: "absent", reconciliation: null };
    if (isReconciledManifestStatus(rec.status)) {
      const updated = await controllerStore.updateRequest(entry.requestId, {
        state: "published",
        durableLocal: true,
        signedManifest: signedManifestSummary(rec.signedRecord, entry.signedManifest),
        remoteReceipt: rec.remoteReceipt ?? entry.remoteReceipt,
        lastError: null,
      });
      return { outcome: "published", entry: updated, reconciliation: rec };
    }
    if (rec.status === "rejected") {
      await controllerStore.updateRequest(entry.requestId, {
        state: "conflict",
        lastError: { code: rec.code ?? "SIGNATURE_CONFLICT", message: rec.message ?? "Reconciliation conflict." },
      }, { releaseAuthorization: kind === "launch" });
      return { outcome: "conflict", reconciliation: rec };
    }
    if (rec.status === "uncertain") {
      return { outcome: "uncertain", reconciliation: rec };
    }
    return { outcome: "absent", reconciliation: rec };
  }

  async function finalizePublishedLifecycle(entry, { kind, signedRevisions, remoteReceipt }) {
    if (kind === "resume") {
      await controllerStore.clearSeriesHold(entry.seriesId);
    }
    return await controllerStore.updateRequest(entry.requestId, {
      state: "published",
      durableLocal: true,
      signedRevisions: signedRevisions ?? entry.signedRevisions ?? [],
      remoteReceipt: remoteReceipt ?? entry.remoteReceipt ?? null,
      lastError: null,
    });
  }

  async function reconcilePendingControllerLaunches(browser, tab) {
    if (!isController || !controllerStore) return;
    await syncControllerSeries({ authorized: true, paused: true, browser, tab });
    const pending = controllerStore.activePendingMutations();
    for (const entry of pending) {
      if (shutdownController.signal.aborted) return;
      const kind = entry.kind ?? "launch";
      if (kind === "launch" || kind === "extend") {
        await reconcileManifestEntry(entry, { kind, browser, tab, updateStatus: false });
      } else if (kind === "pause" || kind === "resume") {
        const res = await evaluateController("reconcileLifecycleRevisions", {
          seriesId: entry.seriesId,
          status: kind === "pause" ? "paused" : "active",
          targets: entry.target?.targets ?? [],
          holdAfter: kind === "pause",
        }, { timeoutMs: 15_000, browser, tab, ignoreErrors: true, updateStatus: false });
        if (!res?.ok || !res.reconciliation) continue;
        const rec = res.reconciliation;
        if (rec.allApplied) {
          await finalizePublishedLifecycle(entry, {
            kind,
            signedRevisions: rec.results,
            remoteReceipt: rec.remoteReceipt,
          });
        } else if (rec.results?.some((r) => r.durableLocal)) {
          await controllerStore.updateRequest(entry.requestId, {
            state: "partial",
            durableLocal: true,
            signedRevisions: rec.results,
            remoteReceipt: rec.remoteReceipt ?? entry.remoteReceipt,
          });
        }
      }
    }

    // Sync durable authorizedSeries and pausedSeries to browser, recover applicable authorized outbox entries,
    // and only then enable automatic progression.
    await syncControllerSeries({ authorized: true, paused: true, browser, tab });
    await evaluateController("recoverOutbox", undefined, {
      timeoutMs: 15_000,
      browser,
      tab,
      ignoreErrors: true,
      updateStatus: false,
    });
    await evaluateController("enableProgression", true, {
      timeoutMs: 10_000,
      browser,
      tab,
      updateStatus: true,
    });
  }

  async function connectObserverSession({ isStartup = false } = {}) {
    if (shutdownController.signal.aborted) {
      throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
    }
    lastError = null;
    activeSecret = null;

    let invite;
    if (!isController && config.inviteFile) {
      invite = await readInviteFile(config.inviteFile);
      activeSecret = invite;
    }

    try {
      await closeActiveTab();
      const browser = await ensureChrome();
      if (shutdownController.signal.aborted) {
        throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
      }

      const tab = isController
        ? await browser.openControllerPage(config.origin, { timeoutMs: 20_000, signal: shutdownController.signal })
        : await browser.openObserverPage(config.origin, { timeoutMs: 20_000, signal: shutdownController.signal });
      activeTab = tab;
      pageLoaded = true;

      const initPayload = isController
        ? {
          room: config.room,
          admin: config.admin,
          engineVersion: config.engineVersion,
          ...(config.signaling ? { signaling: config.signaling } : {}),
          ...(config.ice ? { ice: config.ice } : {}),
          authorizedSeries: controllerStore?.authorizedSeries ?? [],
          pausedSeries: controllerStore?.pausedSeriesIds ?? [],
        }
        : {
          room: config.room,
          admin: config.admin,
          engineVersion: config.engineVersion,
          ...(config.signaling ? { signaling: config.signaling } : {}),
          ...(config.ice ? { ice: config.ice } : {}),
          ...(invite ? { invite } : {}),
        };

      const initStatus = await browser.devtools.evaluate(
        tab.sessionId,
        `${adapterGlobal}.init(${JSON.stringify(initPayload)})`,
        { timeoutMs: 45_000 },
      );
      if (shutdownController.signal.aborted) {
        await closeActiveTab();
        throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
      }
      lastObserverStatus = initStatus;
      if (isController) {
        await reconcilePendingControllerLaunches(browser, tab);
      }
      lastError = null;
      browserState = "ready";
      return lastObserverStatus;
    } catch (error) {
      const rawMessage = redactSecret(error?.message ?? `${isController ? "Controller" : "Observer"} initialization failed.`, activeSecret);
      const tagged = extractTaggedErrorCode(rawMessage);
      const message = tagged.message;
      const isEngineMismatch = /Engine version mismatch/i.test(message);
      const code = tagged.code
        ?? (isEngineMismatch
          ? "ENGINE_MISMATCH"
          : (error instanceof SpireError ? error.code : (isController ? "CONTROLLER_INIT_FAILED" : "OBSERVER_INIT_FAILED")));
      lastError = { code, message };
      await refreshObserverStatus();
      if (isEngineMismatch || code === "KEY_MISSING" || code === "KEY_MISMATCH" || (isStartup && code === "BROWSER_UNAVAILABLE")) {
        throw new SpireError(code, message);
      }
      if (code === "SHUTDOWN_IN_PROGRESS") {
        throw new SpireError(code, message);
      }
      return lastObserverStatus;
    } finally {
      activeSecret = null;
    }
  }

  function buildControllerSummary() {
    if (!isController || !controllerStore) return null;
    const allRequests = controllerStore.listRequests();
    const pendingReservations = controllerStore.activePendingReservations();
    const occupancy = computeConcurrencyOccupancy({
      authorizedSeries: controllerStore.authorizedSeries,
      replicaExperiments: lastReplicaExperiments,
      pendingReservations,
      replicaFresh: lastReplicaFresh,
    });
    const recentPublications = allRequests
      .filter((r) => r.state === "published")
      .sort((a, b) => b.updatedAt - a.updatedAt)
      .slice(0, 20)
      .map((r) => ({
        requestId: r.requestId,
        seriesId: r.seriesId,
        manifestId: r.manifestId,
        durableLocal: Boolean(r.durableLocal),
        remoteReceipt: r.remoteReceipt ?? null,
        updatedAt: r.updatedAt,
      }));
    const pendingLaunches = pendingReservations.map((r) => ({
      requestId: r.requestId,
      seriesId: r.seriesId,
      manifestId: r.manifestId,
      state: r.state,
      durableLocal: Boolean(r.durableLocal),
      reservation: r.reservation,
      updatedAt: r.updatedAt,
    }));
    return {
      authorizedSeries: controllerStore.authorizedSeries,
      pausedSeries: controllerStore.pausedSeriesIds,
      occupancy,
      pendingLaunches,
      recentPublications,
    };
  }

  function currentStatusPayload(observerStatus = lastObserverStatus, { observedAt = undefined } = {}) {
    return buildDaemonStatus({
      now: observedAt != null ? () => observedAt : () => Date.now(),
      config,
      paths,
      daemonState,
      daemonPid: process.pid,
      startedAt,
      browserState: chrome?.isAlive() ? browserState : (daemonState === "starting" ? "starting" : "unavailable"),
      browserPid: chrome?.isAlive() ? chrome.pid : null,
      pageLoaded,
      observerStatus,
      controllerSummary: buildControllerSummary(),
      error: lastError,
      secret: activeSecret,
    });
  }

  function lastKnownContext() {
    if (!lastObserverStatus) return null;
    const prevStatus = currentStatusPayload(lastObserverStatus, {
      observedAt: lastObserverStatus.observedAt,
    });
    return {
      observedAt: lastObserverStatus.observedAt ?? null,
      state: prevStatus.state,
      scope: prevStatus.scope,
      connection: prevStatus.connection,
      sync: prevStatus.sync,
      coverage: prevStatus.coverage,
    };
  }

  async function runObserverQuery(methodName, params, { timeoutMs = 15_000 } = {}) {
    if (daemonState === "stopping" || daemonState === "stopped") {
      return buildReportErrorResponse({
        code: "SHUTDOWN_IN_PROGRESS",
        message: "Observer daemon is stopping.",
        lastKnown: lastKnownContext(),
      });
    }
    if (!chrome?.isAlive() || !activeTab) {
      return buildReportErrorResponse({
        code: "BROWSER_UNAVAILABLE",
        message: "Observer browser is unavailable; run `spire swarm reconnect` or restart the daemon.",
        lastKnown: lastKnownContext(),
      });
    }
    let queryResult;
    try {
      queryResult = await chrome.devtools.evaluate(
        activeTab.sessionId,
        `${adapterGlobal}.${methodName}(${JSON.stringify(params ?? {})})`,
        { timeoutMs },
      );
    } catch (error) {
      const message = redactSecret(error?.message ?? "Observer query failed.", activeSecret);
      const code = (error instanceof SpireError && error.code === "BROWSER_TIMEOUT")
        ? "BROWSER_TIMEOUT"
        : (/not initialized|closed/i.test(message) ? "OBSERVER_NOT_READY" : "BROWSER_UNAVAILABLE");
      return buildReportErrorResponse({
        code,
        message,
        lastKnown: lastKnownContext(),
      });
    }
    if (!queryResult || typeof queryResult !== "object" || !queryResult.status) {
      return buildReportErrorResponse({
        code: "BROWSER_UNAVAILABLE",
        message: "Observer adapter returned an invalid response.",
        lastKnown: lastKnownContext(),
      });
    }
    lastObserverStatus = queryResult.status;
    const statusPayload = currentStatusPayload(queryResult.status, {
      observedAt: queryResult.status.observedAt,
    });
    if (!queryResult.ok) {
      return buildReportErrorResponse({
        statusPayload,
        code: queryResult.error?.code ?? "QUERY_FAILED",
        message: queryResult.error?.message ?? "Report query failed.",
        details: queryResult.error?.details,
      });
    }
    return buildReportResponse({
      statusPayload,
      report: queryResult.report,
    });
  }

  function formatLaunchReceipt(statusPayload, entry, { idempotentReplay = false, seedCoverage = null, warnings = [] } = {}) {
    return buildReportResponse({
      statusPayload,
      report: {
        launch: {
          requestId: entry.requestId,
          seriesId: entry.seriesId,
          manifestId: entry.manifestId,
          modelRevision: entry.signedManifest?.model_revision ?? null,
          signedAt: entry.signedManifest?.created_at ?? null,
          signature: entry.signedManifest?.signature ?? null,
          state: entry.state,
          idempotentReplay,
          durableLocal: Boolean(entry.durableLocal),
          remoteReceipt: entry.remoteReceipt ?? {
            broadcastAttempted: false,
            readyPeerCount: 0,
            confirmedByPeer: false,
          },
          reservation: entry.reservation,
          ...(seedCoverage ? { seedCoverage } : {}),
          warnings,
          caveats: BUDGET_CAVEATS,
        },
      },
    });
  }

  function checkControllerMutationPrereqs(actionLabel) {
    if (!isController || !controllerStore) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "OBSERVER_MODE",
        message: `Observer mode is read-only and cannot ${actionLabel}. Start a controller daemon with mode: 'controller'.`,
      });
    }
    if (daemonState === "stopping" || daemonState === "stopped") {
      return buildReportErrorResponse({
        code: "SHUTDOWN_IN_PROGRESS",
        message: "Controller daemon is stopping.",
        lastKnown: lastKnownContext(),
      });
    }
    if (!chrome?.isAlive() || !activeTab) {
      return buildReportErrorResponse({
        code: "BROWSER_UNAVAILABLE",
        message: "Controller browser is unavailable; run `spire swarm reconnect` or restart the daemon.",
        lastKnown: lastKnownContext(),
      });
    }
    return null;
  }

  function checkExistingMutationConflictOrSettled({
    existing,
    kind,
    requestId,
    requestHash,
    conflictMessage,
    settledConflictMessage,
    settledConflictDetails,
  }) {
    if (!existing) return null;
    const existingKind = existing.kind ?? "launch";
    if (existingKind !== kind || existing.requestHash !== requestHash) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "REQUEST_CONFLICT",
        message: conflictMessage,
        details: {
          requestId,
          existingKind,
          existingSeriesId: existing.seriesId,
          existingState: existing.state,
        },
      });
    }
    if (existing.state === "conflict") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: existing.lastError?.code ?? "SIGNATURE_CONFLICT",
        message: existing.lastError?.message ?? settledConflictMessage,
        details: settledConflictDetails(existing),
      });
    }
    return null;
  }

  async function replayPublishedMutation(existing, { method, payload, formatReceipt }) {
    // Re-verify / re-broadcast exact signed record(s) if needed without re-signing.
    const recRes = await evaluateController(method, payload, { ignoreErrors: true });
    const entry = recRes?.ok && recRes.reconciliation?.remoteReceipt
      ? await controllerStore.updateRequest(existing.requestId, {
        remoteReceipt: recRes.reconciliation.remoteReceipt,
      }).catch(() => existing)
      : existing;
    return formatReceipt(currentStatusPayload(), entry, { idempotentReplay: true });
  }

  async function resolveExistingManifestMutation({
    existing,
    kind,
    requestId,
    requestHash,
    faultStage,
    pendingCode,
    conflictMessage,
    settledConflictMessage,
    reconcileConflictMessage,
    pendingMessage,
    syncAuthorized = false,
    throwOnAfterBroadcast = false,
    formatReceipt,
  }) {
    const conflictOrSettled = checkExistingMutationConflictOrSettled({
      existing,
      kind,
      requestId,
      requestHash,
      conflictMessage,
      settledConflictMessage,
      settledConflictDetails: (entry) => ({
        requestId,
        seriesId: entry.seriesId,
        manifestId: entry.manifestId,
      }),
    });
    if (conflictOrSettled) return conflictOrSettled;
    if (!existing) return null;

    if (existing.state === "published") {
      return await replayPublishedMutation(existing, {
        method: "reconcileLaunch",
        payload: { manifestId: existing.manifestId, seriesId: existing.seriesId },
        formatReceipt,
      });
    }

    if (existing.state === "pending_intent" || existing.state === "signed_local") {
      const { outcome, entry: updated, reconciliation: rec } = await reconcileManifestEntry(existing, {
        kind,
        faultStage,
      });
      if (outcome === "published") {
        if (syncAuthorized) {
          await syncControllerSeries({ authorized: true, ignoreErrors: true });
        } else {
          await refreshObserverStatus();
        }
        if (throwOnAfterBroadcast && faultStage === "after_broadcast_before_response") {
          throw new SpireError("INTERRUPTED_RESPONSE", "Injected interruption after broadcast before CLI response.");
        }
        return formatReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
      }
      if (outcome === "conflict") {
        if (syncAuthorized) {
          await syncControllerSeries({ authorized: true, ignoreErrors: true });
        }
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: rec?.code ?? "SIGNATURE_CONFLICT",
          message: rec?.message ?? reconcileConflictMessage,
          details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
        });
      }
      // If uncertain or absent from a partial replica after signed_local, never re-sign.
      if (outcome === "uncertain" || existing.state === "signed_local") {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: rec?.code ?? pendingCode,
          message: rec?.message ?? pendingMessage,
          details: {
            requestId,
            seriesId: existing.seriesId,
            manifestId: existing.manifestId,
            durableLocal: Boolean(rec?.durableLocal ?? existing.durableLocal),
          },
        });
      }
    }
    return null;
  }

  async function requireReadyController(actionLabel, { seriesId = null } = {}) {
    const liveStatus = await refreshObserverStatus();
    if (!isControllerSessionReady(liveStatus)) {
      return {
        error: buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: "CONTROLLER_NOT_READY",
          message: `Controller session is not ready to ${actionLabel}.`,
        }),
      };
    }
    if (seriesId !== null && !controllerStore.authorizedSeries.includes(seriesId)) {
      return {
        error: buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: "UNAUTHORIZED_SERIES",
          message: `Series '${seriesId}' is not authorized for this controller.`,
          details: { seriesId },
        }),
      };
    }
    return { liveStatus };
  }

  async function requireFreshReplica(liveStatus, message) {
    const freshReplica = await fetchFreshReplicaExperiments();
    if (!freshReplica.fresh) {
      return {
        error: buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: "REPLICA_UNAVAILABLE",
          message,
        }),
      };
    }
    return { experiments: freshReplica.experiments };
  }

  async function recordBudgetExceeded({ requestId, operation, seriesId, budget, liveStatus, extraDetails = {} }) {
    if (watchStore) {
      await watchStore.recordBudgetRejection({
        requestId,
        operation,
        seriesId,
        violation: budget.violation,
        caveats: budget.caveats,
      }).catch(() => {});
    }
    return buildReportErrorResponse({
      statusPayload: currentStatusPayload(liveStatus),
      code: "BUDGET_EXCEEDED",
      message: budget.violation.message,
      details: {
        ...budget.violation,
        ...extraDetails,
        caveats: budget.caveats,
      },
    });
  }

  async function persistControllerIntent(writeFn, fallbackMessage) {
    try {
      const rec = await writeFn();
      return { entry: rec.entry };
    } catch (error) {
      return {
        error: buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: error instanceof SpireError ? error.code : "JOURNAL_FAILURE",
          message: error?.message ?? fallbackMessage,
        }),
      };
    }
  }

  async function settleManifestPublication({
    requestId,
    intentEntry,
    res,
    faultStage,
    releaseAuthorization = false,
    definitePreSignCodes,
    preSignDetails,
    failedCode,
    failedMessage,
    pendingCode,
    throwOnAfterBroadcast = false,
    formatReceipt,
  }) {
    const pub = res?.publication;
    if (!res?.ok) {
      const errCode = res?.error?.code ?? pub?.code ?? failedCode;
      const errMsg = res?.error?.message ?? pub?.message ?? failedMessage;
      // Definite pre-sign failure: release reservation (and launch authorization) cleanly.
      if (!pub && definitePreSignCodes.has(errCode)) {
        await controllerStore.updateRequest(requestId, {
          state: "failed",
          lastError: { code: errCode, message: errMsg },
        }, { releaseAuthorization });
        if (releaseAuthorization) {
          await syncControllerSeries({ authorized: true, ignoreErrors: true });
        }
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: preSignDetails(res, intentEntry),
        });
      }
      if (pub?.status === "rejected") {
        await controllerStore.updateRequest(requestId, {
          state: "conflict",
          lastError: { code: errCode, message: errMsg },
        }, { releaseAuthorization });
        if (releaseAuthorization) {
          await syncControllerSeries({ authorized: true, ignoreErrors: true });
        }
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: { requestId, seriesId: intentEntry.seriesId, manifestId: intentEntry.manifestId },
        });
      }
      // Uncertain outcome: keep reservation intact until reconciled.
      await controllerStore.updateRequest(requestId, {
        state: pub?.durableLocal ? "signed_local" : "pending_intent",
        durableLocal: Boolean(pub?.durableLocal),
        signedManifest: signedManifestSummary(pub?.signedRecord, intentEntry.signedManifest),
        remoteReceipt: pub?.remoteReceipt ?? null,
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: errCode === "INJECTED_INTERRUPTION" ? pendingCode : errCode,
        message: errMsg,
        details: {
          requestId,
          seriesId: intentEntry.seriesId,
          manifestId: intentEntry.manifestId,
          durableLocal: Boolean(pub?.durableLocal),
        },
      });
    }

    const publishedEntry = await controllerStore.updateRequest(requestId, {
      state: "published",
      durableLocal: true,
      signedManifest: signedManifestSummary(pub.signedRecord),
      remoteReceipt: pub.remoteReceipt ?? null,
      lastError: null,
    });
    await refreshObserverStatus();

    if (throwOnAfterBroadcast && faultStage === "after_broadcast_before_response") {
      throw new SpireError("INTERRUPTED_RESPONSE", "Injected interruption after broadcast before CLI response.");
    }

    return formatReceipt(currentStatusPayload(), publishedEntry);
  }

  async function executeAndSettleLifecycleRevisions({
    kind,
    seriesId,
    requestId,
    entry,
    targets,
    faultStage,
    idempotentReplay,
  }) {
    const targetStatus = kind === "pause" ? "paused" : "active";
    const holdAfter = kind === "pause";
    const browserFault = LIFECYCLE_BROWSER_FAULTS.has(faultStage) ? faultStage : undefined;
    const applyRes = await evaluateController("applyLifecycleRevisions", {
      seriesId,
      status: targetStatus,
      targets,
      holdAfter,
      ...(browserFault ? { faultHook: browserFault } : {}),
    }, { timeoutMs: 30_000 });

    const pub = applyRes?.publication;
    if (!applyRes?.ok) {
      const errCode = applyRes?.error?.code ?? pub?.code ?? "LIFECYCLE_PENDING";
      const errMsg = applyRes?.error?.message ?? pub?.message ?? `Lifecycle ${kind} did not complete for all targets.`;
      await controllerStore.updateRequest(requestId, {
        state: pub?.anyDurableLocal ? "partial" : entry.state,
        durableLocal: Boolean(pub?.anyDurableLocal || entry.durableLocal),
        signedRevisions: pub?.results ?? entry.signedRevisions ?? [],
        remoteReceipt: pub?.remoteReceipt ?? entry.remoteReceipt ?? null,
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: errCode === "INJECTED_INTERRUPTION" ? "LIFECYCLE_PENDING" : errCode,
        message: errMsg,
        details: {
          requestId,
          seriesId,
          targets: pub?.results ?? targets,
          durableLocal: Boolean(pub?.anyDurableLocal),
        },
      });
    }

    const publishedEntry = await finalizePublishedLifecycle(entry, {
      kind,
      signedRevisions: pub?.results,
      remoteReceipt: pub?.remoteReceipt,
    });
    await refreshObserverStatus();

    return formatLifecycleReceipt(currentStatusPayload(), publishedEntry, { idempotentReplay });
  }

  function launchConfigError(validation) {
    return buildReportErrorResponse({
      statusPayload: currentStatusPayload(),
      code: validation?.error?.code ?? "INVALID_LAUNCH_CONFIG",
      message: validation?.error?.message ?? "Launch config is invalid.",
      details: validation?.error?.details,
    });
  }

  async function executeSerializedLaunch({ config: launchConfig, requestId }, validated) {
    const prereqError = checkControllerMutationPrereqs("launch experiments");
    if (prereqError) return prereqError;

    const validation = validated ?? await evaluateController("validateLaunchConfig", { config: launchConfig });
    if (!validation?.ok) return launchConfigError(validation);
    launchConfig = validation.normalizedConfig;
    const manifestLaunchConfig = validation.manifestConfig;
    const requestHash = computeLaunchRequestHash(scope, launchConfig);
    const faultStage = await consumeTestFault();
    const existing = controllerStore.getRequest(requestId);
    const existingResponse = await resolveExistingManifestMutation({
      existing,
      kind: "launch",
      requestId,
      requestHash,
      faultStage,
      pendingCode: "LAUNCH_PENDING",
      conflictMessage: `Request ID '${requestId}' was already used with a different launch configuration or scope.`,
      settledConflictMessage: "Launch request settled in a signature conflict.",
      reconcileConflictMessage: "Launch reconciliation detected a conflict.",
      pendingMessage: "Previously signed launch record is not yet visible in the current replica; retry once synced.",
      syncAuthorized: true,
      throwOnAfterBroadcast: true,
      formatReceipt: formatLaunchReceipt,
    });
    if (existingResponse) return existingResponse;

    // Fresh admission or continuing a pending_intent that never reached signing:
    const ready = await requireReadyController("sign and publish experiments");
    if (ready.error) return ready.error;
    const { liveStatus } = ready;

    if (launchConfig.launchMode === "resume" && launchConfig.starting === "latest") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "CONCRETE_CHECKPOINT_REQUIRED",
        message: "Resumed launch requires a concrete 64-hex checkpoint revision; run 'experiments preview' first to resolve 'latest'.",
        details: { field: "starting" },
      });
    }

    // Revalidate proposal (seeds, overlaps, architecture, checkpoint presence) against live replica.
    const previewRes = await evaluateController("queryExperimentPreview", {
      config: manifestLaunchConfig,
    });
    if (!previewRes?.ok) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: previewRes?.error?.code ?? "INVALID_LAUNCH_PROPOSAL",
        message: previewRes?.error?.message ?? "Launch proposal failed revalidation.",
        details: previewRes?.error?.details,
      });
    }

    // Require a fresh scoped replica read before hard admission decisions.
    const replica = await requireFreshReplica(
      liveStatus,
      "Cannot evaluate launch admission without a fresh scoped replica observation.",
    );
    if (replica.error) return replica.error;

    // Enforce workload & concurrency budgets (excluding this request's own pending reservation if retrying).
    const otherPending = controllerStore.activePendingReservations().filter((r) => r.requestId !== requestId);
    const otherAuthorized = existing
      ? controllerStore.authorizedSeries.filter((id) => id !== existing.seriesId)
      : controllerStore.authorizedSeries;
    const budget = evaluateLaunchBudget({
      config: launchConfig,
      limits: config.limits,
      authorizedSeries: otherAuthorized,
      replicaExperiments: replica.experiments,
      pendingReservations: otherPending,
      replicaFresh: true,
    });
    if (!budget.allowed) {
      return await recordBudgetExceeded({
        requestId,
        operation: "launch",
        seriesId: existing?.seriesId ?? null,
        budget,
      });
    }

    // Persist durable intent & reservation BEFORE calling browser signing.
    const seriesId = existing?.seriesId ?? generateSeriesId(Date.now());
    const manifestId = await evaluateController("formatManifestId", { seriesId, round: 1 });
    const intent = await persistControllerIntent(
      () => controllerStore.recordIntent({
        requestId,
        seriesId,
        manifestId,
        normalizedRequest: launchConfig,
        requestHash,
        reservation: budget.reservation,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      }),
      "Failed to persist controller launch intent.",
    );
    if (intent.error) return intent.error;
    const intentEntry = intent.entry;

    // Update browser authorizedSeries so the newly minted series is authorized upon landing.
    await syncControllerSeries({ authorized: true });

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "LAUNCH_PENDING",
        message: "Injected interruption after durable intent persistence and before signing.",
        details: { requestId, seriesId: intentEntry.seriesId, manifestId: intentEntry.manifestId },
      });
    }

    // Materialize fresh weights or verify resume checkpoint bytes & publish durably in browser.
    const browserFault = MANIFEST_BROWSER_FAULTS.has(faultStage) ? faultStage : undefined;
    const launchRes = await evaluateController("launchExperiment", {
      seriesId: intentEntry.seriesId,
      config: manifestLaunchConfig,
      ...(browserFault ? { faultHook: browserFault } : {}),
    }, { timeoutMs: 45_000 });

    return await settleManifestPublication({
      requestId,
      intentEntry,
      res: launchRes,
      faultStage,
      releaseAuthorization: true,
      definitePreSignCodes: LAUNCH_PRE_SIGN_ERROR_CODES,
      preSignDetails: (res) => res?.error?.details,
      failedCode: "LAUNCH_FAILED",
      failedMessage: "Launch failed.",
      pendingCode: "LAUNCH_PENDING",
      throwOnAfterBroadcast: true,
      formatReceipt: (statusPayload, entry) => formatLaunchReceipt(statusPayload, entry, {
        idempotentReplay: Boolean(existing),
        seedCoverage: previewRes.report?.preview?.seedCoverage ?? null,
        warnings: previewRes.report?.preview?.warnings ?? [],
      }),
    });
  }

  function formatExtendReceipt(statusPayload, entry, { idempotentReplay = false } = {}) {
    return buildReportResponse({
      statusPayload,
      report: {
        extension: {
          requestId: entry.requestId,
          seriesId: entry.seriesId,
          manifestId: entry.manifestId,
          parentRound: entry.target?.baseRound ?? null,
          nextRound: entry.target?.nextRound ?? null,
          parentModelRevision: entry.target?.baseModelRevision ?? entry.signedManifest?.model_revision ?? null,
          modelRevision: entry.signedManifest?.model_revision ?? entry.target?.baseModelRevision ?? null,
          signedAt: entry.signedManifest?.created_at ?? null,
          signature: entry.signedManifest?.signature ?? null,
          state: entry.state,
          idempotentReplay,
          durableLocal: Boolean(entry.durableLocal),
          remoteReceipt: entry.remoteReceipt ?? {
            broadcastAttempted: false,
            readyPeerCount: 0,
            confirmedByPeer: false,
          },
          addedWorkload: entry.target?.addedWorkload ?? null,
          totalWorkload: entry.target?.totalWorkload ?? null,
          reservation: entry.reservation,
          caveats: BUDGET_CAVEATS,
        },
      },
    });
  }

  function formatLifecycleReceipt(statusPayload, entry, { idempotentReplay = false } = {}) {
    return buildReportResponse({
      statusPayload,
      report: {
        lifecycle: {
          requestId: entry.requestId,
          action: entry.kind,
          seriesId: entry.seriesId,
          status: entry.kind === "pause" ? "paused" : "active",
          state: entry.state,
          idempotentReplay,
          durableLocal: Boolean(entry.durableLocal),
          seriesHoldActive: Boolean(controllerStore?.getSeriesHold(entry.seriesId)),
          coveredManifestIds: entry.target?.coveredManifestIds ?? [],
          targets: entry.signedRevisions?.length
            ? entry.signedRevisions
            : (entry.target?.targets ?? []).map((t) => ({
              manifestId: t.manifestId,
              revision: t.revision,
              reissueChunks: t.reissueChunks ?? [],
              status: entry.state,
            })),
          remoteReceipt: entry.remoteReceipt ?? {
            broadcastAttempted: false,
            readyPeerCount: 0,
            confirmedByPeer: false,
          },
          ...(entry.kind === "pause"
            ? { caveats: { remoteWorkers: PAUSE_REMOTE_WORKER_CAVEAT } }
            : {}),
        },
      },
    });
  }

  async function executeSerializedExtend({ seriesId, rounds: extraRounds, requestId }) {
    const prereqError = checkControllerMutationPrereqs("extend experiments");
    if (prereqError) return prereqError;

    const normalizedArgs = { seriesId, rounds: extraRounds };
    const requestHash = computeMutationRequestHash(scope, "extend", normalizedArgs);
    const faultStage = await consumeTestFault();
    const existing = controllerStore.getRequest(requestId);
    const existingResponse = await resolveExistingManifestMutation({
      existing,
      kind: "extend",
      requestId,
      requestHash,
      faultStage,
      pendingCode: "EXTENSION_PENDING",
      conflictMessage: `Request ID '${requestId}' was already used with a different operation, arguments, or scope.`,
      settledConflictMessage: "Extension request settled in a conflict.",
      reconcileConflictMessage: "Extension reconciliation detected a conflict.",
      pendingMessage: "Previously signed extension record is not yet visible in the current replica; retry once synced.",
      formatReceipt: formatExtendReceipt,
    });
    if (existingResponse) return existingResponse;

    const ready = await requireReadyController("extend experiments", { seriesId });
    if (ready.error) return ready.error;
    const { liveStatus } = ready;

    if (controllerStore.getSeriesHold(seriesId)) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "SERIES_PAUSED",
        message: `Series '${seriesId}' is paused; resume and complete it before extending.`,
        details: { seriesId },
      });
    }

    const replica = await requireFreshReplica(
      liveStatus,
      "Cannot evaluate extension admission without a fresh scoped replica observation.",
    );
    if (replica.error) return replica.error;

    const eligibility = inspectExtendEligibility(seriesId, replica.experiments);
    if (eligibility.error) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: eligibility.error.code,
        message: eligibility.error.message,
        details: { seriesId },
      });
    }

    const { lastManifest, lastTraining } = eligibility;
    const otherPending = controllerStore.activePendingReservations().filter((r) => r.requestId !== requestId);
    const budget = evaluateExtensionBudget({
      seriesId,
      currentRounds: lastManifest.rounds,
      extraRounds,
      runsPerRound: lastManifest.chunk_count,
      evalRuns: lastManifest.eval_runs ?? 0,
      simulations: lastManifest.simulations,
      limits: config.limits,
      authorizedSeries: controllerStore.authorizedSeries,
      replicaExperiments: replica.experiments,
      pendingReservations: otherPending,
      replicaFresh: true,
    });
    if (!budget.allowed) {
      return await recordBudgetExceeded({
        requestId,
        operation: "extend",
        seriesId,
        budget,
        liveStatus,
        extraDetails: {
          addedWorkload: budget.addedWorkload,
          totalWorkload: budget.totalWorkload,
        },
      });
    }

    const nextRound = lastManifest.round + 1;
    const nextManifestId = await evaluateController("formatManifestId", { seriesId, round: nextRound });
    const target = {
      manifestId: nextManifestId,
      baseRound: lastManifest.round,
      nextRound,
      extraRounds,
      newTotalRounds: lastManifest.round + extraRounds,
      baseModelRevision: lastTraining.model_revision,
      addedWorkload: budget.addedWorkload,
      totalWorkload: budget.totalWorkload,
    };

    const intent = await persistControllerIntent(
      () => controllerStore.recordMutationIntent({
        requestId,
        kind: "extend",
        seriesId,
        target,
        normalizedRequest: normalizedArgs,
        requestHash,
        reservation: budget.reservation,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      }),
      "Failed to persist controller extension intent.",
    );
    if (intent.error) return intent.error;
    const intentEntry = intent.entry;

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "EXTENSION_PENDING",
        message: "Injected interruption after durable extension intent and before signing.",
        details: { requestId, seriesId, manifestId: intentEntry.manifestId },
      });
    }

    const browserFault = MANIFEST_BROWSER_FAULTS.has(faultStage) ? faultStage : undefined;
    const extRes = await evaluateController("extendExperiment", {
      seriesId,
      extraRounds,
      expectedNextManifestId: intentEntry.manifestId,
      expectedBaseRound: intentEntry.target.baseRound,
      expectedModelRevision: intentEntry.target.baseModelRevision,
      ...(browserFault ? { faultHook: browserFault } : {}),
    }, { timeoutMs: 45_000 });

    return await settleManifestPublication({
      requestId,
      intentEntry,
      res: extRes,
      faultStage,
      definitePreSignCodes: EXTEND_PRE_SIGN_ERROR_CODES,
      preSignDetails: (_res, entry) => ({ requestId, seriesId, manifestId: entry.manifestId }),
      failedCode: "EXTENSION_FAILED",
      failedMessage: "Series extension failed.",
      pendingCode: "EXTENSION_PENDING",
      formatReceipt: (statusPayload, entry) => formatExtendReceipt(statusPayload, entry, {
        idempotentReplay: Boolean(existing),
      }),
    });
  }

  async function executeSerializedPauseOrResume(kind, { seriesId, requestId }) {
    const prereqError = checkControllerMutationPrereqs(`${kind} experiments`);
    if (prereqError) return prereqError;

    const targetStatus = kind === "pause" ? "paused" : "active";
    const holdAfter = kind === "pause";
    const normalizedArgs = { seriesId };
    const requestHash = computeMutationRequestHash(scope, kind, normalizedArgs);
    const faultStage = await consumeTestFault();

    const existing = controllerStore.getRequest(requestId);
    const conflictOrSettled = checkExistingMutationConflictOrSettled({
      existing,
      kind,
      requestId,
      requestHash,
      conflictMessage: `Request ID '${requestId}' was already used with a different operation, arguments, or scope.`,
      settledConflictMessage: `Lifecycle ${kind} request settled in a conflict.`,
      settledConflictDetails: (entry) => ({
        requestId,
        seriesId,
        targets: entry.target?.targets ?? [],
      }),
    });
    if (conflictOrSettled) return conflictOrSettled;

    if (existing?.state === "published") {
      return await replayPublishedMutation(existing, {
        method: "reconcileLifecycleRevisions",
        payload: {
          seriesId,
          status: targetStatus,
          targets: existing.target?.targets ?? [],
          holdAfter,
        },
        formatReceipt: formatLifecycleReceipt,
      });
    }
    if (existing && (existing.state === "pending_intent" || existing.state === "signed_local" || existing.state === "partial")) {
      return await executeAndSettleLifecycleRevisions({
        kind,
        seriesId,
        requestId,
        entry: existing,
        targets: existing.target?.targets ?? [],
        faultStage,
        idempotentReplay: true,
      });
    }

    const ready = await requireReadyController(`${kind} experiments`, { seriesId });
    if (ready.error) return ready.error;
    const { liveStatus } = ready;

    const replica = await requireFreshReplica(
      liveStatus,
      `Cannot evaluate ${kind} targets without a fresh scoped replica observation.`,
    );
    if (replica.error) return replica.error;

    let targets;
    let coveredManifestIds = [];
    let seriesHold = null;
    if (kind === "pause") {
      const selection = selectPauseTargets(seriesId, replica.experiments);
      if (selection.error) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: selection.error.code,
          message: selection.error.message,
          details: { seriesId },
        });
      }
      targets = selection.targets;
      coveredManifestIds = selection.coveredManifestIds;
      const existingHold = controllerStore.getSeriesHold(seriesId);
      const mergedManifestIds = [...new Set([...(existingHold?.manifestIds ?? []), ...coveredManifestIds])].sort();
      const reissueObligations = { ...(existingHold?.reissueObligations ?? {}) };
      for (const t of targets) {
        if (Array.isArray(t.reissueChunks) && t.reissueChunks.length > 0) {
          reissueObligations[t.manifestId] = [...new Set([...(reissueObligations[t.manifestId] ?? []), ...t.reissueChunks])].sort((a, b) => a - b);
        }
      }
      seriesHold = {
        requestId,
        pausedAt: Date.now(),
        manifestIds: mergedManifestIds,
        reissueObligations,
        targets,
      };
    } else {
      const hold = controllerStore.getSeriesHold(seriesId);
      if (!hold) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: "SERIES_NOT_PAUSED",
          message: `Series '${seriesId}' does not have an active controller pause hold to resume.`,
          details: { seriesId },
        });
      }
      const selection = selectResumeTargets(seriesId, hold, replica.experiments);
      if (selection.error) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(liveStatus),
          code: selection.error.code,
          message: selection.error.message,
          details: { seriesId },
        });
      }
      targets = selection.targets;
      coveredManifestIds = hold.manifestIds ?? [];
    }

    const intent = await persistControllerIntent(
      () => controllerStore.recordMutationIntent({
        requestId,
        kind,
        seriesId,
        target: { status: targetStatus, targets, coveredManifestIds },
        normalizedRequest: normalizedArgs,
        requestHash,
        seriesHold,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      }),
      `Failed to persist controller ${kind} intent.`,
    );
    if (intent.error) return intent.error;
    const intentEntry = intent.entry;

    if (kind === "pause") {
      await syncControllerSeries({ paused: true });
    }

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "LIFECYCLE_PENDING",
        message: `Injected interruption after durable ${kind} intent and before signing.`,
        details: { requestId, seriesId, targets },
      });
    }

    return await executeAndSettleLifecycleRevisions({
      kind,
      seriesId,
      requestId,
      entry: intentEntry,
      targets,
      faultStage,
      idempotentReplay: Boolean(existing),
    });
  }

  function enqueueMutation(requestId, requestHash, fn) {
    const inFlight = inFlightLaunches.get(requestId);
    if (inFlight) {
      if (inFlight.requestHash !== requestHash) {
        return Promise.resolve(buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "REQUEST_CONFLICT",
          message: `Request ID '${requestId}' is already in flight with a different operation or configuration.`,
          details: { requestId },
        }));
      }
      return inFlight.promise;
    }

    const op = launchQueue.then(() => fn());
    launchQueue = op.catch(() => {});
    inFlightLaunches.set(requestId, { requestHash, promise: op });
    op.finally(() => {
      if (inFlightLaunches.get(requestId)?.promise === op) {
        inFlightLaunches.delete(requestId);
      }
    }).catch(() => {});
    return op;
  }

  function handleLaunch(params, validated) {
    return enqueueMutation(
      params.requestId,
      computeLaunchRequestHash(scope, params.config),
      () => executeSerializedLaunch(params, validated),
    );
  }

  function handleExtend(params) {
    return enqueueMutation(
      params.requestId,
      computeMutationRequestHash(scope, "extend", { seriesId: params.seriesId, rounds: params.rounds }),
      () => executeSerializedExtend(params),
    );
  }

  function handlePause(params) {
    return enqueueMutation(
      params.requestId,
      computeMutationRequestHash(scope, "pause", { seriesId: params.seriesId }),
      () => executeSerializedPauseOrResume("pause", params),
    );
  }

  function handleResume(params) {
    return enqueueMutation(
      params.requestId,
      computeMutationRequestHash(scope, "resume", { seriesId: params.seriesId }),
      () => executeSerializedPauseOrResume("resume", params),
    );
  }

  async function hydrateDurableWatches() {
    if (!watchStore || !activeTab) return;
    await flushWatchWrites();
    for (const watch of watchStore.listActiveWatches()) {
      const result = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.startRoundWatch(${JSON.stringify({
        id: watch.watchId, kind: "durable", seriesId: watch.seriesId, round: watch.round,
        timeoutMs: watch.timeoutMs, stallMs: watch.stallMs ?? 30_000, deadlineAt: watch.deadlineAt,
        lastObservation: watch.lastObservation?.progress ?? null,
        lastObservationAt: watch.lastObservation?.observedAt ?? null,
        lastObservationConnectivity: watch.lastObservation?.connectionState ?? null, lastProgressKey: watch.lastProgressKey,
        interveningDisconnect: watch.interveningDisconnect,
      })})`, { timeoutMs: 10_000 });
      if (result?.watch) enqueueWatchSnapshot(result);
    }
    await flushWatchWrites();
  }

  function enqueueWatchSnapshot(payload) {
    if (payload.status) lastObserverStatus = payload.status;
    const statusPayload = currentStatusPayload(lastObserverStatus, { observedAt: payload.status?.observedAt });
    watchEventQueue = watchEventQueue.catch(() => {}).then(async () => {
      try {
        await watchStore?.applyAuthoritativeWatch(payload.watch, { settled: Boolean(payload.settled), statusPayload });
        if (payload.settled) pendingTerminalWatches.delete(payload.watch?.id);
      } catch (error) {
        if (payload.settled && payload.watch?.id) pendingTerminalWatches.set(payload.watch.id, { payload, statusPayload });
        throw error;
      }
    }).catch(() => {});
    return watchEventQueue;
  }

  async function flushWatchWrites() {
    await watchEventQueue;
    await watchStore?.flush();
    for (const [id, pending] of pendingTerminalWatches) {
      await watchStore.applyAuthoritativeWatch(pending.payload.watch, {
        settled: true, statusPayload: pending.statusPayload,
      });
      pendingTerminalWatches.delete(id);
    }
    await watchStore?.flush();
  }

  function settleInteractiveWaits(reason) {
    for (const waiter of interactiveWaiters.values()) {
      if (waiter.settled) continue;
      void chrome?.devtools.evaluate(activeTab?.sessionId, `${adapterGlobal}.cancelRoundWatch(${JSON.stringify({ id: waiter.id, reason })})`, { timeoutMs: 2_000 }).catch(() => {});
      waiter.complete(waiter.disconnected(reason));
    }
    interactiveWaiters.clear();
    if (watchStore) watchEventQueue = watchEventQueue.then(() => watchStore.markDisconnected(reason)).catch(() => {});
    return watchEventQueue;
  }

  function handleWatchBinding(event) {
    if ((event.method === "Target.detachedFromTarget" || event.method === "Inspector.targetCrashed") && (event.sessionId === activeTab?.sessionId || event.params?.sessionId === activeTab?.sessionId || event.params?.targetId === activeTab?.targetId)) {
      void settleInteractiveWaits("Browser control target detached.");
      return;
    }
    if (event.method !== "Runtime.bindingCalled" || event.params?.name !== "__spireWatchEvent" || event.sessionId !== activeTab?.sessionId) return;
    let payload;
    try { payload = JSON.parse(event.params.payload); } catch { return; }
    const watch = payload?.watch;
    if (payload?.event === "round_watch_unavailable") { void settleInteractiveWaits(payload.reason ?? "Round watch service became unavailable."); return; }
    if (!watch?.id) return;
    if (watch.kind === "interactive") {
      const waiter = interactiveWaiters.get(watch.id);
      if (waiter && payload.settled) waiter.complete(waiter.response(payload));
    } else if (watch.kind === "durable") {
      enqueueWatchSnapshot(payload);
    }
  }

  function waitDisconnected(reason, params, startedAt) {
    const observedAt = Date.now();
    const message = reason || "Browser disconnected while waiting for round.";
    return { ok: false, schemaVersion: DAEMON_SCHEMA_VERSION, observedAt, state: "browser_unavailable", scope, connection: { state: "disconnected" }, sync: null, coverage: null, wait: { seriesId: params.seriesId, round: params.round, status: "disconnected", cachedOffline: false, offlineLabel: null, interveningDisconnect: true, startedAt, observedAt, elapsedMs: observedAt - startedAt, timeoutMs: params.timeoutMs, remainingTimeoutMs: Math.max(0, params.timeoutMs - (observedAt - startedAt)), stallCriterion: { windowMs: params.stallMs ?? 30_000, measuredFrom: "last_observed_progress_change", connectedOnly: true, noProgressMs: 0, lastProgressAt: null }, reason: message, progress: null }, error: { code: "DISCONNECTED", message } };
  }

  async function handleRoundWait(params, signal) {
    const id = `interactive-${randomUUID()}`;
    const startedAt = Date.now();
    return await new Promise(async (resolve) => {
      let onAbort;
      const waiter = { id, settled: false, disconnected: (message) => waitDisconnected(message, params, startedAt), complete: (result) => {
        if (waiter.settled) return;
        waiter.settled = true;
        signal?.removeEventListener("abort", onAbort);
        interactiveWaiters.delete(id);
        resolve(result);
      }, response: (payload) => {
        if (payload.status) lastObserverStatus = payload.status;
        const statusPayload = currentStatusPayload(lastObserverStatus, { observedAt: payload.status?.observedAt });
        const w = payload.watch; const observedAt = Date.now(); const status = w.status;
        const ok = status === "completed"; const errorCode = w.errorCode ?? (status === "paused" ? "ROUND_PAUSED" : status === "canceled" ? "ROUND_CANCELED" : status === "stalled" ? "ROUND_STALLED" : status === "disconnected" ? "DISCONNECTED" : "WAIT_TIMEOUT");
        const reason = w.reason ?? w.lastObservation?.progress?.reason ?? status;
        return { ok, schemaVersion: DAEMON_SCHEMA_VERSION, observedAt, state: statusPayload.state, scope: statusPayload.scope, connection: statusPayload.connection, sync: statusPayload.sync, coverage: statusPayload.coverage, wait: { seriesId: params.seriesId, round: params.round, status, cachedOffline: Boolean(w.cachedOffline) || statusPayload.state === "cached_offline", offlineLabel: w.offlineLabel ?? (statusPayload.state === "cached_offline" ? "cached_offline" : null), interveningDisconnect: Boolean(w.interveningDisconnect), startedAt, observedAt, elapsedMs: observedAt - startedAt, timeoutMs: params.timeoutMs, remainingTimeoutMs: w.remainingTimeoutMs ?? Math.max(0, params.timeoutMs - (observedAt - startedAt)), stallCriterion: { windowMs: params.stallMs ?? 30_000, measuredFrom: "last_observed_progress_change", connectedOnly: true, noProgressMs: w.noProgressMs ?? 0, lastProgressAt: w.lastProgressAt ?? null }, reason, progress: w.lastObservation ?? w.progress ?? null }, ...(!ok ? { error: { code: errorCode, message: reason } } : {}) };
      } };
      interactiveWaiters.set(id, waiter);
      onAbort = () => {
        waiter.complete(waiter.disconnected("IPC client disconnected"));
        void chrome?.devtools.evaluate(activeTab?.sessionId, `${adapterGlobal}.cancelRoundWatch(${JSON.stringify({ id, reason: "IPC client disconnected" })})`, { timeoutMs: 2_000 }).catch(() => {});
      };
      signal?.addEventListener("abort", onAbort, { once: true });
      try {
        if (!chrome?.isAlive() || !activeTab) throw new SpireError("BROWSER_UNAVAILABLE", "Browser is unavailable.");
        const result = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.startRoundWatch(${JSON.stringify({ id, kind: "interactive", seriesId: params.seriesId, round: params.round, timeoutMs: params.timeoutMs, stallMs: params.stallMs })})`, { timeoutMs: 10_000 });
        if (result?.settled && result.watch) waiter.complete(waiter.response({ ...result, status: result.status }));
      } catch (error) { waiter.complete(waiter.disconnected(error.message)); }
    });
  }

  async function handleWatchesCreate(params) {
    await flushWatchWrites();
    if (!watchStore) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "WATCH_STORE_UNAVAILABLE",
        message: "Watch store is not initialized.",
      });
    }
    if (!chrome?.isAlive() || !activeTab) throw new SpireError("BROWSER_UNAVAILABLE", "Browser is unavailable.");
    let normalizedBudget = null;
    if (params.mode === "unattended") {
      if (!isController || !controllerStore) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "OBSERVER_MODE",
          message: "Unattended watches require a controller daemon with mode: 'controller'.",
        });
      }
      normalizedBudget = validateFollowUpBudget(params.followUpBudget, config.limits);
    }
    const watch = await watchStore.createWatch({
      ...params,
      ...(normalizedBudget ? { followUpBudget: normalizedBudget } : {}),
    });
    try {
      const started = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.startRoundWatch(${JSON.stringify({ id: watch.watchId, kind: "durable", seriesId: watch.seriesId, round: watch.round, timeoutMs: watch.timeoutMs, stallMs: watch.stallMs, deadlineAt: watch.deadlineAt })})`, { timeoutMs: 10_000 });
      if (!started?.watch) throw new SpireError("WATCH_START_FAILED", "OTP did not register the durable watch.");
      if (started?.watch) await enqueueWatchSnapshot(started);
    } catch (error) {
      await watchStore.removeWatch(watch.watchId);
      throw error;
    }
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      report: { watch: watchStore.getWatch(watch.watchId) },
    });
  }

  async function handleWatchesList(params) {
    await flushWatchWrites();
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      report: watchStore.listWatches(params ?? {}),
    });
  }

  async function handleWatchesShow(params) {
    await flushWatchWrites();
    const watch = watchStore.getWatch(params.watchId);
    if (!watch) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "WATCH_NOT_FOUND",
        message: `Watch '${params.watchId}' was not found.`,
        details: { watchId: params.watchId },
      });
    }
    const { events } = watchStore.listEvents({ watchId: watch.watchId, limit: 100 });
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      report: { watch, events },
    });
  }

  async function handleWatchesCancel(params) {
    await flushWatchWrites();
    const prior = watchStore.getWatch(params.watchId);
    if (!prior) await watchStore.cancelWatch(params.watchId);
    if (prior && prior.status !== "active") {
      return buildReportResponse({ statusPayload: currentStatusPayload(), report: { canceled: false, watch: prior } });
    }
    if (activeTab && chrome?.isAlive()) {
      const otp = await chrome.devtools.evaluate(activeTab.sessionId, `${adapterGlobal}.cancelRoundWatch(${JSON.stringify({ id: params.watchId, reason: params.reason ?? "Canceled by operator." })})`, { timeoutMs: 5_000 });
      if (otp?.watch && otp.watch.status !== "watch_canceled" && otp.watch.status !== "active") {
        await enqueueWatchSnapshot({ watch: otp.watch, settled: true, status: otp.status });
        await flushWatchWrites();
        return buildReportResponse({ statusPayload: currentStatusPayload(), report: { canceled: false, watch: watchStore.getWatch(params.watchId) } });
      }
    }
    const result = await watchStore.cancelWatch(params.watchId, {
      ...(params.reason ? { reason: params.reason } : {}),
    });
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      report: result,
    });
  }

  async function handleEventsList(params) {
    await flushWatchWrites();
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      report: watchStore.listEvents(params ?? {}),
    });
  }

  function handleEventsDecide(params) {
    const prev = decisionInFlight.get(params.eventId) ?? Promise.resolve();
    const run = prev.catch(() => {}).then(() => executeSerializedEventDecision(params));
    decisionInFlight.set(params.eventId, run);
    run.finally(() => {
      if (decisionInFlight.get(params.eventId) === run) {
        decisionInFlight.delete(params.eventId);
      }
    });
    return run;
  }

  async function executeSerializedEventDecision(params) {
    await flushWatchWrites();
    const event = watchStore.getEvent(params.eventId);
    if (!event) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "EVENT_NOT_FOUND",
        message: `Event '${params.eventId}' was not found.`,
        details: { eventId: params.eventId },
      });
    }

    let validation;
    if (params.action === "launch") {
      if (!isController || !controllerStore) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "OBSERVER_MODE",
          message: "Observer mode is read-only and cannot execute follow-up launches.",
          details: { eventId: params.eventId },
        });
      }
      if (event.kind !== "round_completed" || !event.watchId) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "UNATTENDED_NOT_ALLOWED",
          message: `Event '${params.eventId}' (kind '${event.kind}') cannot trigger an unattended follow-up launch.`,
          details: { eventId: params.eventId, kind: event.kind },
        });
      }
      const watch = watchStore.getWatch(event.watchId);
      if (!watch || watch.mode !== "unattended" || watch.unattendedOptIn !== true) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "UNATTENDED_OPT_IN_REQUIRED",
          message: `Watch '${event.watchId}' is not opted in for unattended follow-up launches.`,
          details: { eventId: params.eventId, watchId: event.watchId, mode: watch?.mode ?? null },
        });
      }
      const prereqError = checkControllerMutationPrereqs("launch experiments");
      if (prereqError) return prereqError;
      validation = await evaluateController("validateLaunchConfig", { config: params.launchConfig });
      if (!validation?.ok) return launchConfigError(validation);
      params = { ...params, launchConfig: validation.normalizedConfig };
      const budgetCheck = checkFollowUpLaunchBudget(params.launchConfig, watch.followUpBudget);
      if (!budgetCheck.allowed) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: budgetCheck.code,
          message: budgetCheck.message,
          details: { eventId: params.eventId, watchId: event.watchId, ...(budgetCheck.details ?? {}) },
        });
      }
    }

    const rec = await watchStore.recordDecision(params);
    if (params.action !== "launch") {
      return buildReportResponse({
        statusPayload: currentStatusPayload(),
        report: {
          event: rec.event,
          decision: rec.decision,
          idempotentReplay: rec.idempotentReplay,
        },
      });
    }

    if (rec.decision.executionState === "executed") {
      return buildReportResponse({
        statusPayload: currentStatusPayload(),
        report: {
          event: rec.event,
          decision: rec.decision,
          launch: rec.decision.launchResult,
          idempotentReplay: true,
        },
      });
    }

    if (rec.decision.executionState === "rejected") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: rec.decision.lastError?.code ?? "LAUNCH_REJECTED",
        message: rec.decision.lastError?.message ?? "Follow-up launch decision was previously rejected.",
        details: {
          event: rec.event,
          decision: rec.decision,
          idempotentReplay: true,
        },
      });
    }

    const launchRequestId = rec.decision.launchRequestId;
    const uncertainCodes = new Set([
      "LAUNCH_PENDING",
      "BROWSER_UNAVAILABLE",
      "SHUTDOWN_IN_PROGRESS",
      "CONTROLLER_NOT_READY",
      "REPLICA_UNAVAILABLE",
      "INTERRUPTED_RESPONSE",
    ]);

    let launchRes;
    try {
      launchRes = await handleLaunch({
        config: rec.decision.launchConfig,
        requestId: launchRequestId,
      }, validation);
    } catch (error) {
      const errCode = error instanceof SpireError ? error.code : "UNCERTAIN_EXECUTION";
      const errMsg = error?.message ?? "Follow-up launch execution ended in an uncertain state.";
      const updated = await watchStore.updateDecisionExecution(params.eventId, {
        executionState: "uncertain",
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "DECISION_EXECUTION_UNCERTAIN",
        message: `Follow-up launch for event '${params.eventId}' ended in an uncertain state (${errCode}). Review and retry with the same decision/event rather than issuing a new launch.`,
        details: {
          event: updated.event,
          decision: updated.decision,
          launchRequestId,
          cause: { code: errCode, message: errMsg },
        },
      });
    }

    if (launchRes?.ok) {
      const updated = await watchStore.updateDecisionExecution(params.eventId, {
        executionState: "executed",
        launchResult: launchRes.launch ?? null,
        lastError: null,
      });
      return buildReportResponse({
        statusPayload: currentStatusPayload(),
        report: {
          event: updated.event,
          decision: updated.decision,
          launch: launchRes.launch,
          idempotentReplay: Boolean(rec.idempotentReplay || launchRes.launch?.idempotentReplay),
        },
      });
    }

    const errCode = launchRes?.error?.code ?? "LAUNCH_FAILED";
    const errMsg = launchRes?.error?.message ?? "Follow-up launch failed.";
    if (uncertainCodes.has(errCode)) {
      const updated = await watchStore.updateDecisionExecution(params.eventId, {
        executionState: "uncertain",
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "DECISION_EXECUTION_UNCERTAIN",
        message: `Follow-up launch for event '${params.eventId}' is uncertain (${errCode}). Review and retry with the same decision/event rather than issuing a new launch.`,
        details: {
          event: updated.event,
          decision: updated.decision,
          launchRequestId,
          cause: launchRes?.error ?? { code: errCode, message: errMsg },
        },
      });
    }

    const updated = await watchStore.updateDecisionExecution(params.eventId, {
      executionState: "rejected",
      lastError: { code: errCode, message: errMsg },
    });
    return buildReportErrorResponse({
      statusPayload: currentStatusPayload(),
      code: errCode,
      message: errMsg,
      details: {
        event: updated.event,
        decision: updated.decision,
        launchRequestId,
        cause: launchRes?.error ?? null,
      },
    });
  }

  async function shutdown({ exitCode = 0, skipExit = false } = {}) {
    if (shutdownPromise) return shutdownPromise;
    shutdownPromise = (async () => {
      daemonState = "stopping";
      await settleInteractiveWaits("Daemon is stopping.");
      shutdownController.abort();
      await closeActiveTab().catch(() => {});
      if (chrome) {
        const closingChrome = chrome;
        chrome = null;
        await closingChrome.shutdown().catch(() => {});
      }
      browserState = "stopped";
      daemonState = "stopped";
      const stoppedPayload = buildStoppedStatus({
        paths,
        profileDir: config.profileDir,
        alreadyStopped: false,
      });
      await releaseLocksAndSocket();
      if (!skipExit) {
        setImmediate(() => process.exit(exitCode));
      }
      return stoppedPayload;
    })();
    return shutdownPromise;
  }

  process.on("SIGTERM", () => { void shutdown({ exitCode: 0 }); });
  process.on("SIGINT", () => { void shutdown({ exitCode: 0 }); });

  try {
    stateLock = await acquireLock(paths.stateLockPath, lockRecord, {
      probeSocket: probeDaemonSocket,
      codeOnConflict: "ALREADY_RUNNING",
      cleanupSocketPath: paths.socketPath,
    });
    const profLock = profileLockPath(config.profileDir);
    if (profLock !== paths.stateLockPath) {
      profileLock = await acquireLock(profLock, lockRecord, {
        probeSocket: probeDaemonSocket,
        codeOnConflict: "PROFILE_LOCKED",
      });
    }

    if (isController) {
      controllerStore = await ControllerStore.open(paths.controllerStatePath, scope);
    }
    watchStore = await WatchLedger.open(paths.watchStatePath, scope);
    await watchStore.markDisconnected("Daemon restarted.");

    ipcServer = await createIpcServer(paths.socketPath, async ({ action, params, signal }) => {
      if (action === "ping") {
        return {
          ok: true,
          schemaVersion: DAEMON_SCHEMA_VERSION,
          pid: process.pid,
          instanceId,
          state: daemonState,
        };
      }
      if (action === "status") {
        if (daemonState === "running") {
          await refreshObserverStatus();
        }
        return currentStatusPayload();
      }
      if (action === "experiments.list") {
        return await runObserverQuery("queryExperimentsList", params);
      }
      if (action === "experiments.show") {
        return await runObserverQuery("queryExperimentShow", params);
      }
      if (action === "experiments.behavior") {
        const evalTimeout = (params?.timeoutMs ?? DEFAULT_BEHAVIOR_TIMEOUT_MS) + 10_000;
        return await runObserverQuery("queryExperimentBehavior", params, { timeoutMs: evalTimeout });
      }
      if (action === "experiments.preview") {
        return await runObserverQuery("queryExperimentPreview", {
          config: params.config,
          ...(params.scheduleLimit !== undefined ? { scheduleLimit: params.scheduleLimit } : {}),
          configFormat: "cli",
        });
      }
      if (action === "experiments.launch") {
        return await handleLaunch(params);
      }
      if (action === "experiments.extend") {
        return await handleExtend(params);
      }
      if (action === "experiments.pause") {
        return await handlePause(params);
      }
      if (action === "experiments.resume") {
        return await handleResume(params);
      }
      if (action === "rounds.compare") {
        return await runObserverQuery("queryRoundsCompare", params);
      }
      if (action === "rounds.compare_inputs") {
        return await runObserverQuery("queryRoundsCompareInputs", params);
      }
      if (action === "rounds.wait") {
        await flushWatchWrites();
        return await handleRoundWait(params, signal);
      }
      if (action === "rounds.progress") {
        return await runObserverQuery("queryRoundProgress", params);
      }
      if (action === "rounds.replay") {
        const evalTimeout = (params?.timeoutMs ?? DEFAULT_REPLAY_TIMEOUT_MS) + 10_000;
        return await runObserverQuery("queryRoundReplay", params, { timeoutMs: evalTimeout });
      }
      if (action === "rounds.analyze") {
        const evalTimeout = (params?.timeoutMs ?? DEFAULT_ANALYZE_TIMEOUT_MS) + 15_000;
        return await runObserverQuery("queryRoundsAnalyze", params, { timeoutMs: evalTimeout });
      }
      if (action === "watches.create") {
        return await handleWatchesCreate(params);
      }
      if (action === "watches.list") {
        return handleWatchesList(params);
      }
      if (action === "watches.show") {
        return handleWatchesShow(params);
      }
      if (action === "watches.cancel") {
        return await handleWatchesCancel(params);
      }
      if (action === "events.list") {
        return handleEventsList(params);
      }
      if (action === "events.decide") {
        return await handleEventsDecide(params);
      }
      if (action === "reconnect") {
        if (daemonState === "stopping" || daemonState === "stopped") {
          throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is stopping.");
        }
        if (lifecyclePromise) {
          await lifecyclePromise.catch(() => {});
        }
        if (shutdownController.signal.aborted) {
          throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is stopping.");
        }
        await settleInteractiveWaits("Observer daemon is reconnecting.");
        daemonState = "reconnecting";
        lifecyclePromise = connectObserverSession({ isStartup: false }).finally(() => {
          lifecyclePromise = null;
          if (!shutdownController.signal.aborted && daemonState === "reconnecting") {
            daemonState = "running";
          }
        });
        await lifecyclePromise;
        await refreshObserverStatus();
        await hydrateDurableWatches();
        return currentStatusPayload();
      }
      if (action === "stop") {
        const stoppedPayload = buildStoppedStatus({
          paths,
          profileDir: config.profileDir,
          alreadyStopped: false,
        });
        // Close browser & release profile BEFORE returning response, then close socket & exit.
        daemonState = "stopping";
        await settleInteractiveWaits("Daemon is stopping.");
        shutdownController.abort();
        await closeActiveTab().catch(() => {});
        if (chrome) {
          const closingChrome = chrome;
          chrome = null;
          await closingChrome.shutdown().catch(() => {});
        }
        if (lifecyclePromise) {
          await Promise.race([lifecyclePromise.catch(() => {}), new Promise((r) => setTimeout(r, 5_000))]);
        }
        if (chrome) {
          const closingChrome = chrome;
          chrome = null;
          await closingChrome.shutdown().catch(() => {});
        }
        browserState = "stopped";
        daemonState = "stopped";
        setTimeout(() => {
          void releaseLocksAndSocket().finally(() => process.exit(0));
        }, 25);
        return stoppedPayload;
      }
      throw new SpireError("BAD_REQUEST", `Unsupported action: ${action}.`);
    });

    lifecyclePromise = connectObserverSession({ isStartup: true });
    await lifecyclePromise;
    lifecyclePromise = null;
    if (!shutdownController.signal.aborted) {
      daemonState = "running";
      await hydrateDurableWatches();
    }
  } catch (error) {
    lifecyclePromise = null;
    if (shutdownController.signal.aborted) {
      return;
    }
    const code = error instanceof SpireError ? error.code : "STARTUP_FAILED";
    const message = redactSecret(error?.message ?? "Observer daemon failed to start.", activeSecret);
    await writeStartupError(startupErrorFile, code, message);
    await shutdown({ exitCode: 1, skipExit: true });
    process.exit(1);
  }
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const configPath = process.env.SPIRE_DAEMON_CONFIG_PATH;
  if (!configPath) {
    process.exit(2);
  }
  void runDaemon(configPath);
}
