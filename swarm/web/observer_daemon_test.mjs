import { otpControlVm, otpEvalId, otpWireMessage } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { MAX_IPC_REQUEST_BYTES, statePaths } from "../cli/config.mjs";
import { isPidAlive } from "../cli/lock.mjs";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { signAdmin } from "./protocol.mjs";
import { buildSignedFixture } from "./signed_fixture.mjs";

const { values: options } = parseArgs({
  options: {
    headless: { type: "boolean" },
    "skip-build": { type: "boolean" },
    chrome: { type: "string" },
  },
});
if (!options.headless) throw new Error("Run with --headless");

const SPIRE_BIN = join(import.meta.dirname, "../bin/spire");

function runSpire(args, { env = {} } = {}) {
  return new Promise((resolve, reject) => {
    const child = spawn(process.execPath, [SPIRE_BIN, ...args], {
      env: { ...process.env, ...env },
      stdio: ["ignore", "pipe", "pipe"],
    });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (chunk) => { stdout += chunk.toString("utf8"); });
    child.stderr.on("data", (chunk) => { stderr += chunk.toString("utf8"); });
    child.on("error", reject);
    child.on("close", (code) => {
      let json = null;
      try {
        json = JSON.parse(stdout.trim());
      } catch {
        // Leave null if stdout was not valid JSON.
      }
      resolve({ code, stdout, stderr, json });
    });
  });
}

function sendRawSocket(socketPath, payload) {
  return new Promise((resolve, reject) => {
    const client = createConnection({ path: socketPath });
    let out = "";
    client.on("error", reject);
    client.on("connect", () => client.write(payload));
    client.on("data", (d) => { out += d.toString("utf8"); });
    client.on("end", () => {
      try {
        resolve(JSON.parse(out.trim()));
      } catch (err) {
        reject(new Error(`Invalid JSON from socket: ${out} (${err.message})`));
      }
    });
  });
}

async function startFixtureServer(assets, pin, port = 0) {
  return await serve(assets, {
    port,
    attach: (server) => attachRelay(server, { adminKey: pin }),
    handleRequest: async (request, response) => {
      const url = new URL(request.url, "http://127.0.0.1");
      const room = roomName(url.pathname);
      if (!room) return false;
      const denied = await roomAdmission(url, room, pin, request.headers.upgrade);
      if (!denied) return false;
      response.writeHead(denied.status, Object.fromEntries(denied.headers.entries()));
      response.end(await denied.text());
      return true;
    },
  });
}

async function stopFixtureServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

async function openPublisher(devtools, origin, room, pin, engineVersion, validInvite, messages) {
  const { browserContextId } = await devtools.call("Target.createBrowserContext");
  const pubUrl = new URL("/control.html", origin);
  pubUrl.searchParams.set("room", room);
  pubUrl.searchParams.set("admin", pin);
  pubUrl.searchParams.set("invite", validInvite);
  const tab = await devtools.open(pubUrl.href, `(async () => {
    const { LocalStore } = await import("/test-local-store.mjs");
    const store = new LocalStore(${JSON.stringify({ room, publicHex: pin, engineVersion })});
    await store.persist(${JSON.stringify(messages)});
  })()`, { browserContextId });
  await waitFor(
    () => devtools.evaluate(tab.sessionId, `swarmStatus().joined && swarmStatus().experiments.length === ${new Set(messages.filter((m) => m.type === "manifest").map((m) => m.id)).size}`),
    "control-only publisher joins private relay",
  );
  return {
    tab,
    browserContextId,
    close: async () => {
      await devtools.close(tab).catch(() => {});
      await devtools.call("Target.disposeBrowserContext", { browserContextId }).catch(() => {});
    },
  };
}

