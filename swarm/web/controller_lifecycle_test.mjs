import { otpControlVm } from "./otp_bridge.mjs";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { parseArgs } from "node:util";
import { inviteLifetimeMs, roomAdmission, signInvite } from "../signaling/invite.mjs";
import { attachRelay } from "../signaling/local.mjs";
import { roomName } from "../signaling/room.mjs";
import { waitFor, withChrome } from "./chrome.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import { encode, signAdmin } from "./protocol.mjs";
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

async function writeJson(path, obj, mode = 0o600) {
  await writeFile(path, `${JSON.stringify(obj, null, 2)}\n`, { mode });
  await chmod(path, mode);
}

const assets = await loadSwarmAssets(options["skip-build"]);
assets.set("/test-local-store.mjs", {
  raw: await readFile(new URL("./local_store.mjs", import.meta.url)),
  type: "text/javascript",
});
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const chromeArgs = options.chrome ? ["--chrome", options.chrome] : [];

const workDir = await mkdtemp(join(tmpdir(), "sp-ctrl-02c-"));
const room = "controller-02c";
const fixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: true });
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const service = await startPrivateServer(assets, fixture.pin);

const ctrlStateDir = join(workDir, "ctrl");
const obsStateDir = join(workDir, "obs");
const keyFile = join(workDir, "admin-key.json");
const inviteFile = join(workDir, "invite.token");
const ctrlConfigPath = join(workDir, "controller.json");
const obsConfigPath = join(workDir, "observer.json");
const faultFile = join(workDir, "fault.json");

