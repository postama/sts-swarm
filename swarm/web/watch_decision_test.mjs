import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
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
      let json = null;
      try { json = JSON.parse(stdout.trim()); } catch {}
      resolve({ code, stdout, stderr, json });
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

// Deterministic test consumer: polls pending actionable events and submits one decision per event.
async function runDeterministicConsumer({ stateDir, watchId, action, summary, configPath = null, consumerId = "det-consumer" }) {
  const listRes = await runSpire([
    "events", "list", "--watch-id", watchId, "--actionable-only", "--pending-only",
    "--state-dir", stateDir, "--json",
  ]);
  assert.equal(listRes.code, 0, listRes.stderr || listRes.stdout);
  const results = [];
  for (const ev of listRes.json.events) {
    const args = [
      "events", "decide", ev.eventId,
      "--watch-id", watchId,
      "--action", action,
      "--summary", summary,
      "--consumer-id", consumerId,
      "--state-dir", stateDir, "--json",
    ];
    if (configPath) args.push("--config", configPath);
    results.push(await runSpire(args));
  }
  return { pendingCount: listRes.json.events.length, results };
}

const assets = await loadSwarmAssets(options["skip-build"]);
const { engine_version: engineVersion } = JSON.parse(assets.get("/engine-version.json").raw.toString("utf8"));
const chromeArgs = options.chrome ? ["--chrome", options.chrome] : [];

const workDir = await mkdtemp(join(tmpdir(), "sp-watch-e2e-"));
const room = "watch-e2e";
const fixture = await buildSignedFixture(room, engineVersion, { includeTrainResults: false });
const validInvite = await signInvite({ room, exp: Date.now() + inviteLifetimeMs }, fixture.keys.privateKey);
const service = await startPrivateServer(assets, fixture.pin);

const ctrlStateDir = join(workDir, "ctrl");
const obsStateDir = join(workDir, "obs");
const keyFile = join(workDir, "admin-key.json");
const inviteFile = join(workDir, "invite.token");
const ctrlConfigPath = join(workDir, "controller.json");
const obsConfigPath = join(workDir, "observer.json");
const launch1Path = join(workDir, "launch1.json");
const followupPath = join(workDir, "followup.json");
const overBudgetPath = join(workDir, "overbudget.json");
const followUpBudgetPath = join(workDir, "followup-budget.json");
const faultFile = join(workDir, "fault.json");

