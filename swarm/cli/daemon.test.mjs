import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdir, mkdtemp, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
  canonicalPath,
  MAX_IPC_REQUEST_BYTES,
  readInviteFile,
  redactSecret,
  statePaths,
  validateConfigObject,
} from "./config.mjs";
import { createIpcServer, probeDaemonSocket, sendIpcRequest, validateIpcRequest } from "./ipc.mjs";
import { acquireLock, cleanupStaleState, isPidAlive, readLockFile, readLockSnapshot, safeUnlinkIfSameSnapshot } from "./lock.mjs";
import { buildDaemonStatus, buildStoppedStatus } from "./status.mjs";

const validPin = "a".repeat(64);
const validEngine = "b".repeat(64);

test("validateConfigObject enforces explicit scope and forbids inline invites", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-cfg-"));
  try {
    assert.throws(
      () => validateConfigObject({
        origin: "http://127.0.0.1:8787",
        room: "main",
        admin: validPin,
        engineVersion: validEngine,
        invite: "secret-inline-token",
      }, { baseDir: dir, stateDir: dir }),
      /use inviteFile/,
    );
    assert.throws(
      () => validateConfigObject({
        origin: "http://127.0.0.1:8787/observer.html",
        room: "main",
        admin: validPin,
        engineVersion: validEngine,
      }, { baseDir: dir, stateDir: dir }),
      /must not include a path/,
    );
    assert.throws(
      () => validateConfigObject({
        origin: "http://127.0.0.1:8787",
        room: "main",
        admin: validPin,
        engineVersion: validEngine,
        unknownKey: true,
      }, { baseDir: dir, stateDir: dir }),
      /Unexpected config keys/,
    );

    const parsed = validateConfigObject({
      origin: "http://127.0.0.1:8787",
      room: "obs-room",
      admin: validPin,
      engineVersion: validEngine,
      inviteFile: "invite.token",
    }, { baseDir: dir, stateDir: dir });
    assert.equal(parsed.origin, "http://127.0.0.1:8787");
    assert.equal(parsed.room, "obs-room");
    assert.equal(parsed.inviteFile, canonicalPath(join(dir, "invite.token")));
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("readInviteFile enforces private permissions and redactSecret scrubs tokens", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-inv-"));
  try {
    const pubFile = join(dir, "public.token");
    await writeFile(pubFile, "tok123\n", { mode: 0o644 });
    await chmod(pubFile, 0o644);
    await assert.rejects(() => readInviteFile(pubFile), /chmod 600/);

    const privFile = join(dir, "private.token");
    await writeFile(privFile, "  tok.secret.value  \n", { mode: 0o600 });
    await chmod(privFile, 0o600);
    assert.equal(await readInviteFile(privFile), "tok.secret.value");

    assert.equal(
      redactSecret("error for tok.secret.value?invite=abc123&x=1", "tok.secret.value"),
      "error for [redacted]?invite=[redacted]&x=1",
    );
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("canonicalPath and acquireLock prevent contention across symlinks and recover stale locks safely", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-lock-"));
  try {
    const realProfile = join(dir, "real-profile");
    const linkProfile = join(dir, "link-profile");
    await symlink(realProfile, linkProfile);
    assert.equal(canonicalPath(linkProfile), canonicalPath(realProfile));

    const lockPath = join(dir, "test.lock");
    // Seed a stale lock pointing to a dead PID.
    await writeFile(lockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: 999_999_999,
      instanceId: "dead-instance",
      socketPath: join(dir, "missing.sock"),
    }), { mode: 0o600 });

    const lock1 = await acquireLock(lockPath, {
      pid: process.pid,
      instanceId: "live-1",
      socketPath: join(dir, "live.sock"),
    }, { probeSocket: async () => false });

    // Second acquire must fail while lock1 is live (same PID is current process).
    await assert.rejects(
      () => acquireLock(lockPath, {
        pid: process.pid,
        instanceId: "live-2",
        socketPath: join(dir, "live2.sock"),
      }, { probeSocket: async () => true }),
      /already owns/,
    );
    await lock1.release();

    // Foreign process PID in lock file: stale lock must be reclaimed WITHOUT killing the foreign process.
    const foreign = spawn(process.execPath, ["-e", "setTimeout(() => {}, 10000)"], { stdio: "ignore" });
    try {
      await writeFile(lockPath, JSON.stringify({
        marker: "spire-observer-daemon",
        version: 1,
        pid: foreign.pid,
        instanceId: "recycled-pid",
        socketPath: join(dir, "dead.sock"),
      }), { mode: 0o600 });

      const lock2 = await acquireLock(lockPath, {
        pid: process.pid,
        instanceId: "reclaimed",
        socketPath: join(dir, "new.sock"),
      }, { probeSocket: async () => false });
      assert.equal(isPidAlive(foreign.pid), true, "foreign process must NOT be terminated");
      await lock2.release();
    } finally {
      foreign.kill("SIGKILL");
    }
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("IPC server enforces allowlist, size limit, 0600 permissions, and survives client disconnects", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-ipc-"));
  const paths = statePaths(dir);
  let server;
  try {
    server = await createIpcServer(paths.socketPath, async ({ action }) => ({
      ok: true,
      action,
      pid: process.pid,
    }));

    const sockStat = await stat(paths.socketPath);
    assert.equal(sockStat.mode & 0o077, 0, "socket must not be group/world accessible");

    // Valid allowlisted request.
    const ok = await sendIpcRequest(paths.socketPath, "status");
    assert.equal(ok.ok, true);
    assert.equal(ok.action, "status");

    // Raw malformed JSON.
    const badJson = await new Promise((resolve) => {
      const c = createConnection({ path: paths.socketPath });
      let out = "";
      c.on("connect", () => c.write("{not-json\n"));
      c.on("data", (d) => { out += d.toString("utf8"); });
      c.on("end", () => resolve(JSON.parse(out.trim())));
    });
    assert.equal(badJson.ok, false);
    assert.equal(badJson.error.code, "BAD_REQUEST");

    // Disallowed action / arbitrary eval attempt.
    assert.throws(() => validateIpcRequest(JSON.stringify({ action: "eval", expression: "1+1" })), /unsupported/i);
    const badAction = await new Promise((resolve) => {
      const c = createConnection({ path: paths.socketPath });
      let out = "";
      c.on("connect", () => c.write(`${JSON.stringify({ action: "eval" })}\n`));
      c.on("data", (d) => { out += d.toString("utf8"); });
      c.on("end", () => resolve(JSON.parse(out.trim())));
    });
    assert.equal(badAction.ok, false);
    assert.equal(badAction.error.code, "BAD_REQUEST");

    // Oversized request.
    const oversized = await new Promise((resolve) => {
      const c = createConnection({ path: paths.socketPath });
      let out = "";
      c.on("connect", () => c.write(`${"x".repeat(MAX_IPC_REQUEST_BYTES + 128)}\n`));
      c.on("data", (d) => { out += d.toString("utf8"); });
      c.on("end", () => resolve(JSON.parse(out.trim())));
    });
    assert.equal(oversized.ok, false);
    assert.equal(oversized.error.code, "PAYLOAD_TOO_LARGE");

    // Abrupt client disconnect leaves server healthy.
    await new Promise((resolve) => {
      const c = createConnection({ path: paths.socketPath });
      c.on("connect", () => {
        c.write('{"action":"sta');
        c.destroy();
        resolve();
      });
    });
    const stillAlive = await sendIpcRequest(paths.socketPath, "ping");
    assert.equal(stillAlive.ok, true);
  } finally {
    await server?.close();
    await rm(dir, { recursive: true, force: true });
  }
});

test("status builder distinguishes live sync, direct peers, offline cache, empty replica, and stopped", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-st-"));
  try {
    const paths = statePaths(dir);
    const base = {
      config: { origin: "http://127.0.0.1:8787", room: "r", admin: validPin, engineVersion: validEngine, profileDir: paths.defaultProfileDir },
      paths,
      daemonState: "running",
      daemonPid: 100,
      startedAt: 1000,
      browserState: "ready",
      browserPid: 101,
      pageLoaded: true,
    };

    const synced = buildDaemonStatus({
      ...base,
      observerStatus: {
        initialized: true,
        otpReady: true,
        schedulerTicks: 2,
        engineUpdate: { status: "update_available", targetVersion: "c".repeat(64) },
        updatingPeers: { p2: "c".repeat(64) },
        connection: { state: "synced", relayAdmitted: true, readyPeerCount: 1, readyPeers: ["p1"], receivedSyncBatches: 1 },
        replica: { state: "synced", trackedManifests: 3, expectedResultChunks: 16, observedResultChunks: 16, completedManifests: 3 },
      },
    });
    assert.equal(synced.state, "synced_live");
    assert.deepEqual(synced.engineUpdate, { status: "update_available", targetVersion: "c".repeat(64) });
    assert.deepEqual(synced.updatingPeers, { p2: "c".repeat(64) });
    assert.equal(synced.sync.globalCompleteness, "unknown");
    assert.equal(synced.coverage.observedResultChunks, 16);
    assert.equal(synced.coverage.expectedResultChunks, 16);

    const directOnly = buildDaemonStatus({
      ...base,
      observerStatus: {
        initialized: true,
        otpReady: true,
        connection: { state: "direct_peers_only", relayAdmitted: false, readyPeerCount: 1, readyPeers: ["p1"], receivedSyncBatches: 1 },
        replica: { state: "synced", trackedManifests: 1, expectedResultChunks: 2, observedResultChunks: 2, completedManifests: 1 },
      },
    });
    assert.equal(directOnly.state, "direct_peers_only");

    const cachedOffline = buildDaemonStatus({
      ...base,
      observerStatus: {
        initialized: true,
        otpReady: true,
        connection: { state: "disconnected", relayAdmitted: false, readyPeerCount: 0, readyPeers: [], receivedSyncBatches: 0 },
        replica: { state: "cached_offline", trackedManifests: 3, expectedResultChunks: 16, observedResultChunks: 16, completedManifests: 3 },
      },
    });
    assert.equal(cachedOffline.state, "cached_offline");

    const empty = buildDaemonStatus({
      ...base,
      observerStatus: {
        initialized: true,
        otpReady: true,
        connection: { state: "relay_only", relayAdmitted: true, readyPeerCount: 0, readyPeers: [], receivedSyncBatches: 0 },
        replica: { state: "empty", trackedManifests: 0, expectedResultChunks: 0, observedResultChunks: 0, completedManifests: 0 },
      },
    });
    assert.equal(empty.state, "empty_replica");

    const stopped = buildStoppedStatus({ paths, alreadyStopped: true });
    assert.equal(stopped.state, "stopped");
    assert.equal(stopped.daemon.state, "stopped");
    assert.equal(stopped.alreadyStopped, true);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("stale probe overtaken by a winning starter preserves winning lock and live socket", async () => {
  const dir = await mkdtemp(join("/tmp", "sp-race-"));
  const paths = statePaths(dir);
  let winnerLock;
  let winnerServer;
  try {
    // Seed a stale lock (dead PID) and a dead socket placeholder at paths.socketPath.
    await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
    await writeFile(paths.stateLockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: 999_999_999,
      instanceId: "crashed-owner",
      stateDir: paths.stateDir,
      profileDir: paths.defaultProfileDir,
      socketPath: paths.socketPath,
    }), { mode: 0o600 });
    await writeFile(paths.socketPath, "stale-socket", { mode: 0o600 });

    // Pause the losing starter immediately after it obtains a negative probe on the stale owner.
    const loserProbed = Promise.withResolvers();
    const releaseLoser = Promise.withResolvers();
    let loserProbeCount = 0;

    const loserPromise = acquireLock(
      paths.stateLockPath,
      {
        pid: process.pid,
        instanceId: "losing-starter",
        stateDir: paths.stateDir,
        profileDir: paths.defaultProfileDir,
        socketPath: paths.socketPath,
      },
      {
        codeOnConflict: "ALREADY_RUNNING",
        cleanupSocketPath: paths.socketPath,
        probeSocket: async (socketPath) => {
          loserProbeCount += 1;
          const live = await probeDaemonSocket(socketPath);
          if (loserProbeCount === 1) {
            assert.equal(live, false, "first probe must observe the stale socket");
            loserProbed.resolve();
            await releaseLoser.promise;
          }
          return live;
        },
      },
    );

    await loserProbed.promise;

    // Winner reclaims the stale lock, removes the stale socket under exclusive ownership, and binds live IPC.
    winnerLock = await acquireLock(
      paths.stateLockPath,
      {
        pid: process.pid,
        instanceId: "winning-starter",
        stateDir: paths.stateDir,
        profileDir: paths.defaultProfileDir,
        socketPath: paths.socketPath,
      },
      {
        codeOnConflict: "ALREADY_RUNNING",
        cleanupSocketPath: paths.socketPath,
        probeSocket: probeDaemonSocket,
      },
    );
    winnerServer = await createIpcServer(paths.socketPath, async ({ action }) => ({
      ok: true,
      action,
      pid: process.pid,
      instanceId: "winning-starter",
    }));

    const winningLockStat = await stat(paths.stateLockPath);
    const winningSockStat = await stat(paths.socketPath);

    // Resume the losing starter: it must NOT unlink the winner's socket or lock and must fail with ALREADY_RUNNING.
    releaseLoser.resolve();
    await assert.rejects(
      () => loserPromise,
      (error) => error?.code === "ALREADY_RUNNING",
    );

    // Winning lock inode, record, and socket must be untouched, and a new client must reach the winner.
    assert.equal((await stat(paths.stateLockPath)).ino, winningLockStat.ino);
    assert.equal((await stat(paths.socketPath)).ino, winningSockStat.ino);
    const currentLock = await readLockFile(paths.stateLockPath);
    assert.equal(currentLock?.record?.instanceId, "winning-starter");

    const ping = await sendIpcRequest(paths.socketPath, "ping");
    assert.equal(ping.ok, true);
    assert.equal(ping.instanceId, "winning-starter");
  } finally {
    await winnerServer?.close();
    await winnerLock?.release();
    await rm(dir, { recursive: true, force: true });
  }
});

test("stop stale-cleanup fallback uses exclusive ownership and preserves a concurrently started daemon", async () => {
  const dir = await mkdtemp(join("/tmp", "sp-stop-race-"));
  const paths = statePaths(dir);
  let winnerLock;
  let winnerServer;
  try {
    await mkdir(paths.runtimeDir, { recursive: true, mode: 0o700 });
    await writeFile(paths.stateLockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: 999_999_998,
      instanceId: "dead-before-stop",
      stateDir: paths.stateDir,
      socketPath: paths.socketPath,
    }), { mode: 0o600 });
    await writeFile(paths.socketPath, "stale-socket", { mode: 0o600 });

    // Race cleanupStaleState against a winning starter.
    const stopProbed = Promise.withResolvers();
    const releaseStop = Promise.withResolvers();
    let stopProbeCount = 0;

    const cleanupPromise = cleanupStaleState(paths, {
      probeSocket: async (socketPath) => {
        stopProbeCount += 1;
        const live = await probeDaemonSocket(socketPath);
        if (stopProbeCount === 1) {
          assert.equal(live, false);
          stopProbed.resolve();
          await releaseStop.promise;
        }
        return live;
      },
    });

    await stopProbed.promise;

    winnerLock = await acquireLock(
      paths.stateLockPath,
      {
        pid: process.pid,
        instanceId: "winner-during-stop",
        stateDir: paths.stateDir,
        socketPath: paths.socketPath,
      },
      {
        codeOnConflict: "ALREADY_RUNNING",
        cleanupSocketPath: paths.socketPath,
        probeSocket: probeDaemonSocket,
      },
    );
    winnerServer = await createIpcServer(paths.socketPath, async ({ action }) => ({
      ok: true,
      action,
      pid: process.pid,
      instanceId: "winner-during-stop",
    }));

    releaseStop.resolve();
    const cleanupResult = await cleanupPromise;
    assert.equal(cleanupResult.cleaned, false);
    assert.equal(cleanupResult.conflict?.code, "ALREADY_RUNNING");

    // Winning daemon's socket and lock must still be live and reachable.
    const ping = await sendIpcRequest(paths.socketPath, "ping");
    assert.equal(ping.ok, true);
    assert.equal(ping.instanceId, "winner-during-stop");

    // After the winner shuts down and leaves a genuinely stale lock+socket, cleanupStaleState removes both.
    await winnerServer.close();
    winnerServer = null;
    await winnerLock.release();
    winnerLock = null;

    await writeFile(paths.stateLockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: 999_999_997,
      instanceId: "dead-after-stop",
      stateDir: paths.stateDir,
      socketPath: paths.socketPath,
    }), { mode: 0o600 });
    await writeFile(paths.socketPath, "stale-socket-2", { mode: 0o600 });

    const cleaned = await cleanupStaleState(paths, { probeSocket: probeDaemonSocket });
    assert.equal(cleaned.cleaned, true);
    await assert.rejects(() => stat(paths.stateLockPath), { code: "ENOENT" });
    await assert.rejects(() => stat(paths.socketPath), { code: "ENOENT" });
  } finally {
    await winnerServer?.close();
    await winnerLock?.release();
    await rm(dir, { recursive: true, force: true });
  }
});

