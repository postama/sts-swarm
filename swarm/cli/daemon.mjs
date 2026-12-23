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
import { evalId, roundId } from "../web/protocol.mjs";
import { DEFAULT_BEHAVIOR_TIMEOUT_MS } from "../ui/src/behavior_report.js";
import {
  DEFAULT_ANALYZE_TIMEOUT_MS,
  DEFAULT_REPLAY_TIMEOUT_MS,
} from "../ui/src/replay_report.js";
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
import { toManifestLaunchConfig } from "./launch_config.mjs";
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
  WatchStore,
} from "./watch_store.mjs";

const PAUSE_REMOTE_WORKER_CAVEAT =
  "Remote compute workers may still be finishing previously leased work or may observe the pause only once connected.";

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
  const byId = new Map(entries.map((entry) => [entry.manifest.id, entry]));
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
      const needsEval = m.eval_runs > 0 && !byId.has(evalId(seriesId, m.round));
      const needsNextRound = m.round < m.rounds && !byId.has(roundId(seriesId, m.round + 1));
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
  let watchTimer = null;
  let watchPollInFlight = false;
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
        browserState = "unavailable";
        activeTab = null;
        pageLoaded = false;
        lastError = { code: "BROWSER_UNAVAILABLE", message: "Observer browser process exited unexpectedly." };
      },
    });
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

  async function reconcilePendingControllerLaunches(browser, tab) {
    if (!isController || !controllerStore) return;
    await browser.devtools.evaluate(
      tab.sessionId,
      `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
      { timeoutMs: 10_000 },
    );
    await browser.devtools.evaluate(
      tab.sessionId,
      `window.spireController.setPausedSeries(${JSON.stringify(controllerStore.pausedSeriesIds)})`,
      { timeoutMs: 10_000 },
    );
    const pending = controllerStore.activePendingMutations();
    for (const entry of pending) {
      if (shutdownController.signal.aborted) return;
      const kind = entry.kind ?? "launch";
      if (kind === "launch" || kind === "extend") {
        const res = await browser.devtools.evaluate(
          tab.sessionId,
          `window.spireController.reconcileLaunch(${JSON.stringify({ manifestId: entry.manifestId, seriesId: entry.seriesId })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (!res?.ok || !res.reconciliation) continue;
        const rec = res.reconciliation;
        if (rec.status === "applied" || rec.status === "already_applied_exact" || rec.status === "reconciled_from_replica") {
          const m = rec.signedRecord;
          await controllerStore.updateRequest(entry.requestId, {
            state: "published",
            durableLocal: true,
            signedManifest: m ? {
              id: m.id,
              signature: m.signature,
              created_at: m.created_at,
              model_revision: m.model_revision,
            } : entry.signedManifest,
            remoteReceipt: rec.remoteReceipt ?? entry.remoteReceipt,
            lastError: null,
          });
        } else if (rec.status === "rejected") {
          await controllerStore.updateRequest(entry.requestId, {
            state: "conflict",
            lastError: { code: rec.code ?? "SIGNATURE_CONFLICT", message: rec.message ?? "Reconciliation conflict." },
          }, { releaseAuthorization: kind === "launch" });
        }
      } else if (kind === "pause" || kind === "resume") {
        const targets = entry.target?.targets ?? [];
        const status = kind === "pause" ? "paused" : "active";
        const holdAfter = kind === "pause";
        const res = await browser.devtools.evaluate(
          tab.sessionId,
          `window.spireController.reconcileLifecycleRevisions(${JSON.stringify({
            seriesId: entry.seriesId,
            status,
            targets,
            holdAfter,
          })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (!res?.ok || !res.reconciliation) continue;
        const rec = res.reconciliation;
        if (rec.allApplied) {
          if (kind === "resume") {
            await controllerStore.clearSeriesHold(entry.seriesId);
          }
          await controllerStore.updateRequest(entry.requestId, {
            state: "published",
            durableLocal: true,
            signedRevisions: rec.results ?? entry.signedRevisions,
            remoteReceipt: rec.remoteReceipt ?? entry.remoteReceipt,
            lastError: null,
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
    await browser.devtools.evaluate(
      tab.sessionId,
      `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
      { timeoutMs: 10_000 },
    );
    await browser.devtools.evaluate(
      tab.sessionId,
      `window.spireController.setPausedSeries(${JSON.stringify(controllerStore.pausedSeriesIds)})`,
      { timeoutMs: 10_000 },
    );
    await browser.devtools.evaluate(
      tab.sessionId,
      "window.spireController.recoverOutbox()",
      { timeoutMs: 15_000 },
    ).catch(() => null);
    const enabled = await browser.devtools.evaluate(
      tab.sessionId,
      "window.spireController.enableProgression(true)",
      { timeoutMs: 10_000 },
    );
    if (enabled?.status) lastObserverStatus = enabled.status;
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
      const code = /not initialized|closed/i.test(message) ? "OBSERVER_NOT_READY" : "BROWSER_UNAVAILABLE";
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

  async function executeSerializedLaunch({ config: launchConfig, requestId }) {
    if (!isController || !controllerStore) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "OBSERVER_MODE",
        message: "Observer mode is read-only and cannot launch experiments. Start a controller daemon with mode: 'controller'.",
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

    const requestHash = computeLaunchRequestHash(scope, launchConfig);
    const faultStage = await consumeTestFault();

    const existing = controllerStore.getRequest(requestId);
    if (existing) {
      if (existing.requestHash !== requestHash) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "REQUEST_CONFLICT",
          message: `Request ID '${requestId}' was already used with a different launch configuration or scope.`,
          details: { requestId, existingSeriesId: existing.seriesId, existingState: existing.state },
        });
      }
      if (existing.state === "conflict") {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: existing.lastError?.code ?? "SIGNATURE_CONFLICT",
          message: existing.lastError?.message ?? "Launch request settled in a signature conflict.",
          details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
        });
      }
      if (existing.state === "published") {
        // Re-verify / re-broadcast exact signed record if needed without re-signing.
        const recRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.reconcileLaunch(${JSON.stringify({ manifestId: existing.manifestId, seriesId: existing.seriesId })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (recRes?.status) lastObserverStatus = recRes.status;
        if (recRes?.ok && recRes.reconciliation?.remoteReceipt) {
          const updated = await controllerStore.updateRequest(requestId, {
            remoteReceipt: recRes.reconciliation.remoteReceipt,
          }).catch(() => existing);
          return formatLaunchReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
        }
        return formatLaunchReceipt(currentStatusPayload(), existing, { idempotentReplay: true });
      }
      if (existing.state === "pending_intent" || existing.state === "signed_local") {
        const recRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.reconcileLaunch(${JSON.stringify({
            manifestId: existing.manifestId,
            seriesId: existing.seriesId,
            ...(faultStage ? { faultHook: faultStage } : {}),
          })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (recRes?.status) lastObserverStatus = recRes.status;
        const rec = recRes?.reconciliation;
        if (rec && (rec.status === "applied" || rec.status === "already_applied_exact" || rec.status === "reconciled_from_replica")) {
          const m = rec.signedRecord;
          const updated = await controllerStore.updateRequest(requestId, {
            state: "published",
            durableLocal: true,
            signedManifest: m ? {
              id: m.id,
              signature: m.signature,
              created_at: m.created_at,
              model_revision: m.model_revision,
            } : existing.signedManifest,
            remoteReceipt: rec.remoteReceipt ?? existing.remoteReceipt,
            lastError: null,
          });
          await chrome.devtools.evaluate(
            activeTab.sessionId,
            `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
            { timeoutMs: 10_000 },
          ).catch(() => {});
          if (faultStage === "after_broadcast_before_response") {
            throw new SpireError("INTERRUPTED_RESPONSE", "Injected interruption after broadcast before CLI response.");
          }
          return formatLaunchReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
        }
        if (rec?.status === "rejected") {
          await controllerStore.updateRequest(requestId, {
            state: "conflict",
            lastError: { code: rec.code ?? "SIGNATURE_CONFLICT", message: rec.message ?? "Launch conflict." },
          }, { releaseAuthorization: true });
          await chrome.devtools.evaluate(
            activeTab.sessionId,
            `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
            { timeoutMs: 10_000 },
          ).catch(() => {});
          return buildReportErrorResponse({
            statusPayload: currentStatusPayload(),
            code: rec.code ?? "SIGNATURE_CONFLICT",
            message: rec.message ?? "Launch reconciliation detected a conflict.",
            details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
          });
        }
        if (rec?.status === "uncertain") {
          return buildReportErrorResponse({
            statusPayload: currentStatusPayload(),
            code: rec.code ?? "LAUNCH_PENDING",
            message: rec.message ?? "Launch publication is still uncertain; retry reconciliation.",
            details: {
              requestId,
              seriesId: existing.seriesId,
              manifestId: existing.manifestId,
              durableLocal: Boolean(rec.durableLocal),
            },
          });
        }
        // If absent from a partial replica after a previously signed_local state, never re-sign!
        if (existing.state === "signed_local") {
          return buildReportErrorResponse({
            statusPayload: currentStatusPayload(),
            code: "LAUNCH_PENDING",
            message: "Previously signed launch record is not yet visible in the current replica; retry once synced.",
            details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
          });
        }
      }
    }

    // Fresh admission or continuing a pending_intent that never reached signing:
    const liveStatus = await refreshObserverStatus();
    if (!liveStatus?.initialized || !liveStatus?.canSign || !liveStatus?.otpReady || liveStatus?.controlFailed || liveStatus?.connection?.admissionRejected) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "CONTROLLER_NOT_READY",
        message: "Controller session is not ready to sign and publish experiments.",
      });
    }

    if (launchConfig.launchMode === "resume" && launchConfig.starting === "latest") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "CONCRETE_CHECKPOINT_REQUIRED",
        message: "Resumed launch requires a concrete 64-hex checkpoint revision; run 'experiments preview' first to resolve 'latest'.",
        details: { field: "starting" },
      });
    }

    // Revalidate proposal (seeds, overlaps, architecture, checkpoint presence) against live replica.
    const manifestLaunchConfig = toManifestLaunchConfig(launchConfig);
    const previewRes = await chrome.devtools.evaluate(
      activeTab.sessionId,
      `window.spireController.queryExperimentPreview(${JSON.stringify({ config: manifestLaunchConfig })})`,
      { timeoutMs: 15_000 },
    );
    if (previewRes?.status) lastObserverStatus = previewRes.status;
    if (!previewRes?.ok) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: previewRes?.error?.code ?? "INVALID_LAUNCH_PROPOSAL",
        message: previewRes?.error?.message ?? "Launch proposal failed revalidation.",
        details: previewRes?.error?.details,
      });
    }

    // Require a fresh scoped replica read before hard admission decisions.
    const freshReplica = await fetchFreshReplicaExperiments();
    if (!freshReplica.fresh) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "REPLICA_UNAVAILABLE",
        message: "Cannot evaluate launch admission without a fresh scoped replica observation.",
      });
    }

    // Enforce workload & concurrency budgets (excluding this request's own pending reservation if retrying).
    const otherPending = controllerStore.activePendingReservations().filter((r) => r.requestId !== requestId);
    const otherAuthorized = existing
      ? controllerStore.authorizedSeries.filter((id) => id !== existing.seriesId)
      : controllerStore.authorizedSeries;
    const budget = evaluateLaunchBudget({
      config: launchConfig,
      limits: config.limits,
      authorizedSeries: otherAuthorized,
      replicaExperiments: freshReplica.experiments,
      pendingReservations: otherPending,
      replicaFresh: true,
    });
    if (!budget.allowed) {
      if (watchStore) {
        await watchStore.recordBudgetRejection({
          requestId,
          operation: "launch",
          seriesId: existing?.seriesId ?? null,
          violation: budget.violation,
          caveats: budget.caveats,
        }).catch(() => {});
      }
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "BUDGET_EXCEEDED",
        message: budget.violation.message,
        details: {
          ...budget.violation,
          caveats: budget.caveats,
        },
      });
    }

    // Persist durable intent & reservation BEFORE calling browser signing.
    const seriesId = existing?.seriesId ?? generateSeriesId(Date.now());
    let intentEntry;
    try {
      const rec = await controllerStore.recordIntent({
        requestId,
        seriesId,
        normalizedRequest: launchConfig,
        requestHash,
        reservation: budget.reservation,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      });
      intentEntry = rec.entry;
    } catch (error) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: error instanceof SpireError ? error.code : "JOURNAL_FAILURE",
        message: error?.message ?? "Failed to persist controller launch intent.",
      });
    }

    // Update browser authorizedSeries so the newly minted series is authorized upon landing.
    await chrome.devtools.evaluate(
      activeTab.sessionId,
      `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
      { timeoutMs: 10_000 },
    );

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "LAUNCH_PENDING",
        message: "Injected interruption after durable intent persistence and before signing.",
        details: { requestId, seriesId: intentEntry.seriesId, manifestId: intentEntry.manifestId },
      });
    }

    // Materialize fresh weights or verify resume checkpoint bytes & publish durably in browser.
    const browserFault = ["before_outbox_write", "after_outbox_before_apply", "after_apply_before_broadcast"].includes(faultStage)
      ? faultStage
      : undefined;
    const launchRes = await chrome.devtools.evaluate(
      activeTab.sessionId,
      `window.spireController.launchExperiment(${JSON.stringify({
        seriesId: intentEntry.seriesId,
        config: manifestLaunchConfig,
        ...(browserFault ? { faultHook: browserFault } : {}),
      })})`,
      { timeoutMs: 45_000 },
    );
    if (launchRes?.status) lastObserverStatus = launchRes.status;

    const pub = launchRes?.publication;
    if (!launchRes?.ok) {
      const errCode = launchRes?.error?.code ?? pub?.code ?? "LAUNCH_FAILED";
      const errMsg = launchRes?.error?.message ?? pub?.message ?? "Launch failed.";
      // Definite pre-sign failure: release reservation & authorization cleanly.
      const isDefinitePreSign = !pub && [
        "CHECKPOINT_UNAVAILABLE",
        "CHECKPOINT_INVALID",
        "ARCHITECTURE_MISMATCH",
        "CONCRETE_CHECKPOINT_REQUIRED",
        "INVALID_LAUNCH_PROPOSAL",
      ].includes(errCode);
      if (isDefinitePreSign) {
        await controllerStore.updateRequest(requestId, {
          state: "failed",
          lastError: { code: errCode, message: errMsg },
        }, { releaseAuthorization: true });
        await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
          { timeoutMs: 10_000 },
        ).catch(() => {});
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: launchRes?.error?.details,
        });
      }
      if (pub?.status === "rejected") {
        await controllerStore.updateRequest(requestId, {
          state: "conflict",
          lastError: { code: errCode, message: errMsg },
        }, { releaseAuthorization: true });
        await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
          { timeoutMs: 10_000 },
        ).catch(() => {});
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: { requestId, seriesId: intentEntry.seriesId, manifestId: intentEntry.manifestId },
        });
      }
      // Uncertain outcome: keep reservation intact until reconciled!
      const signed = pub?.signedRecord;
      await controllerStore.updateRequest(requestId, {
        state: pub?.durableLocal ? "signed_local" : "pending_intent",
        durableLocal: Boolean(pub?.durableLocal),
        signedManifest: signed ? {
          id: signed.id,
          signature: signed.signature,
          created_at: signed.created_at,
          model_revision: signed.model_revision,
        } : intentEntry.signedManifest,
        remoteReceipt: pub?.remoteReceipt ?? null,
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: errCode === "INJECTED_INTERRUPTION" ? "LAUNCH_PENDING" : errCode,
        message: errMsg,
        details: {
          requestId,
          seriesId: intentEntry.seriesId,
          manifestId: intentEntry.manifestId,
          durableLocal: Boolean(pub?.durableLocal),
        },
      });
    }

    const signed = pub.signedRecord;
    const publishedEntry = await controllerStore.updateRequest(requestId, {
      state: "published",
      durableLocal: true,
      signedManifest: {
        id: signed.id,
        signature: signed.signature,
        created_at: signed.created_at,
        model_revision: signed.model_revision,
      },
      remoteReceipt: pub.remoteReceipt ?? null,
      lastError: null,
    });
    await refreshObserverStatus();

    if (faultStage === "after_broadcast_before_response") {
      throw new SpireError("INTERRUPTED_RESPONSE", "Injected interruption after broadcast before CLI response.");
    }

    return formatLaunchReceipt(currentStatusPayload(), publishedEntry, {
      idempotentReplay: Boolean(existing),
      seedCoverage: previewRes.report?.preview?.seedCoverage ?? null,
      warnings: previewRes.report?.preview?.warnings ?? [],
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

  async function executeSerializedExtend({ seriesId, rounds: extraRounds, requestId }) {
    const prereqError = checkControllerMutationPrereqs("extend experiments");
    if (prereqError) return prereqError;

    const normalizedArgs = { seriesId, rounds: extraRounds };
    const requestHash = computeMutationRequestHash(scope, "extend", normalizedArgs);
    const faultStage = await consumeTestFault();

    const existing = controllerStore.getRequest(requestId);
    if (existing) {
      if ((existing.kind ?? "launch") !== "extend" || existing.requestHash !== requestHash) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "REQUEST_CONFLICT",
          message: `Request ID '${requestId}' was already used with a different operation, arguments, or scope.`,
          details: { requestId, existingKind: existing.kind ?? "launch", existingSeriesId: existing.seriesId, existingState: existing.state },
        });
      }
      if (existing.state === "conflict") {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: existing.lastError?.code ?? "SIGNATURE_CONFLICT",
          message: existing.lastError?.message ?? "Extension request settled in a conflict.",
          details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
        });
      }
      if (existing.state === "published") {
        const recRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.reconcileLaunch(${JSON.stringify({ manifestId: existing.manifestId, seriesId: existing.seriesId })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (recRes?.status) lastObserverStatus = recRes.status;
        if (recRes?.ok && recRes.reconciliation?.remoteReceipt) {
          const updated = await controllerStore.updateRequest(requestId, {
            remoteReceipt: recRes.reconciliation.remoteReceipt,
          }).catch(() => existing);
          return formatExtendReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
        }
        return formatExtendReceipt(currentStatusPayload(), existing, { idempotentReplay: true });
      }
      if (existing.state === "pending_intent" || existing.state === "signed_local") {
        const recRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.reconcileLaunch(${JSON.stringify({
            manifestId: existing.manifestId,
            seriesId: existing.seriesId,
            ...(faultStage ? { faultHook: faultStage } : {}),
          })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (recRes?.status) lastObserverStatus = recRes.status;
        const rec = recRes?.reconciliation;
        if (rec && (rec.status === "applied" || rec.status === "already_applied_exact" || rec.status === "reconciled_from_replica")) {
          const m = rec.signedRecord;
          const updated = await controllerStore.updateRequest(requestId, {
            state: "published",
            durableLocal: true,
            signedManifest: m ? {
              id: m.id,
              signature: m.signature,
              created_at: m.created_at,
              model_revision: m.model_revision,
            } : existing.signedManifest,
            remoteReceipt: rec.remoteReceipt ?? existing.remoteReceipt,
            lastError: null,
          });
          await refreshObserverStatus();
          return formatExtendReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
        }
        if (rec?.status === "rejected") {
          await controllerStore.updateRequest(requestId, {
            state: "conflict",
            lastError: { code: rec.code ?? "SIGNATURE_CONFLICT", message: rec.message ?? "Extension reconciliation conflict." },
          });
          return buildReportErrorResponse({
            statusPayload: currentStatusPayload(),
            code: rec.code ?? "SIGNATURE_CONFLICT",
            message: rec.message ?? "Extension reconciliation detected a conflict.",
            details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId },
          });
        }
        if (rec?.status === "uncertain" || existing.state === "signed_local") {
          return buildReportErrorResponse({
            statusPayload: currentStatusPayload(),
            code: rec?.code ?? "EXTENSION_PENDING",
            message: rec?.message ?? "Previously signed extension record is not yet visible in the current replica; retry once synced.",
            details: { requestId, seriesId: existing.seriesId, manifestId: existing.manifestId, durableLocal: Boolean(rec?.durableLocal ?? existing.durableLocal) },
          });
        }
      }
    }

    const liveStatus = await refreshObserverStatus();
    if (!liveStatus?.initialized || !liveStatus?.canSign || !liveStatus?.otpReady || liveStatus?.controlFailed || liveStatus?.connection?.admissionRejected) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "CONTROLLER_NOT_READY",
        message: "Controller session is not ready to extend experiments.",
      });
    }
    if (!controllerStore.authorizedSeries.includes(seriesId)) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "UNAUTHORIZED_SERIES",
        message: `Series '${seriesId}' is not authorized for this controller.`,
        details: { seriesId },
      });
    }
    if (controllerStore.getSeriesHold(seriesId)) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "SERIES_PAUSED",
        message: `Series '${seriesId}' is paused; resume and complete it before extending.`,
        details: { seriesId },
      });
    }

    const freshReplica = await fetchFreshReplicaExperiments();
    if (!freshReplica.fresh) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "REPLICA_UNAVAILABLE",
        message: "Cannot evaluate extension admission without a fresh scoped replica observation.",
      });
    }

    const eligibility = inspectExtendEligibility(seriesId, freshReplica.experiments);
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
      replicaExperiments: freshReplica.experiments,
      pendingReservations: otherPending,
      replicaFresh: true,
    });
    if (!budget.allowed) {
      if (watchStore) {
        await watchStore.recordBudgetRejection({
          requestId,
          operation: "extend",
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
          addedWorkload: budget.addedWorkload,
          totalWorkload: budget.totalWorkload,
          caveats: budget.caveats,
        },
      });
    }

    const nextRound = lastManifest.round + 1;
    const nextManifestId = roundId(seriesId, nextRound);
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

    let intentEntry;
    try {
      const rec = await controllerStore.recordMutationIntent({
        requestId,
        kind: "extend",
        seriesId,
        target,
        normalizedRequest: normalizedArgs,
        requestHash,
        reservation: budget.reservation,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      });
      intentEntry = rec.entry;
    } catch (error) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: error instanceof SpireError ? error.code : "JOURNAL_FAILURE",
        message: error?.message ?? "Failed to persist controller extension intent.",
      });
    }

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "EXTENSION_PENDING",
        message: "Injected interruption after durable extension intent and before signing.",
        details: { requestId, seriesId, manifestId: intentEntry.manifestId },
      });
    }

    const browserFault = ["before_outbox_write", "after_outbox_before_apply", "after_apply_before_broadcast"].includes(faultStage)
      ? faultStage
      : undefined;
    const extRes = await chrome.devtools.evaluate(
      activeTab.sessionId,
      `window.spireController.extendExperiment(${JSON.stringify({
        seriesId,
        extraRounds,
        expectedNextManifestId: intentEntry.manifestId,
        expectedBaseRound: intentEntry.target.baseRound,
        expectedModelRevision: intentEntry.target.baseModelRevision,
        ...(browserFault ? { faultHook: browserFault } : {}),
      })})`,
      { timeoutMs: 45_000 },
    );
    if (extRes?.status) lastObserverStatus = extRes.status;

    const pub = extRes?.publication;
    if (!extRes?.ok) {
      const errCode = extRes?.error?.code ?? pub?.code ?? "EXTENSION_FAILED";
      const errMsg = extRes?.error?.message ?? pub?.message ?? "Series extension failed.";
      const isDefinitePreSign = !pub && [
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
      ].includes(errCode);
      if (isDefinitePreSign) {
        await controllerStore.updateRequest(requestId, {
          state: "failed",
          lastError: { code: errCode, message: errMsg },
        });
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: { requestId, seriesId, manifestId: intentEntry.manifestId },
        });
      }
      if (pub?.status === "rejected") {
        await controllerStore.updateRequest(requestId, {
          state: "conflict",
          lastError: { code: errCode, message: errMsg },
        });
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode,
          message: errMsg,
          details: { requestId, seriesId, manifestId: intentEntry.manifestId },
        });
      }
      const signed = pub?.signedRecord;
      await controllerStore.updateRequest(requestId, {
        state: pub?.durableLocal ? "signed_local" : "pending_intent",
        durableLocal: Boolean(pub?.durableLocal),
        signedManifest: signed ? {
          id: signed.id,
          signature: signed.signature,
          created_at: signed.created_at,
          model_revision: signed.model_revision,
        } : intentEntry.signedManifest,
        remoteReceipt: pub?.remoteReceipt ?? null,
        lastError: { code: errCode, message: errMsg },
      });
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: errCode === "INJECTED_INTERRUPTION" ? "EXTENSION_PENDING" : errCode,
        message: errMsg,
        details: { requestId, seriesId, manifestId: intentEntry.manifestId, durableLocal: Boolean(pub?.durableLocal) },
      });
    }

    const signed = pub.signedRecord;
    const publishedEntry = await controllerStore.updateRequest(requestId, {
      state: "published",
      durableLocal: true,
      signedManifest: {
        id: signed.id,
        signature: signed.signature,
        created_at: signed.created_at,
        model_revision: signed.model_revision,
      },
      remoteReceipt: pub.remoteReceipt ?? null,
      lastError: null,
    });
    await refreshObserverStatus();

    return formatExtendReceipt(currentStatusPayload(), publishedEntry, {
      idempotentReplay: Boolean(existing),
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
    if (existing) {
      if ((existing.kind ?? "launch") !== kind || existing.requestHash !== requestHash) {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "REQUEST_CONFLICT",
          message: `Request ID '${requestId}' was already used with a different operation, arguments, or scope.`,
          details: { requestId, existingKind: existing.kind ?? "launch", existingSeriesId: existing.seriesId, existingState: existing.state },
        });
      }
      if (existing.state === "conflict") {
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: existing.lastError?.code ?? "SIGNATURE_CONFLICT",
          message: existing.lastError?.message ?? `Lifecycle ${kind} request settled in a conflict.`,
          details: { requestId, seriesId, targets: existing.target?.targets ?? [] },
        });
      }
      if (existing.state === "published") {
        const recRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.reconcileLifecycleRevisions(${JSON.stringify({
            seriesId,
            status: targetStatus,
            targets: existing.target?.targets ?? [],
            holdAfter,
          })})`,
          { timeoutMs: 15_000 },
        ).catch(() => null);
        if (recRes?.status) lastObserverStatus = recRes.status;
        return formatLifecycleReceipt(currentStatusPayload(), existing, { idempotentReplay: true });
      }
      if (existing.state === "pending_intent" || existing.state === "signed_local" || existing.state === "partial") {
        const intendedTargets = existing.target?.targets ?? [];
        const browserFault = ["before_outbox_write", "after_outbox_before_apply", "after_apply_before_broadcast", "after_first_lifecycle_manifest", "after_first_lifecycle_before_second_sign"].includes(faultStage)
          ? faultStage
          : undefined;
        const applyRes = await chrome.devtools.evaluate(
          activeTab.sessionId,
          `window.spireController.applyLifecycleRevisions(${JSON.stringify({
            seriesId,
            status: targetStatus,
            targets: intendedTargets,
            holdAfter,
            ...(browserFault ? { faultHook: browserFault } : {}),
          })})`,
          { timeoutMs: 30_000 },
        );
        if (applyRes?.status) lastObserverStatus = applyRes.status;
        const pub = applyRes?.publication;
        if (applyRes?.ok) {
          if (kind === "resume") {
            await controllerStore.clearSeriesHold(seriesId);
          }
          const updated = await controllerStore.updateRequest(requestId, {
            state: "published",
            durableLocal: true,
            signedRevisions: pub?.results ?? existing.signedRevisions,
            remoteReceipt: pub?.remoteReceipt ?? existing.remoteReceipt,
            lastError: null,
          });
          await refreshObserverStatus();
          return formatLifecycleReceipt(currentStatusPayload(), updated, { idempotentReplay: true });
        }
        const errCode = applyRes?.error?.code ?? pub?.code ?? "LIFECYCLE_PENDING";
        const errMsg = applyRes?.error?.message ?? pub?.message ?? `Lifecycle ${kind} retry did not finish all targets.`;
        await controllerStore.updateRequest(requestId, {
          state: pub?.anyDurableLocal ? "partial" : existing.state,
          durableLocal: Boolean(pub?.anyDurableLocal ?? existing.durableLocal),
          signedRevisions: pub?.results ?? existing.signedRevisions,
          remoteReceipt: pub?.remoteReceipt ?? existing.remoteReceipt,
          lastError: { code: errCode, message: errMsg },
        });
        return buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: errCode === "INJECTED_INTERRUPTION" ? "LIFECYCLE_PENDING" : errCode,
          message: errMsg,
          details: {
            requestId,
            seriesId,
            targets: pub?.results ?? intendedTargets,
            durableLocal: Boolean(pub?.anyDurableLocal),
          },
        });
      }
    }

    const liveStatus = await refreshObserverStatus();
    if (!liveStatus?.initialized || !liveStatus?.canSign || !liveStatus?.otpReady || liveStatus?.controlFailed || liveStatus?.connection?.admissionRejected) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "CONTROLLER_NOT_READY",
        message: `Controller session is not ready to ${kind} experiments.`,
      });
    }
    if (!controllerStore.authorizedSeries.includes(seriesId)) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "UNAUTHORIZED_SERIES",
        message: `Series '${seriesId}' is not authorized for this controller.`,
        details: { seriesId },
      });
    }

    const freshReplica = await fetchFreshReplicaExperiments();
    if (!freshReplica.fresh) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(liveStatus),
        code: "REPLICA_UNAVAILABLE",
        message: `Cannot evaluate ${kind} targets without a fresh scoped replica observation.`,
      });
    }

    let targets;
    let coveredManifestIds = [];
    let seriesHold = null;
    if (kind === "pause") {
      const selection = selectPauseTargets(seriesId, freshReplica.experiments);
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
      const selection = selectResumeTargets(seriesId, hold, freshReplica.experiments);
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

    let intentEntry;
    try {
      const rec = await controllerStore.recordMutationIntent({
        requestId,
        kind,
        seriesId,
        target: { status: targetStatus, targets, coveredManifestIds },
        normalizedRequest: normalizedArgs,
        requestHash,
        seriesHold,
        faultHook: faultStage === "journal_write_fail" ? "journal_write_fail" : undefined,
      });
      intentEntry = rec.entry;
    } catch (error) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: error instanceof SpireError ? error.code : "JOURNAL_FAILURE",
        message: error?.message ?? `Failed to persist controller ${kind} intent.`,
      });
    }

    if (kind === "pause") {
      await chrome.devtools.evaluate(
        activeTab.sessionId,
        `window.spireController.setPausedSeries(${JSON.stringify(controllerStore.pausedSeriesIds)})`,
        { timeoutMs: 10_000 },
      );
    }

    if (faultStage === "after_intent_before_sign") {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "LIFECYCLE_PENDING",
        message: `Injected interruption after durable ${kind} intent and before signing.`,
        details: { requestId, seriesId, targets },
      });
    }

    const browserFault = ["before_outbox_write", "after_outbox_before_apply", "after_apply_before_broadcast", "after_first_lifecycle_manifest", "after_first_lifecycle_before_second_sign"].includes(faultStage)
      ? faultStage
      : undefined;
    const applyRes = await chrome.devtools.evaluate(
      activeTab.sessionId,
      `window.spireController.applyLifecycleRevisions(${JSON.stringify({
        seriesId,
        status: targetStatus,
        targets,
        holdAfter,
        ...(browserFault ? { faultHook: browserFault } : {}),
      })})`,
      { timeoutMs: 30_000 },
    );
    if (applyRes?.status) lastObserverStatus = applyRes.status;

    const pub = applyRes?.publication;
    if (!applyRes?.ok) {
      const errCode = applyRes?.error?.code ?? pub?.code ?? "LIFECYCLE_PENDING";
      const errMsg = applyRes?.error?.message ?? pub?.message ?? `Lifecycle ${kind} did not complete for all targets.`;
      await controllerStore.updateRequest(requestId, {
        state: pub?.anyDurableLocal ? "partial" : "pending_intent",
        durableLocal: Boolean(pub?.anyDurableLocal),
        signedRevisions: pub?.results ?? [],
        remoteReceipt: pub?.remoteReceipt ?? null,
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

    if (kind === "resume") {
      await controllerStore.clearSeriesHold(seriesId);
    }
    const publishedEntry = await controllerStore.updateRequest(requestId, {
      state: "published",
      durableLocal: true,
      signedRevisions: pub?.results ?? [],
      remoteReceipt: pub?.remoteReceipt ?? null,
      lastError: null,
    });
    await refreshObserverStatus();

    return formatLifecycleReceipt(currentStatusPayload(), publishedEntry, {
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

  function handleLaunch(params) {
    return enqueueMutation(
      params.requestId,
      computeLaunchRequestHash(scope, params.config),
      () => executeSerializedLaunch(params),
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

  async function pollActiveWatchesOnce() {
    if (!watchStore || watchPollInFlight || shutdownController.signal.aborted || daemonState === "stopping" || daemonState === "stopped") {
      return;
    }
    watchPollInFlight = true;
    try {
      const activeWatches = watchStore.listActiveWatches();
      for (const watch of activeWatches) {
        if (shutdownController.signal.aborted || daemonState === "stopping" || daemonState === "stopped") break;
        const now = Date.now();
        if (watch.lastPolledAt != null && (now - watch.lastPolledAt) < watch.pollIntervalMs && now < watch.deadlineAt) {
          continue;
        }
        if (daemonState !== "running" || !chrome?.isAlive() || !activeTab) {
          await watchStore.recordWatchObservation(watch.watchId, null, {
            now,
            disconnectError: new Error(`Daemon is ${daemonState}; browser unavailable.`),
          }).catch(() => {});
          continue;
        }
        let response = null;
        let disconnectError = null;
        try {
          response = await runObserverQuery(
            "queryRoundProgress",
            { seriesId: watch.seriesId, round: watch.round },
            { timeoutMs: 10_000 },
          );
        } catch (error) {
          disconnectError = error;
        }
        await watchStore.recordWatchObservation(watch.watchId, response, {
          now: Date.now(),
          disconnectError,
        }).catch(() => {});
      }
    } finally {
      watchPollInFlight = false;
    }
  }

  function startWatchLoop() {
    if (watchTimer || shutdownController.signal.aborted) return;
    watchTimer = setInterval(() => {
      void pollActiveWatchesOnce();
    }, 250);
    watchTimer.unref?.();
    void pollActiveWatchesOnce();
  }

  function stopWatchLoop() {
    if (watchTimer) {
      clearInterval(watchTimer);
      watchTimer = null;
    }
  }

  async function handleWatchesCreate(params) {
    if (!watchStore) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "WATCH_STORE_UNAVAILABLE",
        message: "Watch store is not initialized.",
      });
    }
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
    void pollActiveWatchesOnce();
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      payload: { watch },
    });
  }

  function handleWatchesList(params) {
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      payload: watchStore.listWatches(params ?? {}),
    });
  }

  function handleWatchesShow(params) {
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
      payload: { watch, events },
    });
  }

  async function handleWatchesCancel(params) {
    const result = await watchStore.cancelWatch(params.watchId, {
      ...(params.reason ? { reason: params.reason } : {}),
    });
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      payload: result,
    });
  }

  function handleEventsList(params) {
    return buildReportResponse({
      statusPayload: currentStatusPayload(),
      payload: watchStore.listEvents(params ?? {}),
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
    const event = watchStore.getEvent(params.eventId);
    if (!event) {
      return buildReportErrorResponse({
        statusPayload: currentStatusPayload(),
        code: "EVENT_NOT_FOUND",
        message: `Event '${params.eventId}' was not found.`,
        details: { eventId: params.eventId },
      });
    }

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
        payload: {
          event: rec.event,
          decision: rec.decision,
          idempotentReplay: rec.idempotentReplay,
        },
      });
    }

    if (rec.decision.executionState === "executed") {
      return buildReportResponse({
        statusPayload: currentStatusPayload(),
        payload: {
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
      });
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
        payload: {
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
      stopWatchLoop();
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
    watchStore = await WatchStore.open(paths.watchStatePath, scope);

    ipcServer = await createIpcServer(paths.socketPath, async ({ action, params }) => {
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
          config: toManifestLaunchConfig(params.config),
          ...(params.scheduleLimit !== undefined ? { scheduleLimit: params.scheduleLimit } : {}),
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
        daemonState = "reconnecting";
        lifecyclePromise = connectObserverSession({ isStartup: false }).finally(() => {
          lifecyclePromise = null;
          if (!shutdownController.signal.aborted && daemonState === "reconnecting") {
            daemonState = "running";
          }
        });
        await lifecyclePromise;
        await refreshObserverStatus();
        startWatchLoop();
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
        stopWatchLoop();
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
      startWatchLoop();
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
