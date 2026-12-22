import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, rm, stat, symlink, writeFile } from "node:fs/promises";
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
import { createIpcServer, sendIpcRequest, validateIpcRequest } from "./ipc.mjs";
import { acquireLock, isPidAlive } from "./lock.mjs";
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
        connection: { state: "synced", relayAdmitted: true, readyPeerCount: 1, readyPeers: ["p1"], receivedSyncBatches: 1 },
        replica: { state: "synced", trackedManifests: 3, expectedResultChunks: 16, observedResultChunks: 16, completedManifests: 3 },
      },
    });
    assert.equal(synced.state, "synced_live");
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
