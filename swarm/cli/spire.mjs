import { spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import { chmod, mkdir, readFile, unlink, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import {
  loadConfigFile,
  profileLockPath,
  readInviteFile,
  resolveStateDir,
  SpireError,
  statePaths,
} from "./config.mjs";
import { probeDaemonSocket, sendIpcRequest } from "./ipc.mjs";
import { cleanupStaleState, isPidAlive, isSpireDaemonPid, readLockFile } from "./lock.mjs";
import { buildErrorResponse, buildStoppedStatus } from "./status.mjs";

const DAEMON_SCRIPT = join(import.meta.dirname, "daemon.mjs");

function printResult(payload, jsonMode) {
  if (jsonMode) {
    process.stdout.write(`${JSON.stringify(payload)}\n`);
    return;
  }
  if (!payload.ok) {
    process.stderr.write(`Error [${payload.error?.code ?? "ERROR"}]: ${payload.error?.message ?? "Unknown error"}\n`);
    return;
  }
  process.stdout.write(`${JSON.stringify(payload, null, 2)}\n`);
}

async function readStartupError(path) {
  try {
    const raw = await readFile(path, "utf8");
    const parsed = JSON.parse(raw);
    if (parsed?.code && parsed?.message) return parsed;
  } catch {
    // No startup error recorded.
  }
  return null;
}

async function waitForDaemonExit(pid, timeoutMs = 10_000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (!isPidAlive(pid)) return true;
    await delay(50);
  }
  return !isPidAlive(pid);
}

async function handleStart(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  const config = await loadConfigFile(options.config, stateDir);
  if (options.chrome) config.chrome = options.chrome;

  // Validate invite file upfront without putting the secret in runtime config or argv.
  if (config.inviteFile) {
    await readInviteFile(config.inviteFile);
  }

  // Check if already running on this stateDir or profileDir.
  if (await probeDaemonSocket(paths.socketPath)) {
    throw new SpireError("ALREADY_RUNNING", "Observer daemon is already running for this state directory.");
  }
  const existingProfileLock = await readLockFile(profileLockPath(config.profileDir));
  if (existingProfileLock?.record) {
    const owner = existingProfileLock.record;
    if ((owner.socketPath && await probeDaemonSocket(owner.socketPath)) ||
        (isPidAlive(owner.pid) && isSpireDaemonPid(owner.pid))) {
      throw new SpireError("PROFILE_LOCKED", `Profile ${config.profileDir} is already owned by observer daemon pid ${owner.pid}.`);
    }
  }

  await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
  await chmod(paths.runtimeDir, 0o700).catch(() => {});

  const launchId = randomUUID();
  const launchConfigPath = join(paths.runtimeDir, `launch-${launchId}.json`);
  const launchErrorPath = join(paths.runtimeDir, `err-${launchId}.json`);

  await writeFile(
    launchConfigPath,
    JSON.stringify({ stateDir: paths.stateDir, config, startupErrorPath: launchErrorPath }),
    { mode: 0o600 },
  );
  await chmod(launchConfigPath, 0o600).catch(() => {});

  const child = spawn(process.execPath, [DAEMON_SCRIPT], {
    detached: true,
    stdio: "ignore",
    env: {
      ...process.env,
      SPIRE_DAEMON_CONFIG_PATH: launchConfigPath,
    },
  });
  const daemonPid = child.pid;
  child.unref();

  try {
    const deadline = Date.now() + 60_000;
    while (Date.now() < deadline) {
      if (!isPidAlive(daemonPid)) {
        const recorded = await readStartupError(launchErrorPath);
        if (recorded) {
          throw new SpireError(recorded.code, recorded.message);
        }
        if (await probeDaemonSocket(paths.socketPath)) {
          throw new SpireError("ALREADY_RUNNING", "Another observer daemon won startup for this state directory.");
        }
        throw new SpireError("STARTUP_FAILED", "Observer daemon exited before becoming ready.");
      }

      try {
        const status = await sendIpcRequest(paths.socketPath, "status", { timeoutMs: 5_000 });
        if (status?.ok && status.daemon?.pid === daemonPid && status.daemon?.state === "running") {
          return status;
        }
        if (status?.ok && status.daemon?.pid && status.daemon.pid !== daemonPid) {
          throw new SpireError("ALREADY_RUNNING", "Another observer daemon already owns this state directory.");
        }
        if (status && !status.ok) {
          throw new SpireError(status.error?.code ?? "STARTUP_FAILED", status.error?.message ?? "Daemon startup failed.");
        }
      } catch (error) {
        if (!(error instanceof SpireError) || error.code !== "DAEMON_NOT_RUNNING") {
          throw error;
        }
      }

      await delay(75);
    }
    throw new SpireError("STARTUP_TIMEOUT", "Timed out waiting for observer daemon startup.");
  } finally {
    await unlink(launchConfigPath).catch(() => {});
    await unlink(launchErrorPath).catch(() => {});
  }
}

async function handleStatus(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  try {
    return await sendIpcRequest(paths.socketPath, "status", { timeoutMs: 10_000 });
  } catch (error) {
    if (error instanceof SpireError && error.code === "DAEMON_NOT_RUNNING") {
      return buildStoppedStatus({ paths, alreadyStopped: true });
    }
    throw error;
  }
}

async function handleReconnect(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  return await sendIpcRequest(paths.socketPath, "reconnect", { timeoutMs: 60_000 });
}

async function handleStop(options) {
  const stateDir = resolveStateDir(options["state-dir"]);
  const paths = statePaths(stateDir);
  let daemonPid = null;
  const lock = await readLockFile(paths.stateLockPath);
  if (lock?.record?.pid) daemonPid = lock.record.pid;

  try {
    const response = await sendIpcRequest(paths.socketPath, "stop", { timeoutMs: 15_000 });
    if (daemonPid) {
      await waitForDaemonExit(daemonPid, 10_000);
    }
    return response;
  } catch (error) {
    if (error instanceof SpireError && error.code === "DAEMON_NOT_RUNNING") {
      // Clean up stale socket/lock ONLY through the shared exclusive state ownership path.
      if (daemonPid && isPidAlive(daemonPid) && isSpireDaemonPid(daemonPid)) {
        try { process.kill(daemonPid, "SIGTERM"); } catch {}
        await waitForDaemonExit(daemonPid, 5_000);
      }
      const cleanup = await cleanupStaleState(paths, { probeSocket: probeDaemonSocket });
      if (!cleanup.cleaned) {
        // A concurrent daemon took ownership; try stopping it via IPC without touching its socket.
        try {
          const response = await sendIpcRequest(paths.socketPath, "stop", { timeoutMs: 15_000 });
          const nextPid = cleanup.conflict?.details?.pid;
          if (nextPid) await waitForDaemonExit(nextPid, 10_000);
          return response;
        } catch (retryError) {
          if (retryError instanceof SpireError && retryError.code === "DAEMON_NOT_RUNNING") {
            return buildStoppedStatus({ paths, alreadyStopped: true });
          }
          throw retryError;
        }
      }
      return buildStoppedStatus({ paths, alreadyStopped: true });
    }
    throw error;
  }
}

export async function runCli(argv = process.argv.slice(2)) {
  let parsed;
  try {
    parsed = parseArgs({
      args: argv,
      allowPositionals: true,
      options: {
        config: { type: "string" },
        "state-dir": { type: "string" },
        chrome: { type: "string" },
        json: { type: "boolean", default: false },
      },
    });
  } catch (error) {
    const jsonMode = argv.includes("--json");
    printResult(buildErrorResponse("BAD_ARGS", error.message), jsonMode);
    return 1;
  }

  const { positionals, values } = parsed;
  const jsonMode = Boolean(values.json);
  const [group, command] = positionals;

  try {
    if (group !== "swarm" || !["start", "status", "reconnect", "stop"].includes(command)) {
      throw new SpireError(
        "BAD_ARGS",
        "Usage: spire swarm <start --config PATH | status | reconnect | stop> [--state-dir PATH] [--chrome PATH] [--json]",
      );
    }
    let result;
    if (command === "start") result = await handleStart(values);
    else if (command === "status") result = await handleStatus(values);
    else if (command === "reconnect") result = await handleReconnect(values);
    else if (command === "stop") result = await handleStop(values);

    printResult(result, jsonMode);
    return result?.ok ? 0 : 1;
  } catch (error) {
    const code = error instanceof SpireError ? error.code : "INTERNAL_ERROR";
    const message = error?.message ?? "Command failed.";
    printResult(buildErrorResponse(code, message), jsonMode);
    return 1;
  }
}
