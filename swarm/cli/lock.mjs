import { execFileSync } from "node:child_process";
import { randomUUID } from "node:crypto";
import { constants as fsConstants } from "node:fs";
import { chmod, mkdir, open, readFile, stat, unlink } from "node:fs/promises";
import { dirname } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { SpireError } from "./config.mjs";

const LOCK_MARKER = "spire-observer-daemon";

export function isPidAlive(pid) {
  if (!Number.isInteger(pid) || pid <= 0) return false;
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return error.code === "EPERM";
  }
}

export function isSpireDaemonPid(pid) {
  if (!isPidAlive(pid)) return false;
  if (pid === process.pid) return true;
  if (process.platform === "win32") return true;
  try {
    const out = execFileSync("ps", ["-p", String(pid), "-o", "command="], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
      timeout: 2000,
    }).trim();
    return out.includes("cli/daemon.mjs") || out.includes("spire-observer-daemon");
  } catch {
    // If ps is unavailable, assume alive PID could be active so we never kill or steal blindly.
    return false;
  }
}

export async function readLockFile(lockPath) {
  try {
    const raw = await readFile(lockPath, "utf8");
    if (!raw.trim()) return { empty: true };
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || parsed.marker !== LOCK_MARKER) {
      return { invalid: true };
    }
    return { record: parsed };
  } catch (error) {
    if (error.code === "ENOENT") return null;
    return { invalid: true };
  }
}

async function tryCreateLock(lockPath, record) {
  await mkdir(dirname(lockPath), { recursive: true, mode: 0o700 });
  const handle = await open(
    lockPath,
    fsConstants.O_CREAT | fsConstants.O_EXCL | fsConstants.O_WRONLY,
    0o600,
  );
  try {
    await handle.writeFile(JSON.stringify(record), "utf8");
  } finally {
    await handle.close();
  }
  await chmod(lockPath, 0o600).catch(() => {});
}

async function safeUnlinkIfSameInode(lockPath, expectedIno) {
  try {
    const info = await stat(lockPath);
    if (info.ino !== expectedIno) return false;
    await unlink(lockPath);
    return true;
  } catch (error) {
    if (error.code === "ENOENT") return true;
    return false;
  }
}

/**
 * Atomically acquire an exclusive lock file, recovering safely from crashed daemons
 * without deleting a live socket or terminating any foreign process.
 *
 * When `cleanupSocketPath` is provided, any stale socket at that path is removed
 * only AFTER this process holds exclusive ownership of `lockPath`.
 */
export async function acquireLock(
  lockPath,
  record,
  { probeSocket, codeOnConflict = "PROFILE_LOCKED", cleanupSocketPath = null } = {},
) {
  const payload = { ...record, marker: LOCK_MARKER, version: 1 };
  const release = async () => {
    const current = await readLockFile(lockPath);
    if (current?.record?.instanceId === payload.instanceId) {
      await unlink(lockPath).catch(() => {});
    }
  };

  for (let attempt = 0; attempt < 8; attempt += 1) {
    try {
      await tryCreateLock(lockPath, payload);
      if (cleanupSocketPath) {
        try {
          await unlink(cleanupSocketPath);
        } catch (error) {
          if (error.code !== "ENOENT") {
            await release().catch(() => {});
            throw error;
          }
        }
      }
      return {
        lockPath,
        record: payload,
        release,
      };
    } catch (error) {
      if (error.code !== "EEXIST") throw error;
    }

    let info;
    try {
      info = await stat(lockPath);
    } catch (error) {
      if (error.code === "ENOENT") continue;
      throw error;
    }

    const existing = await readLockFile(lockPath);
    if (!existing) continue;

    // A concurrent starter may have created the file moments ago and not finished writing yet.
    if (existing.empty) {
      await delay(50);
      if (attempt < 5) continue;
      await safeUnlinkIfSameInode(lockPath, info.ino);
      continue;
    }

    if (existing.invalid) {
      await safeUnlinkIfSameInode(lockPath, info.ino);
      continue;
    }

    const owner = existing.record;
    // 1. Probe existing daemon socket first: if it responds, it is definitely live.
    if (owner.socketPath && probeSocket) {
      const live = await probeSocket(owner.socketPath);
      if (live) {
        throw new SpireError(
          codeOnConflict,
          `Another observer daemon (pid ${owner.pid}) already owns this ${codeOnConflict === "ALREADY_RUNNING" ? "state directory" : "profile"}.`,
          { pid: owner.pid, stateDir: owner.stateDir, profileDir: owner.profileDir },
        );
      }
    }

    // 2. If the socket is not responding, check if the recorded PID is a live spire daemon (e.g. still starting up).
    if (isPidAlive(owner.pid) && isSpireDaemonPid(owner.pid)) {
      throw new SpireError(
        codeOnConflict,
        `Another observer daemon (pid ${owner.pid}) is starting or running for this ${codeOnConflict === "ALREADY_RUNNING" ? "state directory" : "profile"}.`,
        { pid: owner.pid, stateDir: owner.stateDir, profileDir: owner.profileDir },
      );
    }

    // 3. Stale lock (PID is dead or recycled by a foreign non-daemon process, and socket is dead).
    // Never unlink any socket path before holding exclusive ownership of lockPath: a concurrent
    // winner may have replaced the lock and bound a live socket while we were probing.
    await safeUnlinkIfSameInode(lockPath, info.ino);
  }

  throw new SpireError(codeOnConflict, "Could not acquire exclusive observer daemon lock after contention.");
}

/**
 * Clean up a stale state lock and stale socket using the same exclusive ownership
 * path as daemon startup, so a racing stop/cleanup can never remove a live daemon's socket.
 */
export async function cleanupStaleState(paths, { probeSocket, instanceId = randomUUID() } = {}) {
  try {
    const lock = await acquireLock(
      paths.stateLockPath,
      {
        pid: process.pid,
        instanceId,
        startedAt: Date.now(),
        stateDir: paths.stateDir,
        socketPath: paths.socketPath,
      },
      {
        probeSocket,
        codeOnConflict: "ALREADY_RUNNING",
        cleanupSocketPath: paths.socketPath,
      },
    );
    await lock.release();
    return { cleaned: true };
  } catch (error) {
    if (error instanceof SpireError && error.code === "ALREADY_RUNNING") {
      return { cleaned: false, conflict: error };
    }
    throw error;
  }
}
