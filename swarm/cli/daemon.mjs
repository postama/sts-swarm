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
import { createIpcServer, probeDaemonSocket } from "./ipc.mjs";
import { toManifestLaunchConfig } from "./launch_config.mjs";
import { acquireLock } from "./lock.mjs";
import {
  buildDaemonStatus,
  buildReportErrorResponse,
  buildReportResponse,
  buildStoppedStatus,
} from "./status.mjs";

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
    await chrome.devtools.evaluate(tab.sessionId, "window.spireObserver?.close?.()", { timeoutMs: 3_000 }).catch(() => {});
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

  async function refreshObserverStatus() {
    if (!chrome?.isAlive() || !activeTab) return lastObserverStatus;
    try {
      const snap = await chrome.devtools.evaluate(activeTab.sessionId, "window.spireObserver.status()", { timeoutMs: 5_000 });
      if (snap && typeof snap === "object") {
        lastObserverStatus = snap;
      }
    } catch (error) {
      if (daemonState !== "stopping" && daemonState !== "stopped") {
        lastError = { code: "BROWSER_UNAVAILABLE", message: redactSecret(error.message, activeSecret) };
      }
    }
    return lastObserverStatus;
  }

  async function connectObserverSession({ isStartup = false } = {}) {
    if (shutdownController.signal.aborted) {
      throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
    }
    lastError = null;
    activeSecret = null;

    let invite;
    if (config.inviteFile) {
      invite = await readInviteFile(config.inviteFile);
      activeSecret = invite;
    }

    try {
      await closeActiveTab();
      const browser = await ensureChrome();
      if (shutdownController.signal.aborted) {
        throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
      }

      const tab = await browser.openObserverPage(config.origin, {
        timeoutMs: 20_000,
        signal: shutdownController.signal,
      });
      activeTab = tab;
      pageLoaded = true;

      const initPayload = {
        room: config.room,
        admin: config.admin,
        engineVersion: config.engineVersion,
        ...(config.signaling ? { signaling: config.signaling } : {}),
        ...(config.ice ? { ice: config.ice } : {}),
        ...(invite ? { invite } : {}),
      };

      const initStatus = await browser.devtools.evaluate(
        tab.sessionId,
        `window.spireObserver.init(${JSON.stringify(initPayload)})`,
        { timeoutMs: 45_000 },
      );
      if (shutdownController.signal.aborted) {
        await closeActiveTab();
        throw new SpireError("SHUTDOWN_IN_PROGRESS", "Daemon is shutting down.");
      }
      lastObserverStatus = initStatus;
      lastError = null;
      browserState = "ready";
      return initStatus;
    } catch (error) {
      const message = redactSecret(error?.message ?? "Observer initialization failed.", activeSecret);
      const isEngineMismatch = /Engine version mismatch/i.test(message);
      const code = isEngineMismatch
        ? "ENGINE_MISMATCH"
        : (error instanceof SpireError ? error.code : "OBSERVER_INIT_FAILED");
      lastError = { code, message };
      await refreshObserverStatus();
      if (isEngineMismatch || (isStartup && code === "BROWSER_UNAVAILABLE")) {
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
        `window.spireObserver.${methodName}(${JSON.stringify(params ?? {})})`,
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