try {
  await writeJson(keyFile, fixture.backup, 0o600);
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);

  // Limits: maxRounds=3, maxRunsPerRound=3, maxTotalRuns=5 ->
  // 1 round of (1 train + 1 eval) = 2 runs; +1 extend = 4 runs (<=5);
  // +2 extend would be 3 rounds x (1+1) = 6 runs (train alone=3 <= 5, but train+eval=6 > 5!).
  const ctrlLimits = {
    maxRounds: 3,
    maxRunsPerRound: 3,
    maxTotalRuns: 5,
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

  // Provision controller & start both controller and observer daemons.
  const prov = await runSpire([
    "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", keyFile,
    "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(prov.code, 0, `provision failed: ${prov.stdout} ${prov.stderr}`);

  const ctrlStart = await runSpire([
    "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ], { env: { SPIRE_TEST_FAULT_FILE: faultFile } });
  assert.equal(ctrlStart.code, 0, `controller start failed: ${ctrlStart.stdout} ${ctrlStart.stderr}`);

  const obsStart = await runSpire([
    "swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(obsStart.code, 0, `observer start failed: ${obsStart.stdout} ${obsStart.stderr}`);

  // 1. Observer rejects pause, resume, extend with OBSERVER_MODE.
  for (const args of [
    ["experiments", "pause", "any-series", "--request-id", "obs-p-1", "--state-dir", obsStateDir, "--json"],
    ["experiments", "resume", "any-series", "--request-id", "obs-r-1", "--state-dir", obsStateDir, "--json"],
    ["experiments", "extend", "any-series", "--rounds", "1", "--request-id", "obs-e-1", "--state-dir", obsStateDir, "--json"],
  ]) {
    const res = await runSpire(args);
    assert.equal(res.code, 1);
    assert.equal(res.json?.error?.code, "OBSERVER_MODE", `expected OBSERVER_MODE for ${args.join(" ")}`);
  }

  // 2. Controller rejects unauthorized series for pause, resume, extend.
  for (const args of [
    ["experiments", "pause", "unauth-series", "--request-id", "unauth-p-1", "--state-dir", ctrlStateDir, "--json"],
    ["experiments", "resume", "unauth-series", "--request-id", "unauth-r-1", "--state-dir", ctrlStateDir, "--json"],
    ["experiments", "extend", "unauth-series", "--rounds", "1", "--request-id", "unauth-e-1", "--state-dir", ctrlStateDir, "--json"],
  ]) {
    const res = await runSpire(args);
    assert.equal(res.code, 1);
    assert.equal(res.json?.error?.code, "UNAUTHORIZED_SERIES", `expected UNAUTHORIZED_SERIES for ${args.join(" ")}`);
  }

  // Launch a tiny 1-round series (evalRuns=1, startSeed=100, evalStartSeed=102 so extending to round 3 overlaps evalStartSeed=102!).
  // Round 1 train: 100..100, Round 2 train: 101..101 (disjoint from 102!), Round 3 train: 102..102 (overlaps evalStartSeed=102!).
  const launchPath = join(workDir, "launch-02c.json");
  await writeJson(launchPath, {
    launchMode: "fresh",
    initSeed: 777,
    label: "lifecycle-02c",
    character: "ironclad",
    ascension: 0,
    rounds: 1,
    runsPerRound: 1,
    startSeed: 100,
    simulations: 1,
    learningRate: 0.003,
    width: 8,
    layers: 1,
    heads: 2,
    evalRuns: 1,
    evalStartSeed: 102,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  });

  await withChrome(options.chrome, async (devtools) => {
    // Open verification-only dashboard monitor.
    const dashUrl = new URL("/control.html", service.origin);
    dashUrl.searchParams.set("room", room);
    dashUrl.searchParams.set("admin", fixture.pin);
    dashUrl.searchParams.set("invite", validInvite);
    const { browserContextId: dashCtx } = await devtools.call("Target.createBrowserContext");
    const dashTab = await devtools.open(dashUrl.href, undefined, { browserContextId: dashCtx });

    // Launch series via controller.
    const launched = await runSpire([
      "experiments", "launch", "--config", launchPath, "--request-id", "req-launch-02c",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(launched.code, 0, `launch failed: ${launched.stdout} ${launched.stderr}`);
    const seriesId = launched.json.launch.seriesId;
    const round1ManifestId = launched.json.launch.manifestId;
    assert.equal(launched.json.launch.remoteReceipt.confirmedByPeer, false);

    // Wait for verification-only dashboard to sync the launched manifest, then pause during rollout (before contributor starts!).
    await waitFor(async () => {
      const st = await runSpire(["swarm", "status", "--state-dir", ctrlStateDir, "--json"]);
      return (st.json?.connection?.readyPeerCount ?? 0) >= 1 ? st.json : null;
    }, "controller ready peer", 20_000);

    // Reconcile same-ID launch while peer is ready -> confirmedByPeer MUST still be false!
    const launchReplay = await runSpire([
      "experiments", "launch", "--config", launchPath, "--request-id", "req-launch-02c",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(launchReplay.code, 0);
    assert.equal(launchReplay.json.launch.idempotentReplay, true);
    assert.equal(launchReplay.json.launch.remoteReceipt.confirmedByPeer, false);

    // Wait on round 1 while no contributor is running -> short timeout returns WAIT_TIMEOUT.
    const waitTimeout = await runSpire([
      "rounds", "wait", seriesId, "1", "--timeout-ms", "500", "--stall-ms", "5000",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitTimeout.code, 1);
    assert.equal(waitTimeout.json?.error?.code, "WAIT_TIMEOUT");
    assert.equal(waitTimeout.json?.wait?.status, "timeout");

    // Wait with short stall threshold -> returns ROUND_STALLED.
    const waitStalled = await runSpire([
      "rounds", "wait", seriesId, "1", "--timeout-ms", "5000", "--stall-ms", "400",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitStalled.code, 1);
    assert.equal(waitStalled.json?.error?.code, "ROUND_STALLED");
    assert.equal(waitStalled.json?.wait?.status, "stalled");

    // Pause during rollout -> observe signed paused revision on controller and observer.
    const paused1 = await runSpire([
      "experiments", "pause", seriesId, "--request-id", "req-pause-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(paused1.code, 0, `pause failed: ${paused1.stdout} ${paused1.stderr}`);
    assert.equal(paused1.json.lifecycle.status, "paused");
    assert.equal(paused1.json.lifecycle.seriesHoldActive, true);
    assert.equal(paused1.json.lifecycle.targets[0].manifestId, round1ManifestId);
    assert.equal(paused1.json.lifecycle.targets[0].revision, 1);
    assert.equal(paused1.json.lifecycle.remoteReceipt.confirmedByPeer, false);
    assert.match(paused1.json.lifecycle.caveats.remoteWorkers, /previously leased/);

    // Request ID conflict on pause reuse with different seriesId.
    const pauseConflict = await runSpire([
      "experiments", "pause", "other-series", "--request-id", "req-pause-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(pauseConflict.code, 1);
    assert.equal(pauseConflict.json?.error?.code, "REQUEST_CONFLICT");

    // Wait on paused round via observer & dashboard -> verify signed revision on dashboard and ROUND_PAUSED on observer!
    await waitFor(async () => {
      const s = await devtools.evaluate(dashTab.sessionId, "swarmStatus()");
      const entry = s.experiments.find((e) => e.manifest.id === round1ManifestId);
      return entry?.lifecycle?.status === "paused" && entry?.lifecycle?.revision === 1 ? entry : null;
    }, "dashboard receives paused lifecycle revision", 20_000);

    await waitFor(async () => {
      const show = await runSpire(["experiments", "show", seriesId, "--state-dir", obsStateDir, "--json"]);
      return show.json?.rounds?.[0]?.train?.lifecycle?.status === "paused" ? show.json : null;
    }, "observer receives paused lifecycle revision", 20_000);

    const waitPaused = await runSpire([
      "rounds", "wait", seriesId, "1", "--timeout-ms", "5000",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitPaused.code, 1);
    assert.equal(waitPaused.json?.error?.code, "ROUND_PAUSED");
    assert.equal(waitPaused.json?.wait?.status, "paused");

    // Start a real compute contributor while paused -> verify NO chunks/training/eval advance while paused!
    const workerUrl = new URL("/control.html", service.origin);
    workerUrl.searchParams.set("mode", "worker");
    workerUrl.searchParams.set("workers", "1");
    workerUrl.searchParams.set("room", room);
    workerUrl.searchParams.set("admin", fixture.pin);
    workerUrl.searchParams.set("invite", validInvite);
    const { browserContextId: workerCtx } = await devtools.call("Target.createBrowserContext");
    const workerTab = await devtools.open(workerUrl.href, undefined, { browserContextId: workerCtx });

    await delay(2500);
    const showWhilePaused = await runSpire(["experiments", "show", seriesId, "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(showWhilePaused.json.rounds[0].train.chunksObserved, 0, "no chunks should run while paused");
    assert.equal(showWhilePaused.json.rounds[0].train.trainingReportPresent, false);
    assert.equal(showWhilePaused.json.rounds[0].evaluation.present, false);

    // Resume series -> verify exact revision 2, then wait for round 1 to complete (train + training report + eval)!
    const resumed1 = await runSpire([
      "experiments", "resume", seriesId, "--request-id", "req-resume-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(resumed1.code, 0, `resume failed: ${resumed1.stdout} ${resumed1.stderr}`);
    assert.equal(resumed1.json.lifecycle.status, "active");
    assert.equal(resumed1.json.lifecycle.seriesHoldActive, false);
    assert.equal(resumed1.json.lifecycle.targets[0].revision, 2);

    // Wait for round 1 completion via observer CLI (proving previously timed-out round completes cleanly!).
    const waitR1 = await runSpire([
      "rounds", "wait", seriesId, "1", "--timeout-ms", "120000", "--stall-ms", "90000",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitR1.code, 0, `round 1 wait failed: ${waitR1.stdout} ${waitR1.stderr}`);
    assert.equal(waitR1.json.wait.status, "completed");
    assert.equal(waitR1.json.wait.cachedOffline, false);
    assert.equal(waitR1.json.wait.progress.train.trainingReportPresent, true);
    assert.equal(waitR1.json.wait.progress.evaluation.status, "complete");

    // Verify controller also sees round 1 complete.
    const waitR1Ctrl = await runSpire([
      "rounds", "wait", seriesId, "1", "--timeout-ms", "30000",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(waitR1Ctrl.code, 0, `controller round 1 wait failed: ${waitR1Ctrl.stdout}`);

    // 3. Extension budget & seed overlap checks on completed series:
    // +2 rounds: total rounds = 3 (<= maxRounds 3), train alone = 3 (<= maxTotalRuns 5),
    // but train+eval = 3*(1+1) = 6 (> maxTotalRuns 5) -> MUST fail with BUDGET_EXCEEDED!
    const extOverBudget = await runSpire([
      "experiments", "extend", seriesId, "--rounds", "2", "--request-id", "req-ext-overbudget",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(extOverBudget.code, 1);
    assert.equal(extOverBudget.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(extOverBudget.json?.error?.details?.limit, "maxTotalRuns");

    // Inject fault `after_outbox_before_apply` on +1 extend -> leaves pending durable extension signed in outbox!
    await writeJson(faultFile, { stage: "after_outbox_before_apply" });
    const extPending = await runSpire([
      "experiments", "extend", seriesId, "--rounds", "1", "--request-id", "req-ext-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(extPending.code, 1);
    assert.equal(extPending.json?.error?.code, "EXTENSION_PENDING");

    // While extension is pending, a competing launch MUST be rejected (maxConcurrentSeries=1)!
    const competingLaunch = await runSpire([
      "experiments", "launch", "--config", launchPath, "--request-id", "req-compete-during-ext",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(competingLaunch.code, 1);
    assert.equal(competingLaunch.json?.error?.code, "BUDGET_EXCEEDED");
    assert.equal(competingLaunch.json?.error?.details?.limit, "maxConcurrentSeries");

    // Same-ID retry of extend after durable outbox write succeeds with exact signed bytes!
    const extRetry = await runSpire([
      "experiments", "extend", seriesId, "--rounds", "1", "--request-id", "req-ext-1",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(extRetry.code, 0, `extend retry failed: ${extRetry.stdout} ${extRetry.stderr}`);
    assert.equal(extRetry.json.extension.idempotentReplay, true);
    assert.equal(extRetry.json.extension.manifestId, `${seriesId}:2`);
    assert.equal(extRetry.json.extension.addedWorkload.rounds, 1);
    assert.equal(extRetry.json.extension.addedWorkload.totalRuns, 2);
    assert.equal(extRetry.json.extension.totalWorkload.rounds, 2);
    assert.equal(extRetry.json.extension.totalWorkload.totalRuns, 4);
    assert.equal(extRetry.json.extension.remoteReceipt.confirmedByPeer, false);

    // Wait for extended round 2 to complete!
    const waitR2 = await runSpire([
      "rounds", "wait", seriesId, "2", "--timeout-ms", "120000", "--stall-ms", "90000",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitR2.code, 0, `round 2 wait failed: ${waitR2.stdout} ${waitR2.stderr}`);
    assert.equal(waitR2.json.wait.status, "completed");

    // Verify checkpoint ancestry of round 2 matches round 1 trained model.
    const showAfterR2 = await runSpire(["experiments", "show", seriesId, "--state-dir", obsStateDir, "--json"]);
    assert.equal(showAfterR2.code, 0);
    const r1 = showAfterR2.json.rounds.find((r) => r.round === 1);
    const r2 = showAfterR2.json.rounds.find((r) => r.round === 2);
    assert.equal(r2.train.inputModelRevision, r1.train.trainedModelRevision, "round 2 must inherit round 1 trained checkpoint");

    // Wait for controller to also observe R2 complete.
    const waitR2Ctrl = await runSpire([
      "rounds", "wait", seriesId, "2", "--timeout-ms", "30000",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(waitR2Ctrl.code, 0);

    // Launch a 1-round no-eval series (evalRuns: 0) and verify rounds wait completes on training report alone!
    const noEvalLaunchPath = join(workDir, "launch-noeval.json");
    await writeJson(noEvalLaunchPath, {
      launchMode: "fresh",
      initSeed: 888,
      label: "noeval-02c",
      character: "ironclad",
      ascension: 0,
      rounds: 1,
      runsPerRound: 1,
      startSeed: 300,
      simulations: 1,
      learningRate: 0.003,
      width: 8,
      layers: 1,
      heads: 2,
      evalRuns: 0,
      evalStartSeed: 0,
      strategicReplayRounds: 1,
      tacticalReplayRounds: 3,
    });
    const noEvalLaunched = await runSpire([
      "experiments", "launch", "--config", noEvalLaunchPath, "--request-id", "req-launch-noeval",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(noEvalLaunched.code, 0, `no-eval launch failed: ${noEvalLaunched.stdout}`);
    const noEvalSeriesId = noEvalLaunched.json.launch.seriesId;
    const waitNoEval = await runSpire([
      "rounds", "wait", noEvalSeriesId, "1", "--timeout-ms", "90000", "--stall-ms", "60000",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(waitNoEval.code, 0, `no-eval wait failed: ${waitNoEval.stdout}`);
    assert.equal(waitNoEval.json.wait.status, "completed");
    assert.equal(waitNoEval.json.wait.progress.evaluation.scheduled, false);
    assert.equal(waitNoEval.json.wait.progress.evaluation.status, "not_scheduled");

    // 4. Test disconnected wait when observer daemon is stopped!
    await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
    const waitDisc = await runSpire([
      "rounds", "wait", seriesId, "2", "--timeout-ms", "2000",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitDisc.code, 1);
    assert.equal(waitDisc.json?.error?.code, "DISCONNECTED");
    assert.equal(waitDisc.json?.wait?.status, "disconnected");
    assert.equal(waitDisc.json?.wait?.interveningDisconnect, true);

    // Restart observer daemon for split lifecycle recovery verification.
    const obsRestart = await runSpire([
      "swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json",
    ]);
    assert.equal(obsRestart.code, 0, `observer restart failed: ${obsRestart.stdout} ${obsRestart.stderr}`);

    // 4b. Split multi-manifest pause/resume interrupted after one durable revision,
    // real controller restart, same-ID retry, paused training-to-eval/next-round boundary,
    // and restoring a pending reissue_chunks obligation on resume.
    const splitLaunchPath = join(workDir, "launch-split.json");
    await writeJson(splitLaunchPath, {
      launchMode: "fresh",
      initSeed: 999,
      label: "split-lifecycle-02c",
      character: "ironclad",
      ascension: 0,
      rounds: 2,
      runsPerRound: 1,
      startSeed: 400,
      simulations: 1,
      learningRate: 0.003,
      width: 8,
      layers: 1,
      heads: 2,
      evalRuns: 1,
      evalStartSeed: 410,
      strategicReplayRounds: 1,
      tacticalReplayRounds: 3,
    });

    const splitLaunched = await runSpire([
      "experiments", "launch", "--config", splitLaunchPath, "--request-id", "req-launch-split",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(splitLaunched.code, 0, `split launch failed: ${splitLaunched.stdout} ${splitLaunched.stderr}`);
    const splitSeriesId = splitLaunched.json.launch.seriesId;
    const splitEval1Id = `${splitSeriesId}:1:eval`;
    const splitTrain2Id = `${splitSeriesId}:2`;

    // Wait for controller to finish R1 training and publish both R1 eval and R2 train manifests,
    // then close the worker so split:2 remains incomplete while we exercise split pause/resume.
    await waitFor(async () => {
      const show = await runSpire(["experiments", "show", splitSeriesId, "--state-dir", ctrlStateDir, "--json"]);
      const r1 = show.json?.rounds?.find((r) => r.round === 1);
      const r2 = show.json?.rounds?.find((r) => r.round === 2);
      return r1?.train?.trainingReportPresent && r1?.evaluation?.present && r2?.train?.present ? show.json : null;
    }, "split series R1 eval and R2 train manifests published", 60_000);
    await devtools.close(workerTab).catch(() => {});

    // Sync a signed active lifecycle revision with pending reissue_chunks: [0] on split:1:eval
    // so both split:1:eval (rev 1, reissuing [0]) and split:2 (rev 0) are eligible pause targets.
    const splitEval1Manifest = await waitFor(async () => {
      const s = await devtools.evaluate(dashTab.sessionId, "swarmStatus()");
      return s.experiments.find((e) => e.manifest.id === splitEval1Id)?.manifest ?? null;
    }, "dashboard observes split:1:eval manifest", 20_000);
    const reissueLifecycle = await signAdmin(otpControlVm, "lifecycle", {
      manifest_id: splitEval1Id,
      status: "active",
      revision: 1,
      reissue_chunks: [0],
    }, room, fixture.keys.privateKey);
    const { browserContextId: seedCtx } = await devtools.call("Target.createBrowserContext");
    const seedUrl = new URL("/control.html", service.origin);
    seedUrl.searchParams.set("room", room);
    seedUrl.searchParams.set("admin", fixture.pin);
    seedUrl.searchParams.set("invite", validInvite);
    const seedTab = await devtools.open(seedUrl.href, `(async () => {
      const { LocalStore } = await import("/test-local-store.mjs");
      const store = new LocalStore(${JSON.stringify({ room, publicHex: fixture.pin, engineVersion })});
      await store.persist(${JSON.stringify([splitEval1Manifest, reissueLifecycle])});
    })()`, { browserContextId: seedCtx });
    await waitFor(async () => {
      const show = await runSpire(["experiments", "show", splitSeriesId, "--state-dir", ctrlStateDir, "--json"]);
      const r1 = show.json?.rounds?.find((r) => r.round === 1);
      return r1?.evaluation?.lifecycle?.revision === 1 &&
        Array.isArray(r1?.evaluation?.lifecycle?.reissue_chunks) &&
        r1.evaluation.lifecycle.reissue_chunks[0] === 0
        ? show.json
        : null;
    }, "controller observes pending reissue_chunks on split:1:eval", 30_000);
    await devtools.close(seedTab).catch(() => {});
    await devtools.call("Target.disposeBrowserContext", { browserContextId: seedCtx }).catch(() => {});

    // Interrupt multi-manifest pause after Target 0 (split:1:eval) is durable and before Target 1 (split:2) signs.
    await writeJson(faultFile, { stage: "after_first_lifecycle_before_second_sign" });
    const splitPausePartial = await runSpire([
      "experiments", "pause", splitSeriesId, "--request-id", "req-split-pause",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(splitPausePartial.code, 1);
    assert.equal(splitPausePartial.json?.error?.code, "STORAGE_FAILURE", `got ${splitPausePartial.stdout}`);
    assert.equal(splitPausePartial.json?.error?.details?.durableLocal, true);
    const partialPauseTargets = splitPausePartial.json.error.details.targets;
    const firstPauseTarget = partialPauseTargets.find((t) => t.manifestId === splitEval1Id);
    assert.ok(firstPauseTarget?.durableLocal, "first pause target must be durable locally");
    assert.equal(firstPauseTarget.revision, 2);
    assert.ok(firstPauseTarget.signature, "first pause target must record exact signature");
    const firstPauseSig = firstPauseTarget.signature;

    // Verify durable series hold and partial request persisted in controller-state.json before restart.
    const journalBeforePauseRestart = JSON.parse(await readFile(join(ctrlStateDir, "controller-state.json"), "utf8"));
    assert.ok(journalBeforePauseRestart.pausedSeries[splitSeriesId], "series hold must be durable on partial pause");
    assert.deepEqual(journalBeforePauseRestart.pausedSeries[splitSeriesId].reissueObligations[splitEval1Id], [0]);
    assert.equal(journalBeforePauseRestart.requests["req-split-pause"].state, "partial");

    // Real controller restart while split pause is partial!
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    const ctrlAfterPauseRestart = await runSpire([
      "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
    ], { env: { SPIRE_TEST_FAULT_FILE: faultFile } });
    assert.equal(ctrlAfterPauseRestart.code, 0, `ctrl restart after partial pause failed: ${ctrlAfterPauseRestart.stdout}`);
    assert.ok(
      ctrlAfterPauseRestart.json.controller.pausedSeries.includes(splitSeriesId),
      "series hold must persist across controller restart",
    );

    // Same-ID retry after restart finishes Target 1 without re-signing Target 0!
    const splitPauseRetry = await runSpire([
      "experiments", "pause", splitSeriesId, "--request-id", "req-split-pause",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(splitPauseRetry.code, 0, `split pause retry failed: ${splitPauseRetry.stdout} ${splitPauseRetry.stderr}`);
    assert.equal(splitPauseRetry.json.lifecycle.idempotentReplay, true);
    assert.equal(splitPauseRetry.json.lifecycle.seriesHoldActive, true);
    const retryPauseEval = splitPauseRetry.json.lifecycle.targets.find((t) => t.manifestId === splitEval1Id);
    const retryPauseTrain2 = splitPauseRetry.json.lifecycle.targets.find((t) => t.manifestId === splitTrain2Id);
    assert.equal(retryPauseEval.revision, 2);
    assert.equal(retryPauseEval.reusedOutbox, true, "first pause revision must reuse exact outbox bytes");
    assert.equal(retryPauseEval.signature, firstPauseSig, "first pause revision signature must not change");
    assert.equal(retryPauseTrain2.revision, 1);
    assert.equal(retryPauseTrain2.durableLocal, true);

    // Verify observer sees paused status and waiting on paused round creates zero extra work.
    await waitFor(async () => {
      const show = await runSpire(["experiments", "show", splitSeriesId, "--state-dir", obsStateDir, "--json"]);
      const r2 = show.json?.rounds?.find((r) => r.round === 2);
      return r2?.train?.lifecycle?.status === "paused" && r2?.train?.lifecycle?.revision === 1 ? show.json : null;
    }, "observer receives paused R2 revision", 20_000);
    const waitSplitPaused = await runSpire([
      "rounds", "wait", splitSeriesId, "2", "--timeout-ms", "500",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(waitSplitPaused.code, 1);
    assert.equal(waitSplitPaused.json?.error?.code, "ROUND_PAUSED");

    // Start a worker briefly while paused and verify paused boundary prevents training report / R2 eval / extra work.
    const pausedWorkerTab = await devtools.open(workerUrl.href, undefined, { browserContextId: workerCtx });
    await delay(2000);
    const showSplitWhilePaused = await runSpire(["experiments", "show", splitSeriesId, "--state-dir", ctrlStateDir, "--json"]);
    const splitR2WhilePaused = showSplitWhilePaused.json.rounds.find((r) => r.round === 2);
    assert.equal(splitR2WhilePaused.train.trainingReportPresent, false, "no training report while paused");
    assert.equal(splitR2WhilePaused.evaluation.present, false, "no R2 eval manifest while paused");
    assert.equal(splitR2WhilePaused.train.lifecycle.revision, 1, "observing pause must not create extra revisions");
    await devtools.close(pausedWorkerTab).catch(() => {});

    // Interrupt multi-manifest resume after Target 0 (split:1:eval) is durable and before Target 1 (split:2) signs.
    await writeJson(faultFile, { stage: "after_first_lifecycle_before_second_sign" });
    const splitResumePartial = await runSpire([
      "experiments", "resume", splitSeriesId, "--request-id", "req-split-resume",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(splitResumePartial.code, 1);
    assert.equal(splitResumePartial.json?.error?.code, "STORAGE_FAILURE", `got ${splitResumePartial.stdout}`);
    assert.equal(splitResumePartial.json?.error?.details?.durableLocal, true);
    const firstResumeTarget = splitResumePartial.json.error.details.targets.find((t) => t.manifestId === splitEval1Id);
    assert.ok(firstResumeTarget?.durableLocal, "first resume target must be durable locally");
    assert.equal(firstResumeTarget.revision, 3);
    assert.deepEqual(firstResumeTarget.reissueChunks, [0], "first resume target must restore pending reissue_chunks");
    const firstResumeSig = firstResumeTarget.signature;
    assert.ok(firstResumeSig);

    // Series hold MUST remain active across restart until all resume targets are applied.
    await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
    const ctrlAfterResumeRestart = await runSpire([
      "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
    ], { env: { SPIRE_TEST_FAULT_FILE: faultFile } });
    assert.equal(ctrlAfterResumeRestart.code, 0, `ctrl restart after partial resume failed: ${ctrlAfterResumeRestart.stdout}`);
    assert.ok(
      ctrlAfterResumeRestart.json.controller.pausedSeries.includes(splitSeriesId),
      "series hold must remain active across restart while resume is partial",
    );

    // Same-ID retry finishes resume without re-signing Target 0, clears series hold, and preserves reissue_chunks: [0]!
    const splitResumeRetry = await runSpire([
      "experiments", "resume", splitSeriesId, "--request-id", "req-split-resume",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(splitResumeRetry.code, 0, `split resume retry failed: ${splitResumeRetry.stdout} ${splitResumeRetry.stderr}`);
    assert.equal(splitResumeRetry.json.lifecycle.idempotentReplay, true);
    assert.equal(splitResumeRetry.json.lifecycle.seriesHoldActive, false);
    const retryResumeEval = splitResumeRetry.json.lifecycle.targets.find((t) => t.manifestId === splitEval1Id);
    const retryResumeTrain2 = splitResumeRetry.json.lifecycle.targets.find((t) => t.manifestId === splitTrain2Id);
    assert.equal(retryResumeEval.revision, 3);
    assert.equal(retryResumeEval.reusedOutbox, true, "first resume revision must reuse exact outbox bytes");
    assert.equal(retryResumeEval.signature, firstResumeSig, "first resume revision signature must not change");
    assert.deepEqual(retryResumeEval.reissueChunks, [0], "resumed eval manifest must restore reissue_chunks: [0]");
    assert.equal(retryResumeTrain2.revision, 2);
    assert.equal(retryResumeTrain2.durableLocal, true);

    // Verify observer sees restored reissue_chunks: [0] on split:1:eval rev 3 and active split:2 rev 2.
    await waitFor(async () => {
      const show = await runSpire(["experiments", "show", splitSeriesId, "--state-dir", obsStateDir, "--json"]);
      const r1 = show.json?.rounds?.find((r) => r.round === 1);
      const r2 = show.json?.rounds?.find((r) => r.round === 2);
      return r1?.evaluation?.lifecycle?.status === "active" &&
        r1?.evaluation?.lifecycle?.revision === 3 &&
        Array.isArray(r1?.evaluation?.lifecycle?.reissue_chunks) &&
        r1.evaluation.lifecycle.reissue_chunks[0] === 0 &&
        r2?.train?.lifecycle?.status === "active" &&
        r2?.train?.lifecycle?.revision === 2
        ? show.json
        : null;
    }, "observer receives resumed revisions with restored reissue_chunks", 20_000);

    // Re-open worker and verify resumed split series completes both reissued R1 eval and R2 cleanly!
    const finalWorkerTab = await devtools.open(workerUrl.href, undefined, { browserContextId: workerCtx });
    const waitSplitR1 = await runSpire([
      "rounds", "wait", splitSeriesId, "1", "--timeout-ms", "120000", "--stall-ms", "90000",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(waitSplitR1.code, 0, `split R1 wait failed: ${waitSplitR1.stdout} ${waitSplitR1.stderr}`);
    assert.equal(waitSplitR1.json.wait.status, "completed");
    const waitSplitR2 = await runSpire([
      "rounds", "wait", splitSeriesId, "2", "--timeout-ms", "120000", "--stall-ms", "90000",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(waitSplitR2.code, 0, `split R2 wait failed: ${waitSplitR2.stdout} ${waitSplitR2.stderr}`);
    assert.equal(waitSplitR2.json.wait.status, "completed");

    await devtools.close(finalWorkerTab).catch(() => {});
    await devtools.close(dashTab).catch(() => {});
  });

  // 5. Restart controller with higher maxTotalRuns (6) to verify invalid seed range on extending series1 to R3
  // (R3 start_seed=102 overlaps evalStartSeed=102 -> INVALID_SEED_RANGE) and preserve authorizedSeries.
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);

  const ctrlJournal = JSON.parse(await readFile(join(ctrlStateDir, "controller-state.json"), "utf8"));
  assert.equal(ctrlJournal.authorizedSeries.length, 3);
  assert.deepEqual(Object.keys(ctrlJournal.pausedSeries), []);

  await writeJson(ctrlConfigPath, {
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: { ...ctrlLimits, maxTotalRuns: 6 },
  });
  const ctrlRestart = await runSpire([
    "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(ctrlRestart.code, 0, `controller restart failed: ${ctrlRestart.stdout} ${ctrlRestart.stderr}`);
  assert.equal(ctrlRestart.json.controller.authorizedSeries.length, 3);

  // Find the 2-round series (evalStartSeed=102) and verify +1 extend fails with INVALID_SEED_RANGE.
  const listRes = await runSpire(["experiments", "list", "--state-dir", ctrlStateDir, "--json"]);
  const evalSeries = listRes.json.series.find((s) => s.label === "lifecycle-02c");
  assert.ok(evalSeries);
  const badSeedExt = await runSpire([
    "experiments", "extend", evalSeries.seriesId, "--rounds", "1", "--request-id", "req-ext-bad-seed",
    "--state-dir", ctrlStateDir, "--json",
  ]);
  assert.equal(badSeedExt.code, 1);
  assert.equal(badSeedExt.json?.error?.code, "INVALID_SEED_RANGE", `expected INVALID_SEED_RANGE, got ${badSeedExt.stdout}`);

  // Verify completed round 2 is answered with cached_offline when relay is stopped!
  await stopServer(service);
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]);
  const ctrlOfflineStart = await runSpire([
    "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(ctrlOfflineStart.code, 0, `offline controller start failed: ${ctrlOfflineStart.stdout}`);
  const waitOffline = await runSpire([
    "rounds", "wait", evalSeries.seriesId, "2", "--timeout-ms", "5000",
    "--state-dir", ctrlStateDir, "--json",
  ]);
  assert.equal(waitOffline.code, 0, `offline completed wait failed: ${waitOffline.stdout}`);
  assert.equal(waitOffline.json.wait.status, "completed");
  assert.equal(waitOffline.json.wait.cachedOffline, true);
  assert.equal(waitOffline.json.wait.offlineLabel, "cached_offline");

  console.log("PASS: controller lifecycle, extension, and round wait acceptance suite verified.");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await stopServer(service).catch(() => {});
  await rm(workDir, { recursive: true, force: true });
}