try {
  await writeJson(keyFile, fixture.backup, 0o600);
  await writeFile(inviteFile, `${validInvite}\n`, { mode: 0o600 });
  await chmod(inviteFile, 0o600);

  await writeJson(ctrlConfigPath, {
    mode: "controller",
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    limits: {
      maxRounds: 2,
      maxRunsPerRound: 2,
      maxTotalRuns: 4,
      maxSimulations: 2,
      maxConcurrentSeries: 2,
    },
  });
  await writeJson(obsConfigPath, {
    origin: service.origin,
    room,
    admin: fixture.pin,
    engineVersion,
    inviteFile,
  });

  await writeJson(launch1Path, {
    launchMode: "fresh",
    initSeed: 101,
    label: "watch-s1",
    character: "ironclad",
    ascension: 0,
    rounds: 1,
    runsPerRound: 1,
    startSeed: 100,
    simulations: 1,
    learningRate: 0.003,
    width: 16,
    layers: 1,
    heads: 2,
    evalRuns: 0,
    evalStartSeed: 0,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  });
  await writeJson(followupPath, {
    launchMode: "fresh",
    initSeed: 202,
    label: "watch-followup",
    character: "ironclad",
    ascension: 0,
    rounds: 1,
    runsPerRound: 1,
    startSeed: 300,
    simulations: 1,
    learningRate: 0.003,
    width: 16,
    layers: 1,
    heads: 2,
    evalRuns: 0,
    evalStartSeed: 0,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  });
  await writeJson(overBudgetPath, {
    launchMode: "fresh",
    initSeed: 303,
    label: "watch-overbudget",
    character: "ironclad",
    ascension: 0,
    rounds: 5, // exceeds maxRounds=2
    runsPerRound: 1,
    startSeed: 500,
    simulations: 1,
    learningRate: 0.003,
    width: 16,
    layers: 1,
    heads: 2,
    evalRuns: 0,
    evalStartSeed: 0,
    strategicReplayRounds: 1,
    tacticalReplayRounds: 3,
  });
  await writeJson(followUpBudgetPath, {
    maxRounds: 1,
    maxRunsPerRound: 1,
    maxTotalRuns: 1,
    maxSimulations: 1,
  });

  const prov = await runSpire([
    "swarm", "provision-controller", "--config", ctrlConfigPath, "--key-file", keyFile,
    "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(prov.code, 0, prov.stderr || prov.stdout);

  const ctrlStart = await runSpire([
    "swarm", "start", "--config", ctrlConfigPath, "--state-dir", ctrlStateDir, ...chromeArgs, "--json",
  ], { env: { SPIRE_TEST_FAULT_FILE: faultFile } });
  assert.equal(ctrlStart.code, 0, ctrlStart.stderr || ctrlStart.stdout);

  const obsStart = await runSpire([
    "swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(obsStart.code, 0, obsStart.stderr || obsStart.stdout);

  await waitFor(async () => {
    const st = await runSpire(["swarm", "status", "--state-dir", obsStateDir, "--json"]);
    return (st.json?.connection?.readyPeerCount ?? 0) >= 1 ? st.json : null;
  }, "observer connects to controller", 25_000);

  // Launch tiny 1-round series (no contributor yet so round 1 stays pending)
  const launched1 = await runSpire([
    "experiments", "launch", "--config", launch1Path, "--request-id", "watch-seed-launch-1",
    "--state-dir", ctrlStateDir, "--json",
  ]);
  assert.equal(launched1.code, 0, launched1.stderr || launched1.stdout);
  const series1 = launched1.json.launch.seriesId;

  // 1. Create daemon-owned interactive watch on observer, close client, restart observer while round is pending!
  const watchCreated = await runSpire([
    "watches", "create", series1, "1",
    "--watch-id", "watch-restart-1",
    "--poll-interval-ms", "250",
    "--timeout-ms", "120000",
    "--stall-ms", "60000",
    "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(watchCreated.code, 0, watchCreated.stderr || watchCreated.stdout);
  const originalDeadline = watchCreated.json.watch.deadlineAt;

  // Also create a short-stall watch on observer while no contributor is running -> verify round_stalled event without loop
  const stallWatch = await runSpire([
    "watches", "create", series1, "1",
    "--watch-id", "watch-stall-1",
    "--poll-interval-ms", "250",
    "--timeout-ms", "20000",
    "--stall-ms", "600",
    "--state-dir", obsStateDir, "--json",
  ]);
  assert.equal(stallWatch.code, 0, stallWatch.stderr || stallWatch.stdout);

  await waitFor(async () => {
    const evs = await runSpire(["events", "list", "--watch-id", "watch-stall-1", "--kind", "round_stalled", "--state-dir", obsStateDir, "--json"]);
    return evs.json?.events?.length === 1 ? evs.json.events[0] : null;
  }, "stall watch emits round_stalled event", 15_000);

  // Trigger over-budget launch twice with same requestId -> one durable budget_rejected event without loop
  const over1 = await runSpire(["experiments", "launch", "--config", overBudgetPath, "--request-id", "req-budget-watch-1", "--state-dir", ctrlStateDir, "--json"]);
  const over2 = await runSpire(["experiments", "launch", "--config", overBudgetPath, "--request-id", "req-budget-watch-1", "--state-dir", ctrlStateDir, "--json"]);
  assert.equal(over1.code, 1);
  assert.equal(over1.json.error.code, "BUDGET_EXCEEDED");
  assert.equal(over2.code, 1);
  const budgetEvs = await runSpire(["events", "list", "--kind", "budget_rejected", "--state-dir", ctrlStateDir, "--json"]);
  assert.equal(budgetEvs.code, 0);
  assert.equal(budgetEvs.json.total, 1, "repeated over-budget request must deduplicate to one durable event");
  assert.equal(budgetEvs.json.events[0].requestRef.requestId, "req-budget-watch-1");

  // Restart observer daemon while watch-restart-1 is pending!
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
  const obsRestart1 = await runSpire([
    "swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json",
  ]);
  assert.equal(obsRestart1.code, 0, obsRestart1.stderr || obsRestart1.stdout);

  const watchAfterRestart = await runSpire(["watches", "show", "watch-restart-1", "--state-dir", obsStateDir, "--json"]);
  assert.equal(watchAfterRestart.code, 0);
  assert.equal(watchAfterRestart.json.watch.status, "active");
  assert.equal(watchAfterRestart.json.watch.deadlineAt, originalDeadline, "restart must preserve original deadline");

  // Also create an explicit unattended opt-in watch on the controller for the same pending round!
  const unattendedWatch = await runSpire([
    "watches", "create", series1, "1",
    "--watch-id", "watch-unattended-1",
    "--poll-interval-ms", "250",
    "--timeout-ms", "120000",
    "--stall-ms", "60000",
    "--mode", "unattended",
    "--unattended-opt-in",
    "--budget-file", followUpBudgetPath,
    "--state-dir", ctrlStateDir, "--json",
  ]);
  assert.equal(unattendedWatch.code, 0, unattendedWatch.stderr || unattendedWatch.stdout);

  // Also create a short-deadline unattended watch that expires BEFORE round 1 completes -> must emit watch_timeout and never authorize a follow-up launch!
  const expiredUnattendedWatch = await runSpire([
    "watches", "create", series1, "1",
    "--watch-id", "watch-unattended-expired",
    "--poll-interval-ms", "250",
    "--timeout-ms", "1000",
    "--stall-ms", "60000",
    "--mode", "unattended",
    "--unattended-opt-in",
    "--budget-file", followUpBudgetPath,
    "--state-dir", ctrlStateDir, "--json",
  ]);
  assert.equal(expiredUnattendedWatch.code, 0, expiredUnattendedWatch.stderr || expiredUnattendedWatch.stdout);

  const expiredUnattendedEv = await waitFor(async () => {
    const evs = await runSpire(["events", "list", "--watch-id", "watch-unattended-expired", "--kind", "watch_timeout", "--state-dir", ctrlStateDir, "--json"]);
    return evs.json?.events?.length === 1 ? evs.json.events[0] : null;
  }, "expired unattended watch emits watch_timeout before round completion", 10_000);
  assert.equal(expiredUnattendedEv.kind, "watch_timeout");
  assert.equal(expiredUnattendedEv.observation?.progress?.complete ?? false, false);

  // Boot a headless contributor so round 1 completes!
  await withChrome(options.chrome, async (devtools) => {
    const contribUrl = new URL("/control.html", service.origin);
    contribUrl.searchParams.set("mode", "worker");
    contribUrl.searchParams.set("room", room);
    contribUrl.searchParams.set("admin", fixture.pin);
    contribUrl.searchParams.set("invite", validInvite);
    contribUrl.searchParams.set("workers", "1");
    const { browserContextId } = await devtools.call("Target.createBrowserContext");
    const contribTab = await devtools.open(contribUrl.href, undefined, { browserContextId });

    // Wait for interactive watch on observer to observe completion
    const completedEv = await waitFor(async () => {
      const evs = await runSpire(["events", "list", "--watch-id", "watch-restart-1", "--kind", "round_completed", "--state-dir", obsStateDir, "--json"]);
      return evs.json?.events?.length === 1 ? evs.json.events[0] : null;
    }, "observer watch emits round_completed after restart", 60_000);
    assert.equal(completedEv.status, "pending");

    // Run deterministic consumer in interactive mode -> one durable decision, publishes NOTHING
    const beforeCtrlState = JSON.parse(await readFile(join(ctrlStateDir, "controller-state.json"), "utf8"));
    const c1 = await runDeterministicConsumer({
      stateDir: obsStateDir,
      watchId: "watch-restart-1",
      action: "recommend",
      summary: "Round 1 completed cleanly; recommend testing LR 0.002 next.",
    });
    assert.equal(c1.pendingCount, 1);
    assert.equal(c1.results[0].code, 0);
    assert.equal(c1.results[0].json.decision.executionState, "recorded");

    // Retry consumption -> 0 pending events; direct replay is idempotent; conflicting decision fails
    const c2 = await runDeterministicConsumer({
      stateDir: obsStateDir,
      watchId: "watch-restart-1",
      action: "recommend",
      summary: "Round 1 completed cleanly; recommend testing LR 0.002 next.",
    });
    assert.equal(c2.pendingCount, 0);

    const directReplay = await runSpire([
      "events", "decide", completedEv.eventId,
      "--watch-id", "watch-restart-1",
      "--action", "recommend",
      "--summary", "Round 1 completed cleanly; recommend testing LR 0.002 next.",
      "--consumer-id", "det-consumer",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(directReplay.code, 0);
    assert.equal(directReplay.json.idempotentReplay, true);

    const conflictDec = await runSpire([
      "events", "decide", completedEv.eventId,
      "--watch-id", "watch-restart-1",
      "--action", "dismiss",
      "--summary", "Conflicting second decision",
      "--state-dir", obsStateDir, "--json",
    ]);
    assert.equal(conflictDec.code, 1);
    assert.equal(conflictDec.json.error.code, "DECISION_EXISTS");

    // Restart observer AGAIN and confirm durable event + decision persist without duplicates
    await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]);
    const obsRestart2 = await runSpire([
      "swarm", "start", "--config", obsConfigPath, "--state-dir", obsStateDir, ...chromeArgs, "--json",
    ]);
    assert.equal(obsRestart2.code, 0);
    const evsAfterRestart2 = await runSpire(["events", "list", "--watch-id", "watch-restart-1", "--state-dir", obsStateDir, "--json"]);
    assert.equal(evsAfterRestart2.json.total, 1);
    assert.equal(evsAfterRestart2.json.events[0].status, "decided");
    assert.equal(evsAfterRestart2.json.events[0].decision.action, "recommend");

    // Verify interactive mode published nothing to controller
    const afterInteractiveCtrlState = JSON.parse(await readFile(join(ctrlStateDir, "controller-state.json"), "utf8"));
    assert.deepEqual(afterInteractiveCtrlState.authorizedSeries, beforeCtrlState.authorizedSeries);

    // 2. Unattended follow-up with lost launch receipt -> uncertain state -> retry via same derived requestId -> ONE follow-up series!
    const ctrlCompletedEv = await waitFor(async () => {
      const evs = await runSpire(["events", "list", "--watch-id", "watch-unattended-1", "--kind", "round_completed", "--state-dir", ctrlStateDir, "--json"]);
      return evs.json?.events?.length === 1 ? evs.json.events[0] : null;
    }, "controller unattended watch emits round_completed", 30_000);

    // Inject lost launch receipt fault (after broadcast, before response)
    await writeJson(faultFile, { stage: "after_broadcast_before_response" });

    const lostReceipt = await runSpire([
      "events", "decide", ctrlCompletedEv.eventId,
      "--watch-id", "watch-unattended-1",
      "--action", "launch",
      "--summary", "Auto-launch bounded follow-up after round 1 completion.",
      "--config", followupPath,
      "--consumer-id", "det-unattended",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(lostReceipt.code, 1);
    assert.equal(lostReceipt.json.error.code, "DECISION_EXECUTION_UNCERTAIN");
    const derivedReqId = lostReceipt.json.error.details.launchRequestId;
    assert.match(derivedReqId, /^followup-[0-9a-f]{24}$/);

    // Verify uncertain state is durably exposed for review
    const uncertainView = await runSpire(["events", "list", "--watch-id", "watch-unattended-1", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(uncertainView.json.events[0].status, "uncertain");
    assert.equal(uncertainView.json.events[0].decision.executionState, "uncertain");
    assert.equal(uncertainView.json.events[0].decision.launchRequestId, derivedReqId);

    // Retry the exact same decision -> reconciles through the SAME requestId and yields ONE follow-up series!
    const retryLaunch = await runSpire([
      "events", "decide", ctrlCompletedEv.eventId,
      "--watch-id", "watch-unattended-1",
      "--action", "launch",
      "--summary", "Auto-launch bounded follow-up after round 1 completion.",
      "--config", followupPath,
      "--consumer-id", "det-unattended",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(retryLaunch.code, 0, retryLaunch.stderr || retryLaunch.stdout);
    assert.equal(retryLaunch.json.decision.executionState, "executed");
    assert.equal(retryLaunch.json.decision.launchRequestId, derivedReqId);
    assert.equal(retryLaunch.json.idempotentReplay, true);
    const followupSeriesId = retryLaunch.json.launch.seriesId;
    assert.ok(followupSeriesId && followupSeriesId !== series1);

    // Confirm expired unattended watch never emitted round_completed after late completion and cannot authorize a launch
    const expiredEvsAfterComplete = await runSpire(["events", "list", "--watch-id", "watch-unattended-expired", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(expiredEvsAfterComplete.json.total, 1);
    assert.equal(expiredEvsAfterComplete.json.events[0].kind, "watch_timeout");
    const lateLaunchAttempt = await runSpire([
      "events", "decide", expiredUnattendedEv.eventId,
      "--watch-id", "watch-unattended-expired",
      "--action", "launch",
      "--summary", "Attempted launch from expired watch",
      "--config", followupPath,
      "--consumer-id", "det-unattended",
      "--state-dir", ctrlStateDir, "--json",
    ]);
    assert.equal(lateLaunchAttempt.code, 1);
    assert.equal(lateLaunchAttempt.json.error.code, "UNATTENDED_NOT_ALLOWED");

    // Confirm exactly 2 authorized series total (initial + 1 follow-up, zero duplicates)
    const finalCtrlState = JSON.parse(await readFile(join(ctrlStateDir, "controller-state.json"), "utf8"));
    assert.equal(finalCtrlState.authorizedSeries.length, 2);
    assert.ok(finalCtrlState.authorizedSeries.includes(series1));
    assert.ok(finalCtrlState.authorizedSeries.includes(followupSeriesId));

    // Confirm stalled and budget_rejected events remained at count 1 without looping
    const finalStallEvs = await runSpire(["events", "list", "--watch-id", "watch-stall-1", "--state-dir", obsStateDir, "--json"]);
    assert.equal(finalStallEvs.json.total, 1);
    const finalBudgetEvs = await runSpire(["events", "list", "--kind", "budget_rejected", "--state-dir", ctrlStateDir, "--json"]);
    assert.equal(finalBudgetEvs.json.total, 1);

    await devtools.close(contribTab).catch(() => {});
  });

  console.log("PASS: watch_decision_test");
} finally {
  await runSpire(["swarm", "stop", "--state-dir", obsStateDir, "--json"]).catch(() => {});
  await runSpire(["swarm", "stop", "--state-dir", ctrlStateDir, "--json"]).catch(() => {});
  await stopServer(service).catch(() => {});
  await rm(workDir, { recursive: true, force: true }).catch(() => {});
}
