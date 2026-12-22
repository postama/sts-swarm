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
  BUDGET_CAVEATS,
  computeConcurrencyOccupancy,
  evaluateLaunchBudget,
} from "./controller_budget.mjs";
import {
  computeLaunchRequestHash,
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
    const pending = controllerStore.activePendingReservations();
    for (const entry of pending) {
      if (shutdownController.signal.aborted) return;
      if (entry.kind && entry.kind !== "launch") continue;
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
          lastError: { code: rec.code ?? "SIGNATURE_CONFLICT", message: rec.message ?? "Launch reconciliation conflict." },
        }, { releaseAuthorization: true });
      }
    }

    // Sync durable authorizedSeries to browser, recover applicable authorized outbox entries,
    // and only then enable automatic progression.
    await browser.devtools.evaluate(
      tab.sessionId,
      `window.spireController.setAuthorizedSeries(${JSON.stringify(controllerStore.authorizedSeries)})`,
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

  async function runObserverQuery(methodName, params) {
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
        { timeoutMs: 15_000 },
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

  function handleLaunch(params) {
    const requestId = params.requestId;
    const requestHash = computeLaunchRequestHash(scope, params.config);
    const inFlight = inFlightLaunches.get(requestId);
    if (inFlight) {
      if (inFlight.requestHash !== requestHash) {
        return Promise.resolve(buildReportErrorResponse({
          statusPayload: currentStatusPayload(),
          code: "REQUEST_CONFLICT",
          message: `Request ID '${requestId}' is already in flight with a different launch configuration.`,
          details: { requestId },
        }));
      }
      return inFlight.promise;
    }

    const op = launchQueue.then(() => executeSerializedLaunch(params));
    launchQueue = op.catch(() => {});
    inFlightLaunches.set(requestId, { requestHash, promise: op });
    op.finally(() => {
      if (inFlightLaunches.get(requestId)?.promise === op) {
        inFlightLaunches.delete(requestId);
      }
    }).catch(() => {});
    return op;
  }

  async function shutdown({ exitCode = 0, skipExit = false } = {}) {
    if (shutdownPromise) return shutdownPromise;
    shutdownPromise = (async () => {
      daemonState = "stopping";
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
      if (action === "experiments.preview") {
        return await runObserverQuery("queryExperimentPreview", {
          config: toManifestLaunchConfig(params.config),
          ...(params.scheduleLimit !== undefined ? { scheduleLimit: params.scheduleLimit } : {}),
        });
      }
      if (action === "experiments.launch") {
        return await handleLaunch(params);
      }
      if (action === "rounds.compare") {
        return await runObserverQuery("queryRoundsCompare", params);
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
