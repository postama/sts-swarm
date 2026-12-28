import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, rm, writeFile } from "node:fs/promises";
import { createConnection } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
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
    child.stdout.on("data", (d) => { stdout += d.toString("utf8"); });
    child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });
    child.once("error", reject);
    child.once("close", (code) => {
      let parsed = null;
      try { parsed = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json: parsed });
    });
  });
}

async function startPrivateServer(assets, pin) {
  return await serve(assets, {
    port: 0,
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

async function stopServer(service) {
  if (!service) return;
  for (const socket of service.relay.clients) socket.terminate();
  service.relay.close();
  service.server.closeAllConnections();
  await new Promise((resolve) => service.server.close(() => resolve()));
}

const assets = await loadSwarmAssets(options["skip-build"]);
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const chromeArgs = options.chrome ? ["--chrome", options.chrome] : [];

const workDir = await mkdtemp(join(tmpdir(), "sp-ctrl-02b-"));
const room = "controller-02b";
const fixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const otherFixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: false });
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const service = await startPrivateServer(assets, fixture.pin);

const ctrlStateDir = join(workDir, "ctrl");
const obsStateDir = join(workDir, "obs");
const keyFile = join(workDir, "admin-key.json");
const wrongKeyFile = join(workDir, "wrong-key.json");
const inviteFile = join(workDir, "invite.token");
const ctrlConfigPath = join(workDir, "controller.json");
const obsConfigPath = join(workDir, "observer.json");
const faultFile = join(workDir, "fault.json");

async function writeJson(path, obj, mode = 0o600) {
  await writeFile(path, `${JSON.stringify(obj, null, 2)}\n`, { mode });
  await chmod(path, mode);
}

try {
  await writeJson(keyFile, fixture.backup, 0o600);
  await writeJson(wrongKeyFile, otherFixture.backup, 0o600);
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);

  const ctrlLimits = {
    maxRounds: 2,
    maxRunsPerRound: 3,
    maxTotalRuns: 4,
    maxSimulations: 2,
    maxConcurrentSeries: 1,
  };
  await writeJson(ctrlConfigPath, {
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: ctrlLimits,
  });
  await writeJson(obsConfigPath, {
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    inviteFile,
  });

  // --- Key provisioning & missing/mismatched key checks ---
  // 1. Starting controller BEFORE provisioning key must fail with KEY_MISSING without generating an identity.
  const startMissing = await runSpire(["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"]);
  assert.equal(startMissing.code, 1);
  assert.equal(startMissing.json?.error?.code, "KEY_MISSING", `expected KEY_MISSING, got ${JSON.stringify(startMissing.json)}`);

  // 2. Provisioning with a mismatched key fails with KEY_MISMATCH.
  const provMismatch = await runSpire([
    "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", wrongKeyFile,
    "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(provMismatch.code, 1);
  assert.equal(provMismatch.json?.error?.code, "KEY_MISMATCH");

  // 3. Offline/local provisioning with the valid disposable admin key succeeds.
  const provOk = await runSpire([
    "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", keyFile,
    "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(provOk.code, 0, `provision failed: ${provOk.stdout} ${provOk.stderr}`);
  assert.equal(provOk.json?.provisioned, true);
  assert.equal(provOk.json?.scope?.admin, fixture.pin);

  // --- Observer mode rejects launch ---
  const obsStart = await runSpire(["swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json"]);
  assert.equal(obsStart.code, 0, `observer start failed: ${obsStart.stdout}`);
  const tinyLaunchPath = join(workDir, "launch-tiny.json");
  await writeJson(tinyLaunchPath, {
    launchMode: "fresh",
    initSeed: 777,
    label: "tiny-live-02b",
    character: "ironclad",
    ascension: 0,
    rounds: 1,
    runsPerRound: 1,
    startSeed: 101,
    simulations: 1,
    learningRate: 0.003,
    width: 8,
    layers: 1,
    heads: 2,
    evalRuns: 1,
    evalStartSeed: 10000,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  });
  const obsLaunch = await runSpire([
    "experiments", "launch", "--config", tinyLaunchPath, "--request-id", "obs-reject-1",
    "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(obsLaunch.code, 1);
  assert.equal(obsLaunch.json?.error?.code, "OBSERVER_MODE");
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);

  // --- Acceptance Check 1: Live relay, dashboard + unauthorized eligible series + contributor + restart ---
  await withChrome(options.chrome, async (devtools) => {
    const dashUrl = new URL("/control.html", service.origin);
    dashUrl.searchParams.set("room", room);
    dashUrl.searchParams.set("admin", fixture.pin);
    dashUrl.searchParams.set("invite", validInvite);

    // Seed the verification-only dashboard with an already-eligible unauthorized series (paired-m5-fixture:5 missing eval5)
    // AND a frozen final panel record to prove controller neither advances unauthorized series nor reconciles final panels.
    const { browserContextId: dashCtx } = await devtools.call("Target.createBrowserContext");
    const dashTab = await devtools.open(dashUrl.href, `(async () => {
      const { LocalStore } = await import("/protocol.mjs").then(() => import("/test-local-store.mjs")).catch(() => ({}));
      if (LocalStore) return;
    })()`, { browserContextId: dashCtx }).catch(() => null);
    if (dashTab) await devtools.close(dashTab).catch(() => {});

    // Open clean verification-only dashboard and seed via IndexedDB directly so no extra test asset is needed.
    const seedAndOpen = async (ctx) => {
      const tab = await devtools.open(dashUrl.href, `(async () => {
        const db = await new Promise((resolve, reject) => {
          const req = indexedDB.open("spire-swarm", 5);
          req.onupgradeneeded = () => {
            for (const name of ["tier1", "experience", "final_panels", "controller_outbox"]) {
              if (!req.result.objectStoreNames.contains(name)) {
                const s = req.result.createObjectStore(name, { keyPath: "key" });
                s.createIndex("scope", "scope");
              }
            }
          };
          req.onsuccess = () => resolve(req.result);
          req.onerror = () => reject(req.error);
        });
        const scope = ${JSON.stringify([room, fixture.pin, engineVersion])};
        const enc = new TextEncoder();
        const sha = async (bytes) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)), b => b.toString(16).padStart(2, "0")).join("");
        const messages = ${JSON.stringify(fixture.messages)};
        const entries = await Promise.all(messages.map(async (m) => {
          const bytes = enc.encode(JSON.stringify(m));
          return { key: [...scope, m.type, m.id ?? m.manifest_id, m.chunk_index ?? 0], scope, revision: m.revision, bytes, hash: await sha(bytes) };
        }));
        const tx = db.transaction("tier1", "readwrite");
        for (const e of entries) tx.objectStore("tier1").put(e);
        await new Promise((res, rej) => { tx.oncomplete = res; tx.onabort = () => rej(tx.error); });
        db.close();
      })()`, { browserContextId: ctx });
      return tab;
    };

    const monitorTab = await seedAndOpen(dashCtx);
    await waitFor(
      () => devtools.evaluate(monitorTab.sessionId, "swarmStatus().joined && swarmStatus().experiments.length === 3"),
      "verification-only dashboard joins with unauthorized eligible series",
      30_000,
    );
    const monInit = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
    assert.equal(monInit.canSign, false);
    assert.equal(monInit.workers, 0);

    // Start controller daemon (with fault env wired for later check 3).
    const ctrlStart = await runSpire(
      ["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"],
      { env: { SPIRE_TEST_FAULT_FILE: faultFile } },
    );
    assert.equal(ctrlStart.code, 0, `controller start failed: ${ctrlStart.stdout} ${ctrlStart.stderr}`);
    assert.equal(ctrlStart.json?.mode, "controller");
    assert.equal(ctrlStart.json?.browser?.canSign, true);
    assert.equal(ctrlStart.json?.browser?.workers, 0);
    assert.equal(ctrlStart.json?.controller?.ready, true);
    assert.equal(ctrlStart.json?.controller?.progressionEnabled, true);

    // Wait for controller to sync with the verification-only dashboard and see the unauthorized series.
    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", ctrlStateDir, "--json"]);
      return st.json?.coverage?.trackedManifests >= 3 ? st.json : null;
    }, "controller syncs unauthorized series from dashboard", 30_000);

    // Wait >2s and verify controller did NOT auto-sign eval5 for the unauthorized eligible series!
    await delay(2_500);
    const monBeforeLaunch = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
    assert.equal(
      monBeforeLaunch.experiments.some((e) => e.manifest.id === "paired-m5-fixture:5:eval"),
      false,
      "controller must not auto-advance unauthorized eligible series",
    );

    // Launch tiny series via actual CLI!
    const launchRes = await runSpire([
      "experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-live-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(launchRes.code, 0, `launch failed: ${launchRes.stdout} ${launchRes.stderr}`);
    const launch = launchRes.json?.launch;
    assert.equal(launch.requestId, "req-live-1");
    assert.ok(launch.seriesId);
    assert.equal(launch.manifestId, `${launch.seriesId}:1`);
    assert.equal(launch.durableLocal, true);
    assert.equal(launch.remoteReceipt.broadcastAttempted, true);
    assert.ok(launch.signature);
    assert.ok(launch.signedAt > 0);

    // Idempotent duplicate launch with same requestId returns exact same seriesId, manifestId, and signature!
    const dupRes = await runSpire([
      "experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-live-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(dupRes.code, 0);
    assert.equal(dupRes.json?.launch?.idempotentReplay, true);
    assert.equal(dupRes.json?.launch?.seriesId, launch.seriesId);
    assert.equal(dupRes.json?.launch?.manifestId, launch.manifestId);
    assert.equal(dupRes.json?.launch?.signature, launch.signature);
    assert.equal(dupRes.json?.launch?.signedAt, launch.signedAt);

    // Same requestId with different config fails with REQUEST_CONFLICT!
    const changedLaunchPath = join(workDir, "launch-changed.json");
    await writeJson(changedLaunchPath, {
      launchMode: "fresh", initSeed: 778, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 1, startSeed: 101, simulations: 1,
      learningRate: 0.003, width: 8, layers: 1, heads: 2, evalRuns: 1, evalStartSeed: 10000,
    });
    const conflictRes = await runSpire([
      "experiments", "launch", "--config", changedLaunchPath, "--request-id", "req-live-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(conflictRes.code, 1);
    assert.equal(conflictRes.json?.error?.code, "REQUEST_CONFLICT");

    // Verify verification-only dashboard observes the EXACT signed manifest!
    const observedLaunch = await waitFor(async () => {
      const s = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === launch.manifestId)?.manifest ?? null;
    }, "dashboard observes exact signed launch manifest", 20_000);
    assert.equal(observedLaunch.signature, launch.signature);
    assert.equal(observedLaunch.created_at, launch.signedAt);
    assert.equal(observedLaunch.model_revision, launch.modelRevision);

    // While series is active/incomplete, maxConcurrentSeries (1) rejects a second launch!
    const secondWhileBusy = await runSpire([
      "experiments", "launch", "--config", changedLaunchPath, "--request-id", "req-busy-slot",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(secondWhileBusy.code, 1);
    assert.equal(secondWhileBusy.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(secondWhileBusy.json?.error?.details?.limit, "maxConcurrentSeries");

    // Boot a compute contributor (workers=1) to execute training rollout & held-out evaluation!
    const { browserContextId: workerCtx } = await devtools.call("Target.createBrowserContext");
    const workerUrl = new URL("/control.html", service.origin);
    workerUrl.searchParams.set("mode", "worker");
    workerUrl.searchParams.set("workers", "1");
    workerUrl.searchParams.set("room", room);
    workerUrl.searchParams.set("admin", fixture.pin);
    workerUrl.searchParams.set("invite", validInvite);
    const workerTab = await devtools.open(workerUrl.href, undefined, { browserContextId: workerCtx });

    // Wait for training report and held-out evaluation manifest to be published AND completed!
    const expectedEvalId = `${launch.seriesId}:1:eval`;
    const completedView = await waitFor(async () => {
      const s = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
      const trainEntry = s.experiments.find((e) => e.manifest.id === launch.manifestId);
      const evalEntry = s.experiments.find((e) => e.manifest.id === expectedEvalId);
      if (trainEntry?.training && evalEntry && evalEntry.results.length >= 1) {
        return { trainEntry, evalEntry, all: s.experiments };
      }
      return null;
    }, "contributor + controller complete training and held-out eval", 90_000);

    const firstTrainingSig = completedView.trainEntry.training.signature;
    const firstEvalSig = completedView.evalEntry.manifest.signature;

    // Restart controller daemon and confirm: one series, one report & eval manifest, zero controller workers,
    // and unauthorized series still received no auto-signatures!
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    const ctrlRestart = await runSpire(
      ["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"],
      { env: { SPIRE_TEST_FAULT_FILE: faultFile } },
    );
    assert.equal(ctrlRestart.code, 0);
    assert.equal(ctrlRestart.json?.browser?.workers, 0);
    await delay(2_500);

    const monAfterRestart = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
    const trainAfter = monAfterRestart.experiments.find((e) => e.manifest.id === launch.manifestId);
    const evalAfter = monAfterRestart.experiments.find((e) => e.manifest.id === expectedEvalId);
    assert.equal(trainAfter.training.signature, firstTrainingSig);
    assert.equal(evalAfter.manifest.signature, firstEvalSig);
    assert.equal(evalAfter.results.length, 1);
    assert.equal(
      monAfterRestart.experiments.some((e) => e.manifest.id === "paired-m5-fixture:5:eval"),
      false,
      "unauthorized series must remain visible without auto-signatures after restart",
    );

    // Close contributor now so later launches stay incomplete and we can test concurrent slot contention!
    await devtools.close(workerTab).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: workerCtx }).catch(() => {});

    // --- Acceptance Check 2: Budget boundaries, invalid seeds, resume latest/width/corrupt bytes ---
    const badSeedPath = join(workDir, "bad-seed.json");
    await writeJson(badSeedPath, {
      launchMode: "fresh", initSeed: 1, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 2, startSeed: 100, simulations: 1,
      width: 8, layers: 1, heads: 2, evalRuns: 1, evalStartSeed: 101,
    });
    const badSeedRes = await runSpire(["experiments", "launch", "--config", badSeedPath, "--request-id", "req-bad-seed", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(badSeedRes.code, 1);
    assert.match(badSeedRes.json?.error?.message ?? "", /outside the training range/);

    // Budget boundary: maxRounds (3 > 2)
    const overRoundsPath = join(workDir, "over-rounds.json");
    await writeJson(overRoundsPath, {
      launchMode: "fresh", initSeed: 1, character: "ironclad", ascension: 0,
      rounds: 3, runsPerRound: 1, startSeed: 100, simulations: 1,
      width: 8, layers: 1, heads: 2, evalRuns: 0,
    });
    const overRoundsRes = await runSpire(["experiments", "launch", "--config", overRoundsPath, "--request-id", "req-over-rounds", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(overRoundsRes.code, 1);
    assert.equal(overRoundsRes.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(overRoundsRes.json?.error?.details?.limit, "maxRounds");

    // Budget boundary: training fits (2 <= 3) but train + eval (2 + 2 = 4) exceeds maxRunsPerRound (3)
    const overPerRoundPath = join(workDir, "over-per-round.json");
    await writeJson(overPerRoundPath, {
      launchMode: "fresh", initSeed: 1, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 2, startSeed: 100, simulations: 1,
      width: 8, layers: 1, heads: 2, evalRuns: 2, evalStartSeed: 20000,
    });
    const overPerRoundRes = await runSpire(["experiments", "launch", "--config", overPerRoundPath, "--request-id", "req-over-per-round", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(overPerRoundRes.code, 1);
    assert.equal(overPerRoundRes.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(overPerRoundRes.json?.error?.details?.limit, "maxRunsPerRound");

    // Budget boundary: training fits (2*2=4 <= 4) but train + eval (2*(2+1)=6) exceeds maxTotalRuns (4)
    const overTotalPath = join(workDir, "over-total.json");
    await writeJson(overTotalPath, {
      launchMode: "fresh", initSeed: 1, character: "ironclad", ascension: 0,
      rounds: 2, runsPerRound: 2, startSeed: 100, simulations: 1,
      width: 8, layers: 1, heads: 2, evalRuns: 1, evalStartSeed: 20000,
    });
    const overTotalRes = await runSpire(["experiments", "launch", "--config", overTotalPath, "--request-id", "req-over-total", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(overTotalRes.code, 1);
    assert.equal(overTotalRes.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(overTotalRes.json?.error?.details?.limit, "maxTotalRuns");

    // Budget boundary: maxSimulations (3 > 2)
    const overSimsPath = join(workDir, "over-sims.json");
    await writeJson(overSimsPath, {
      launchMode: "fresh", initSeed: 1, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 1, startSeed: 100, simulations: 3,
      width: 8, layers: 1, heads: 2, evalRuns: 0,
    });
    const overSimsRes = await runSpire(["experiments", "launch", "--config", overSimsPath, "--request-id", "req-over-sims", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(overSimsRes.code, 1);
    assert.equal(overSimsRes.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(overSimsRes.json?.error?.details?.limit, "maxSimulations");

    // Resume with "latest" is rejected at launch (CONCRETE_CHECKPOINT_REQUIRED)
    const resumeLatestPath = join(workDir, "resume-latest.json");
    await writeJson(resumeLatestPath, {
      launchMode: "resume", starting: "latest", character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 1, startSeed: 500, simulations: 1, evalRuns: 0,
    });
    const resumeLatestRes = await runSpire(["experiments", "launch", "--config", resumeLatestPath, "--request-id", "req-resume-latest", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(resumeLatestRes.code, 1);
    assert.equal(resumeLatestRes.json?.error?.code, "CONCRETE_CHECKPOINT_REQUIRED");

    // Resume with width override fails consistently in both preview and launch (ARCHITECTURE_MISMATCH)
    const trainedRev = completedView.trainEntry.training.model_revision;
    const resumeWidthPath = join(workDir, "resume-width.json");
    await writeJson(resumeWidthPath, {
      launchMode: "resume", starting: trainedRev, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 1, startSeed: 500, simulations: 1, width: 16, evalRuns: 0,
    });
    const prevMismatch = await runSpire(["experiments", "preview", "--config", resumeWidthPath, "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(prevMismatch.code, 1);
    assert.equal(prevMismatch.json?.error?.code, "ARCHITECTURE_MISMATCH");
    const launchMismatch = await runSpire(["experiments", "launch", "--config", resumeWidthPath, "--request-id", "req-resume-width", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(launchMismatch.code, 1);
    assert.equal(launchMismatch.json?.error?.code, "ARCHITECTURE_MISMATCH");

    // Resume with a checkpoint whose bytes fail validation -> CHECKPOINT_INVALID (and releases temporary reservation).
    const corruptBytes = new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8]);
    const corruptDigest = await crypto.subtle.digest("SHA-256", corruptBytes)
      .then((buf) => Array.from(new Uint8Array(buf), (b) => b.toString(16).padStart(2, "0")).join(""));
    const { signAdmin } = await import("./protocol.mjs");
    const corruptManifest = await signAdmin(otpControlVm, "manifest", {
      id: "corrupt-ckpt-series:1",
      series_id: "corrupt-ckpt-series",
      round: 1,
      rounds: 1,
      phase: "train",
      workload: "campaign_self_play",
      start_seed: 900,
      chunk_size: 1,
      chunk_count: 1,
      engine_version: engineVersion,
      model_revision: "a".repeat(64),
      simulations: 1,
      ascension: 0,
      width: 8,
      layers: 1,
      heads: 2,
      learning_rate: 0.003,
      eval_runs: 0,
      character: "ironclad",
      strategic_replay_rounds: 1,
      tactical_replay_rounds: 3,
      launch_mode: "fresh",
      optimizer_state: "fresh",
      init_seed: 1,
    }, room, fixture.keys.privateKey);
    const corruptTraining = await signAdmin(otpControlVm, "training", {
      manifest_id: "corrupt-ckpt-series:1",
      model_revision: corruptDigest,
      analytics_revision: "b".repeat(64),
      initial_loss: 1,
      epochs: [[1, 1], [1, 1], [1, 1]],
      examples: 1,
      optimizer_steps: 5,
      strategic_initial_loss: 0,
      strategic_epochs: [],
      strategic_examples: 0,
      strategic_optimizer_steps: 0,
    }, room, fixture.keys.privateKey);
    // Seed corrupt checkpoint bytes + signed training report into a temporary peer so controller can fetch the bytes and fail decode validation.
    const { browserContextId: corruptPeerCtx } = await devtools.call("Target.createBrowserContext");
    const corruptPeerTab = await devtools.open(dashUrl.href, `(async () => {
      const db = await new Promise((resolve, reject) => {
        const req = indexedDB.open("spire-swarm", 5);
        req.onupgradeneeded = () => {
          for (const name of ["tier1", "experience", "final_panels", "controller_outbox"]) {
            if (!req.result.objectStoreNames.contains(name)) {
              const s = req.result.createObjectStore(name, { keyPath: "key" });
              s.createIndex("scope", "scope");
            }
          }
        };
        req.onsuccess = () => resolve(req.result);
        req.onerror = () => reject(req.error);
      });
      const scope = ${JSON.stringify([room, fixture.pin, engineVersion])};
      const enc = new TextEncoder();
      const sha = async (bytes) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)), b => b.toString(16).padStart(2, "0")).join("");
      const msgs = ${JSON.stringify([corruptManifest, corruptTraining])};
      const entries = await Promise.all(msgs.map(async (m) => {
        const bytes = enc.encode(JSON.stringify(m));
        return { key: [...scope, m.type, m.id ?? m.manifest_id, m.chunk_index ?? 0], scope, revision: m.revision, bytes, hash: await sha(bytes) };
      }));
      const tx = db.transaction(["tier1", "experience"], "readwrite");
      for (const e of entries) tx.objectStore("tier1").put(e);
      tx.objectStore("experience").put({
        key: [...scope, ${JSON.stringify(corruptDigest)}],
        scope,
        bytes: new Uint8Array(${JSON.stringify([...corruptBytes])}),
      });
      await new Promise((res, rej) => { tx.oncomplete = res; tx.onabort = () => rej(tx.error); });
      db.close();
    })()`, { browserContextId: corruptPeerCtx });
    await waitFor(async () => {
      const st = await runSpire(["experiments", "show", "corrupt-ckpt-series", "--state-dir", ctrlStateDir, "--json"]);
      return st.code === 0 ? st.json : null;
    }, "controller syncs corrupt checkpoint training report", 20_000);
    const resumeCorruptPath = join(workDir, "resume-corrupt-bytes.json");
    await writeJson(resumeCorruptPath, {
      launchMode: "resume", starting: corruptDigest, character: "ironclad", ascension: 0,
      rounds: 1, runsPerRound: 1, startSeed: 500, simulations: 1, evalRuns: 0,
    });
    const resumeCorruptRes = await runSpire(["experiments", "launch", "--config", resumeCorruptPath, "--request-id", "req-corrupt-bytes", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(resumeCorruptRes.code, 1);
    assert.equal(resumeCorruptRes.json?.error?.code, "CHECKPOINT_INVALID", `expected CHECKPOINT_INVALID, got ${JSON.stringify(resumeCorruptRes.json)}`);
    await devtools.close(corruptPeerTab).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: corruptPeerCtx }).catch(() => {});

    // --- Acceptance Check 3: Fault injection across journal, intent, outbox, broadcast, response + real restarts ---
    // 3a. Journal write failure
    await writeJson(faultFile, { stage: "journal_write_fail" });
    const jFail = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-journal", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(jFail.code, 1);
    assert.equal(jFail.json?.error?.code, "JOURNAL_FAILURE");

    // 3a-2. Interruption after durable intent persistence and before signing -> restart -> retry resolves to same seriesId!
    await writeJson(faultFile, { stage: "after_intent_before_sign" });
    const intentInterrupt = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-intent", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(intentInterrupt.code, 1);
    assert.equal(intentInterrupt.json?.error?.code, "LAUNCH_PENDING");
    const intentSeriesId = intentInterrupt.json?.error?.details?.seriesId;
    assert.ok(intentSeriesId);
    // While pending_intent is reserved, maxConcurrentSeries (1) blocks a different launch even across restart!
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    const restartAfterIntent = await runSpire(
      ["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"],
      { env: { SPIRE_TEST_FAULT_FILE: faultFile } },
    );
    assert.equal(restartAfterIntent.code, 0);
    const blockedByPending = await runSpire(["experiments", "launch", "--config", changedLaunchPath, "--request-id", "req-blocked-by-intent", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(blockedByPending.code, 1);
    assert.equal(blockedByPending.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(blockedByPending.json?.error?.details?.limit, "maxConcurrentSeries");

    // 3b. Continue req-fault-intent into after_outbox_before_apply -> restart -> reconciles exact signed bytes!
    await writeJson(faultFile, { stage: "after_outbox_before_apply" });
    const outboxInterrupt = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-intent", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(outboxInterrupt.code, 1);
    assert.equal(outboxInterrupt.json?.error?.code, "LAUNCH_PENDING");
    assert.equal(outboxInterrupt.json?.error?.details?.seriesId, intentSeriesId);
    const intendedSeries = intentSeriesId;
    const intendedManifest = `${intendedSeries}:1`;

    // Real process restart! On startup, controller reconciles the outbox record and applies/broadcasts exact signed bytes!
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    const restartAfterOutbox = await runSpire(
      ["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"],
      { env: { SPIRE_TEST_FAULT_FILE: faultFile } },
    );
    assert.equal(restartAfterOutbox.code, 0);

    // Retry with same request-id returns the exact same seriesId & manifestId as idempotent replay!
    const retryAfterOutbox = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-intent", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(retryAfterOutbox.code, 0, `retry failed: ${retryAfterOutbox.stdout}`);
    assert.equal(retryAfterOutbox.json?.launch?.seriesId, intendedSeries);
    assert.equal(retryAfterOutbox.json?.launch?.manifestId, intendedManifest);
    assert.equal(retryAfterOutbox.json?.launch?.idempotentReplay, true);

    // Verify replica peer (monitor dashboard) observed that exact signed manifest (same signature & timestamp)!
    const peerOutboxManifest = await waitFor(async () => {
      const s = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === intendedManifest)?.manifest ?? null;
    }, "peer sees exact reconciled manifest after outbox interruption", 20_000);
    assert.equal(peerOutboxManifest.signature, retryAfterOutbox.json.launch.signature);
    assert.equal(peerOutboxManifest.created_at, retryAfterOutbox.json.launch.signedAt);

    // 3b-2. Interruption after broadcast before CLI response -> retry returns exact same receipt without re-signing!
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    await writeJson(ctrlConfigPath, {
      mode: "controller",
      origin: service.origin,
      room,
      admin: fixture.pin,
      engineVersion,
      limits: { ...ctrlLimits, maxConcurrentSeries: 3 },
    });
    const restartForRespFault = await runSpire(
      ["swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json"],
      { env: { SPIRE_TEST_FAULT_FILE: faultFile } },
    );
    assert.equal(restartForRespFault.code, 0);
    await writeJson(faultFile, { stage: "after_broadcast_before_response" });
    const respInterrupt = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-response", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(respInterrupt.code, 1);
    assert.equal(respInterrupt.json?.error?.code, "INTERRUPTED_RESPONSE");
    const retryAfterResp = await runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-fault-response", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(retryAfterResp.code, 0, `retryAfterResp failed: ${retryAfterResp.stdout} ${retryAfterResp.stderr}`);
    assert.equal(retryAfterResp.json?.launch?.idempotentReplay, true);
    const peerRespManifest = await waitFor(async () => {
      const s = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === retryAfterResp.json.launch.manifestId)?.manifest ?? null;
    }, "peer sees exact manifest from interrupted response", 20_000);
    assert.equal(peerRespManifest.signature, retryAfterResp.json.launch.signature);
    assert.equal(peerRespManifest.created_at, retryAfterResp.json.launch.signedAt);

    // 3c. Concurrent admission for the last available slot (2 occupied out of maxConcurrentSeries=3, race 2 launches)
    const [raceA, raceB] = await Promise.all([
      runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-race-a", "--state-dir", ctrlStateDir, "--json"]),
      runSpire(["experiments", "launch", "--config", tinyLaunchPath, "--request-id", "req-race-b", "--state-dir", ctrlStateDir, "--json"]),
    ]);
    const wins = [raceA, raceB].filter((r) => r.code === 0);
    const losses = [raceA, raceB].filter((r) => r.code === 1);
    assert.equal(wins.length, 1, `expected exactly 1 winner in concurrent slot race, got A=${raceA.code} B=${raceB.code}`);
    assert.equal(losses.length, 1);
    assert.equal(losses[0].json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(losses[0].json?.error?.details?.limit, "maxConcurrentSeries");

    // Verify no final-panel evaluation manifests were published or reconciled by the controller!
    const monFinalCheck = await devtools.evaluate(monitorTab.sessionId, "swarmStatus()");
    assert.equal(
      monFinalCheck.experiments.some((e) => e.manifest.eval_panel === "final"),
      false,
      "controller must never publish or reconcile final panel manifests",
    );

    // 3d. Client disconnect mid-IPC does not stop daemon or trigger a second launch!
    const socketPath = join(ctrlStateDir, "run", "d.sock");
    await new Promise((resolve) => {
      const sock = createConnection({ path: socketPath });
      sock.once("connect", () => {
        sock.write(`${JSON.stringify({
          version: 1,
          action: "experiments.launch",
          params: { requestId: wins[0].json.launch.requestId, config: { launchMode: "fresh", initSeed: 777, rounds: 1, runsPerRound: 1, evalRuns: 1, simulations: 1 } },
        })}\n`);
        sock.destroy();
        resolve();
      });
      sock.once("error", () => resolve());
    });
    await delay(300);
    const statusAfterDisconnect = await runSpire(["swarm", "status", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(statusAfterDisconnect.code, 0);
    assert.equal(statusAfterDisconnect.json?.daemon?.state, "running");

    await devtools.close(monitorTab).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: dashCtx }).catch(() => {});
  });
} finally {
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await stopServer(service);
  await rm(workDir, { recursive: true, force: true });
}

console.log(JSON.stringify({ ok: true, suite: "controller_launch_test" }));