async function buildExtraRoundMessages(fixture, room, engineVersion) {
  const { type: _t, protocol_version: _pv, room: _r, signature: _s, ...fields } = fixture.eval2.manifest;
  const floorsList = [9, 10, 7, 11, 8, 9, 10];
  const manifest = await signAdmin(otpControlVm, "manifest", {
    ...fields,
    id: await otpEvalId(fields.series_id, 3),
    round: 3,
    phase: "eval",
    start_seed: 1_000_000,
    chunk_count: floorsList.length,
    model_revision: "3".repeat(64),
    created_at: 1_700_000_009_000,
    engine_version: engineVersion,
  }, room, fixture.keys.privateKey);
  const results = await Promise.all(floorsList.map((total_floors, chunk_index) => otpWireMessage("result", {
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "fixture-peer",
    digest: `3${String(chunk_index).padStart(63, "0")}`,
    summary: {
      count: 1, wins: 0, losses: 1, truncated: 0, hp: 0, decisions: 40 + total_floors * 8,
      act_ii: 1, act_iii: 0, total_floors, combats: total_floors, combat_wins: total_floors - 1,
      combat_hp: total_floors * 8, combat_deck_size: total_floors * 11, card_claims: total_floors, card_skips: 1,
    },
  })));
  return [manifest, ...results];
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const wrongEngine = engineVersion.startsWith("0") ? `1${engineVersion.slice(1)}` : `0${engineVersion.slice(1)}`;
const room = "observer-daemon-m1";
const fixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const expiredInvite = await signInvite({ room, exp: Date.now() - 10_000 }, fixture.keys.privateKey);

// Keep temp path short so Unix domain sockets stay well under macOS 104-byte limit.
const workDir = await mkdtemp(join("/tmp", "sp-obs-"));
const stateDir = join(workDir, "s1");
const stateDir2 = join(workDir, "s2");
const stateDirStartupStop = join(workDir, "s3");
const inviteFile = join(workDir, "invite.tok");
const configFile = join(workDir, "config.json");
const wrongEngineConfigFile = join(workDir, "wrong-engine.json");
const contendedConfigFile = join(workDir, "contended.json");

let service = await startFixtureServer(assets, fixture.pin, 0);
const fixedPort = service.server.address().port;

try {
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);

  const writeConfig = async (path, overrides = {}) => {
    const cfg = {
      origin: service.origin,
      room,
      admin: fixture.pin,
      engineVersion,
      inviteFile,
      ...(options.chrome ? { chrome: options.chrome } : {}),
      ...overrides,
    };
    await writeFile(path, JSON.stringify(cfg, null, 2), { mode: 0o600 });
  };

  await writeConfig(configFile);
  await writeConfig(wrongEngineConfigFile, { engineVersion: wrongEngine });

  const result = await withChrome(options.chrome, async (devtools) => {
    // --- Acceptance Check 1: Private relay + control-only publisher + detached CLI + observed scheduler tick ---
    let publisher = await openPublisher(devtools, service.origin, room, fixture.pin, engineVersion, validInvite, fixture.messages);
    try {
      const startRes = await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]);
      assert.equal(startRes.code, 0, `start failed: ${startRes.stdout} ${startRes.stderr}`);
      assert.equal(startRes.stderr, "", "JSON stdout/stderr must remain clean");
      assert.equal(startRes.json.ok, true);
      assert.equal(startRes.json.daemon.state, "running");
      assert.equal(startRes.stdout.includes(validInvite), false, "invite must not appear in start output");

      const daemonPid = startRes.json.daemon.pid;
      const browserPid = startRes.json.browser.pid;
      assert.ok(isPidAlive(daemonPid), "daemon survived after start CLI exited");
      assert.ok(isPidAlive(browserPid), "Chrome child is running under daemon");

      // Second independent CLI process queries status and waits for completed sync batch.
      const synced = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        assert.equal(res.code, 0);
        assert.equal(res.stdout.includes(validInvite), false);
        const s = res.json;
        return s.state === "synced_live" &&
          s.connection.relayAdmitted &&
          s.connection.readyPeerCount === 1 &&
          s.sync.completedBatches >= 1 &&
          !s.sync.applying &&
          s.coverage.trackedManifests === 3 &&
          s.coverage.observedResultChunks === 16 ? s : null;
      }, "daemon observer syncs fixture from control-only publisher", 45_000);

      assert.equal(synced.scope.room, room);
      assert.equal(synced.scope.admin, fixture.pin);
      assert.equal(synced.scope.engineVersion, engineVersion);
      assert.equal(synced.coverage.expectedResultChunks, 16);
      assert.equal(synced.coverage.completedManifests, 3);
      assert.equal(synced.sync.globalCompleteness, "unknown");
      assert.equal(synced.browser.canSign, false);
      assert.equal(synced.browser.workers, 0);

      // Observed OTP scheduler evaluation (replaces fixed sleep) confirming no eval5 / signing / compute.
      const beforeTicks = synced.sync.schedulerTicks;
      const afterTick = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        return res.json.sync.schedulerTicks > beforeTicks ? res.json : null;
      }, "observed OTP scheduler tick after sync", 15_000);
      assert.equal(afterTick.coverage.trackedManifests, 3, "observer must not auto-advance train5");
      assert.equal(afterTick.browser.canSign, false);
      assert.equal(afterTick.browser.workers, 0);

      // --- Acceptance Check 2: Contention, IPC hardening, permissions, disconnect, startup stop, clean stop ---
      const paths = statePaths(stateDir);
      const runDirStat = await stat(paths.runtimeDir);
      const sockStat = await stat(paths.socketPath);
      assert.equal(runDirStat.mode & 0o077, 0, "runtime dir must be private (0700)");
      assert.equal(sockStat.mode & 0o077, 0, "socket must be private (0600)");

      // Contention via symlinked profile path from a different state-dir.
      const profileLink = join(workDir, "profile-link");
      await symlink(paths.defaultProfileDir, profileLink);
      await writeConfig(contendedConfigFile, { profileDir: profileLink });
      const contended = await runSpire(["swarm", "start", "--config", contendedConfigFile, "--state-dir", stateDir2, "--json"]);
      assert.equal(contended.code, 1);
      assert.equal(contended.json.ok, false);
      assert.equal(contended.json.error.code, "PROFILE_LOCKED");

      // Malformed, disallowed, and oversized requests over Unix socket.
      const badJson = await sendRawSocket(paths.socketPath, "{malformed\n");
      assert.equal(badJson.ok, false);
      assert.equal(badJson.error.code, "BAD_REQUEST");

      const disallowed = await sendRawSocket(paths.socketPath, `${JSON.stringify({ action: "eval" })}\n`);
      assert.equal(disallowed.ok, false);
      assert.equal(disallowed.error.code, "BAD_REQUEST");

      const oversized = await sendRawSocket(paths.socketPath, `${"a".repeat(MAX_IPC_REQUEST_BYTES + 64)}\n`);
      assert.equal(oversized.ok, false);
      assert.equal(oversized.error.code, "PAYLOAD_TOO_LARGE");

      // Client disconnect does not stop daemon.
      await new Promise((resolve) => {
        const c = createConnection({ path: paths.socketPath });
        c.on("connect", () => { c.write('{"action":"status"'); c.destroy(); resolve(); });
      });
      const afterDisconnect = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
      assert.equal(afterDisconnect.code, 0);
      assert.equal(afterDisconnect.json.daemon.pid, daemonPid);

      // Allow control-sw.js to finish caching observer boot assets during the warm session.
      await delay(500);

      // Clean stop: waits for exit, leaves no Chrome child or usable stale socket.
      const stopRes = await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      assert.equal(stopRes.code, 0);
      assert.equal(stopRes.json.state, "stopped");
      await waitFor(() => !isPidAlive(daemonPid) && !isPidAlive(browserPid), "daemon and Chrome exit after stop", 10_000);
      await assert.rejects(() => stat(paths.socketPath), { code: "ENOENT" });

      // Repeated stop is idempotent and status distinguishes stopped daemon.
      const stopAgain = await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      assert.equal(stopAgain.code, 0);
      assert.equal(stopAgain.json.alreadyStopped, true);
      const stoppedStatus = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
      assert.equal(stoppedStatus.code, 0);
      assert.equal(stoppedStatus.json.state, "stopped");
      assert.equal(stoppedStatus.json.daemon.state, "stopped");

      // Simultaneous starts race: exactly one succeeds, one fails cleanly.
      const [raceA, raceB] = await Promise.all([
        runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDirStartupStop, "--json"]),
        runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDirStartupStop, "--json"]),
      ]);
      const winners = [raceA, raceB].filter((r) => r.code === 0);
      const losers = [raceA, raceB].filter((r) => r.code !== 0);
      assert.equal(winners.length, 1, `expected 1 winner, got ${JSON.stringify([raceA.json, raceB.json])}`);
      assert.equal(losers.length, 1);
      assert.ok(["ALREADY_RUNNING", "PROFILE_LOCKED"].includes(losers[0].json.error.code));
      const raceStop = await runSpire(["swarm", "stop", "--state-dir", stateDirStartupStop, "--json"]);
      assert.equal(raceStop.code, 0);

      // Shutdown during startup: spawn start and send stop while booting, verify clean teardown + restart.
      const slowStart = runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDirStartupStop, "--json"]);
      const startupPaths = statePaths(stateDirStartupStop);
      await waitFor(async () => {
        try { await stat(startupPaths.socketPath); return true; } catch { return false; }
      }, "startup socket appears", 10_000);
      const midStop = await runSpire(["swarm", "stop", "--state-dir", stateDirStartupStop, "--json"]);
      assert.equal(midStop.code, 0);
      await slowStart;
      await assert.rejects(() => stat(startupPaths.socketPath), { code: "ENOENT" });

      // --- Acceptance Check 3: Offline restart, engine pin mismatch without pruning, expired invite recovery & new round ---
      await publisher.close();
      publisher = null;
      await stopFixtureServer(service);
      service = null;

      // Restart against the SAME origin & engine pin while BOTH app host and relay are offline.
      const offlineStart = await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]);
      assert.equal(offlineStart.code, 0, `offline restart failed: ${offlineStart.stdout}`);
      const offlineStatus = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        const s = res.json;
        return s.browser.observerReady && s.coverage.trackedManifests === 3 && s.coverage.observedResultChunks === 16 ? s : null;
      }, "offline restart restores cached coverage with no live peer", 30_000);
      assert.equal(offlineStatus.state, "cached_offline");
      assert.equal(offlineStatus.connection.relayAdmitted, false);
      assert.equal(offlineStatus.connection.readyPeerCount, 0);
      assert.equal(offlineStatus.coverage.expectedResultChunks, 16);
      assert.equal(offlineStatus.coverage.completedManifests, 3);

      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);

      // Bring host & relay back on the SAME port/origin.
      service = await startFixtureServer(assets, fixture.pin, fixedPort);

      // Engine pin mismatch must reject startup WITHOUT reading or pruning the prior scope.
      const mismatchRes = await runSpire(["swarm", "start", "--config", wrongEngineConfigFile, "--state-dir", stateDir, "--json"]);
      assert.equal(mismatchRes.code, 1);
      assert.equal(mismatchRes.json.ok, false);
      assert.equal(mismatchRes.json.error.code, "ENGINE_MISMATCH");

      // Start with the correct pin and expired invite -> rejected, original cached scope still intact!
      await writeFile(inviteFile, `${expiredInvite}\n`, { mode: 0o600 });
      const restartValid = await runSpire(["swarm", "start", "--config", configFile, "--state-dir", stateDir, "--json"]);
      assert.equal(restartValid.code, 0);
      const rejected = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        assert.equal(res.stdout.includes(expiredInvite), false);
        return res.json.connection.admissionRejected ? res.json : null;
      }, "expired invite rejected on private relay", 20_000);
      assert.equal(rejected.state, "admission_rejected");
      assert.equal(rejected.connection.relayAdmitted, false);
      assert.equal(rejected.coverage.trackedManifests, 3, "prior scope must survive engine mismatch and expired invite");
      assert.equal(rejected.coverage.observedResultChunks, 16);

      // Replace invite file with valid invite, start publisher with an additional completed round, and reconnect!
      const extraMessages = await buildExtraRoundMessages(fixture, room, engineVersion);
      publisher = await openPublisher(
        devtools,
        service.origin,
        room,
        fixture.pin,
        engineVersion,
        validInvite,
        [...fixture.messages, ...extraMessages],
      );
      await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
      const reconnectRes = await runSpire(["swarm", "reconnect", "--state-dir", stateDir, "--json"]);
      assert.equal(reconnectRes.code, 0, `reconnect failed: ${reconnectRes.stdout}`);
      assert.equal(reconnectRes.stdout.includes(validInvite), false);

      const afterReconnect = await waitFor(async () => {
        const res = await runSpire(["swarm", "status", "--state-dir", stateDir, "--json"]);
        const s = res.json;
        return s.state === "synced_live" &&
          s.connection.relayAdmitted &&
          s.connection.readyPeerCount === 1 &&
          s.coverage.trackedManifests === 4 &&
          s.coverage.observedResultChunks === 23 ? s : null;
      }, "reconnect observes additional round while retaining original evidence", 45_000);
      assert.equal(afterReconnect.coverage.expectedResultChunks, 23);
      assert.equal(afterReconnect.coverage.completedManifests, 4);
      assert.equal(afterReconnect.browser.canSign, false);
      assert.equal(afterReconnect.browser.workers, 0);

      const finalStop = await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]);
      assert.equal(finalStop.code, 0);
      assert.equal(finalStop.json.state, "stopped");

      return {
        verified: true,
        room,
        engineVersion,
        checks: [
          "detached-cli-sync-and-observed-scheduler-tick",
          "ipc-hardening-permissions-contention-and-startup-stop",
          "offline-restart-cached-coverage",
          "engine-mismatch-reject-without-pruning",
          "expired-invite-recovery-and-additional-round",
        ],
      };
    } finally {
      await runSpire(["swarm", "stop", "--state-dir", stateDir, "--json"]).catch(() => {});
      await runSpire(["swarm", "stop", "--state-dir", stateDir2, "--json"]).catch(() => {});
      await runSpire(["swarm", "stop", "--state-dir", stateDirStartupStop, "--json"]).catch(() => {});
      if (publisher) await publisher.close();
    }
  });

  console.log(JSON.stringify(result, null, 2));
} finally {
  await stopFixtureServer(service);
  await rm(workDir, { recursive: true, force: true });
}