test("validateIpcRequest validates exact arguments for reporting actions and rejects unsupported fields", () => {
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({ version: 1, action: "experiments.list", params: { limit: 3 } })),
    { version: 1, action: "experiments.list", params: { limit: 3 } },
  );
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({ version: 1, action: "experiments.show", params: { seriesId: "s1", limit: 10, beforeRound: 5 } })),
    { version: 1, action: "experiments.show", params: { seriesId: "s1", limit: 10, beforeRound: 5 } },
  );
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({ version: 1, action: "rounds.compare", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seed: 1000000 } })),
    { version: 1, action: "rounds.compare", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seed: 1000000 } },
  );
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({
      version: 1,
      action: "experiments.behavior",
      params: { seriesId: "s1", fromRound: 1, toRound: 10, character: "ironclad", minOffers: 3, tableLimit: 20, timeoutMs: 5000 },
    })),
    {
      version: 1,
      action: "experiments.behavior",
      params: { seriesId: "s1", fromRound: 1, toRound: 10, character: "ironclad", minOffers: 3, tableLimit: 20, timeoutMs: 5000 },
    },
  );

  // Reject unexpected params on status/ping/stop/reconnect.
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "status", params: {} })), /does not accept parameters/);
  // Reject unknown fields or out-of-range limits.
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.list", params: { limit: 0 } })), /between 1 and 100/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.list", params: { limit: 101 } })), /between 1 and 100/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.list", params: { extra: 1 } })), /unsupported fields/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.show", params: { seriesId: "" } })), /non-empty string/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.show", params: { seriesId: "s1", limit: 51 } })), /between 1 and 50/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.behavior", params: { seriesId: "s1", fromRound: 5, toRound: 2 } })), /cannot exceed/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.behavior", params: { seriesId: "s1", fromRound: 1, toRound: 51 } })), /exceeds maximum span/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.behavior", params: { seriesId: "s1", character: "invalid" } })), /character must be one of/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "experiments.behavior", params: { seriesId: "s1", tableLimit: 101 } })), /between 1 and 100/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.compare", params: { seriesId: "s1", baselineRound: 0, comparisonRound: 2 } })), /between 1/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.compare", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seed: -1 } })), /non-negative integer/);
  // Reject raw replica dump, arbitrary digest fetch, or arbitrary eval.
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "replica" })), /Unsupported daemon action/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "loadAnalytics", params: { digest: "a".repeat(64) } })), /Unsupported daemon action/);

  // Validate rounds.replay and rounds.analyze bounds and reject unsupported fields.
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({
      version: 1,
      action: "rounds.replay",
      params: { seriesId: "s1", round: 2, seed: 100, phase: "eval", cursor: 5, windowSize: 20, timeoutMs: 5000 },
    })),
    {
      version: 1,
      action: "rounds.replay",
      params: { seriesId: "s1", round: 2, seed: 100, phase: "eval", cursor: 5, windowSize: 20, timeoutMs: 5000 },
    },
  );
  assert.deepEqual(
    validateIpcRequest(JSON.stringify({
      version: 1,
      action: "rounds.analyze",
      params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, limit: 5, character: "ironclad", seeds: [100, 101], exampleLimit: 3, exampleOffset: 2, findingId: "recorded pattern", timeoutMs: 10000 },
    })),
    {
      version: 1,
      action: "rounds.analyze",
      params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, limit: 5, character: "ironclad", seeds: [100, 101], exampleLimit: 3, exampleOffset: 2, findingId: "recorded pattern", timeoutMs: 10000 },
    },
  );
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.replay", params: { seriesId: "s1", round: 1, seed: 100, phase: "final" } })), /phase must be one of/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.replay", params: { seriesId: "s1", round: 1, seed: 100, windowSize: 101 } })), /between 1 and 100/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.replay", params: { seriesId: "s1", round: 1, seed: 100, mode: "verify" } })), /unsupported fields/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.analyze", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, limit: 51 } })), /between 1 and 50/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.analyze", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, exampleLimit: 26 } })), /between 1 and 25/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.analyze", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, exampleOffset: 1 } })), /requires findingId/);
  assert.throws(() => validateIpcRequest(JSON.stringify({ action: "rounds.analyze", params: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [] } })), /non-empty array/);
});

test("safeUnlinkIfSameSnapshot refuses to unlink a lock replaced on the same inode", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-ino-reuse-"));
  try {
    const lockPath = join(dir, "state.lock");
    await writeFile(lockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: 999_999_999,
      instanceId: "stale-owner",
    }), { mode: 0o600 });

    const staleSnapshot = await readLockSnapshot(lockPath);
    assert.ok(staleSnapshot);

    // Overwrite in place to simulate Linux reusing the exact same inode for a new owner.
    await writeFile(lockPath, JSON.stringify({
      marker: "spire-observer-daemon",
      version: 1,
      pid: process.pid,
      instanceId: "live-winner",
    }), { mode: 0o600 });
    assert.equal((await stat(lockPath, { bigint: true })).ino, staleSnapshot.ino);

    assert.equal(await safeUnlinkIfSameSnapshot(lockPath, staleSnapshot), false);
    const current = await readLockFile(lockPath);
    assert.equal(current?.record?.instanceId, "live-winner");
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
