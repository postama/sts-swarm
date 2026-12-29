import assert from "node:assert/strict";
import { webcrypto } from "node:crypto";
import { chmod, mkdir, mkdtemp, readdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { toHex } from "../web/protocol.mjs";
import { readAdminKeyFile, validateConfigObject } from "./config.mjs";
import {
  computeConcurrencyOccupancy,
  evaluateExtensionBudget,
  evaluateLaunchBudget,
  hasPendingReissues,
  isSeriesCompleteInReplica,
} from "./controller_budget.mjs";
import {
  computeLaunchRequestHash,
  computeMutationRequestHash,
  ControllerStore,
  validateRequestId,
} from "./controller_store.mjs";
import { serveIpcStub } from "./test/ipc_stub.mjs";

const ADMIN_A = "a".repeat(64);
const ENG_A = "b".repeat(64);


test("controller IPC boundary accepts scoped mutations and rejects forbidden admin operations", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-controller-ipc-"));
  const stub = await serveIpcStub(join(dir, "run", "d.sock"));
  try {
    const launch = await stub.request("experiments.launch", {
      requestId: "req-launch-1",
      config: { launchMode: "fresh", initSeed: 42, rounds: 1, runsPerRound: 2, evalRuns: 2, simulations: 1 },
    });
    assert.equal(launch.ok, true);
    assert.equal(launch.action, "experiments.launch");
    for (const action of ["invite", "keys.export", "keys.import", "cache.clear", "experiments.cancel", "finalPanel.reserve"]) {
      const result = await stub.request(action);
      assert.equal(result.ok, false);
      assert.equal(result.error.code, "BAD_REQUEST");
    }
    const badRounds = await stub.request("experiments.extend", {
      seriesId: "s-1", rounds: 0, requestId: "req-ext-bad",
    });
    assert.equal(badRounds.ok, false);
    assert.match(badRounds.error.message, /rounds must be an integer/);
  } finally {
    await stub.close();
    await rm(dir, { recursive: true, force: true });
  }
});
const BASE_LIMITS = {
  maxRounds: 4,
  maxRunsPerRound: 6,
  maxTotalRuns: 16,
  maxSimulations: 4,
  maxConcurrentSeries: 2,
};
const BASE_SCOPE = {
  origin: "http://127.0.0.1:8787",
  room: "main",
  admin: ADMIN_A,
  engineVersion: ENG_A,
};

test("validateConfigObject requires explicit controller opt-in and positive safe-integer limits", () => {
  const dir = "/tmp/spire-cfg-test";
  // Default observer mode works without limits.
  const obs = validateConfigObject({ ...BASE_SCOPE }, { baseDir: dir, stateDir: dir });
  assert.equal(obs.mode, "observer");
  assert.equal(obs.limits, undefined);

  // Observer mode rejects limits.
  assert.throws(
    () => validateConfigObject({ ...BASE_SCOPE, limits: BASE_LIMITS }, { baseDir: dir, stateDir: dir }),
    /Observer mode does not accept controller workload limits/,
  );

  // Controller mode requires limits and rejects inviteFile.
  assert.throws(
    () => validateConfigObject({ ...BASE_SCOPE, mode: "controller" }, { baseDir: dir, stateDir: dir }),
    /requires an explicit 'limits' object/,
  );
  assert.throws(
    () => validateConfigObject({ ...BASE_SCOPE, mode: "controller", limits: BASE_LIMITS, inviteFile: "./inv" }, { baseDir: dir, stateDir: dir }),
    /does not use inviteFile/,
  );

  // Zero, negative, float, or missing limit keys are rejected.
  for (const bad of [
    { ...BASE_LIMITS, maxRounds: 0 },
    { ...BASE_LIMITS, maxRunsPerRound: -2 },
    { ...BASE_LIMITS, maxTotalRuns: 1.5 },
    { ...BASE_LIMITS, maxSimulations: "4" },
    { ...BASE_LIMITS, maxConcurrentSeries: Number.MAX_SAFE_INTEGER + 1 },
    { maxRounds: 2, maxRunsPerRound: 2, maxTotalRuns: 4, maxSimulations: 2 },
  ]) {
    assert.throws(
      () => validateConfigObject({ ...BASE_SCOPE, mode: "controller", limits: bad }, { baseDir: dir, stateDir: dir }),
      /positive safe integer/,
    );
  }

  const ctrl = validateConfigObject({ ...BASE_SCOPE, mode: "controller", limits: BASE_LIMITS }, { baseDir: dir, stateDir: dir });
  assert.equal(ctrl.mode, "controller");
  assert.deepEqual(ctrl.limits, BASE_LIMITS);
});

test("readAdminKeyFile enforces 0600 permissions and Ed25519 keypair verification", async () => {
  const dir = await mkdtemp(join(tmpdir(), "sp-key-test-"));
  try {
    const pair = await webcrypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
    const other = await webcrypto.subtle.generateKey("Ed25519", true, ["sign", "verify"]);
    const pubHex = toHex(await webcrypto.subtle.exportKey("raw", pair.publicKey));
    const privHex = toHex(await webcrypto.subtle.exportKey("pkcs8", pair.privateKey));
    const otherPrivHex = toHex(await webcrypto.subtle.exportKey("pkcs8", other.privateKey));

    const keyPath = join(dir, "admin.json");
    await writeFile(keyPath, JSON.stringify({ room: "main", publicKey: pubHex, privateKey: privHex }), { mode: 0o644 });
    await chmod(keyPath, 0o644);
    await assert.rejects(() => readAdminKeyFile(keyPath), /chmod 600/);

    await chmod(keyPath, 0o600);
    const loaded = await readAdminKeyFile(keyPath);
    assert.equal(loaded.room, "main");
    assert.equal(loaded.publicKey, pubHex);

    const badPath = join(dir, "bad.json");
    await writeFile(badPath, JSON.stringify({ room: "main", publicKey: pubHex, privateKey: otherPrivHex }), { mode: 0o600 });
    await chmod(badPath, 0o600);
    await assert.rejects(() => readAdminKeyFile(badPath), (err) => err.code === "KEY_MISMATCH");
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("evaluateLaunchBudget enforces every limit including train+eval per round, total runs, and train/eval completion concurrency", () => {
  const baseLaunch = { rounds: 2, runsPerRound: 4, evalRuns: 2, simulations: 4 };
  // 2 rounds x (4 + 2) = 12 <= 16, perRound = 6 <= 6 -> allowed.
  const ok = evaluateLaunchBudget({ config: baseLaunch, limits: BASE_LIMITS });
  assert.equal(ok.allowed, true);
  assert.equal(ok.reservation.plannedRunsPerRound, 6);
  assert.equal(ok.reservation.totalRuns, 12);
  assert.match(ok.caveats.plannedSlotsExcludeRetries, /lease expiration or recovery/);
  assert.match(ok.caveats.elapsedTimeEstimateOnly, /no wall-clock kill/);

  // Training alone fits (4 <= 6), but training + eval (4 + 3 = 7) exceeds maxRunsPerRound (6).
  const overPerRound = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 4, evalRuns: 3, simulations: 2 },
    limits: BASE_LIMITS,
  });
  assert.equal(overPerRound.allowed, false);
  assert.equal(overPerRound.violation.limit, "maxRunsPerRound");
  assert.equal(overPerRound.violation.requested, 7);
  assert.equal(overPerRound.violation.allowed, 6);

  // Training alone fits (3*4=12 <= 16), but training + eval (3*(4+2)=18) exceeds maxTotalRuns (16).
  const overTotal = evaluateLaunchBudget({
    config: { rounds: 3, runsPerRound: 4, evalRuns: 2, simulations: 2 },
    limits: BASE_LIMITS,
  });
  assert.equal(overTotal.allowed, false);
  assert.equal(overTotal.violation.limit, "maxTotalRuns");
  assert.equal(overTotal.violation.requested, 18);
  assert.equal(overTotal.violation.allowed, 16);

  // Exceeds maxRounds
  const overRounds = evaluateLaunchBudget({
    config: { rounds: 5, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: BASE_LIMITS,
  });
  assert.equal(overRounds.allowed, false);
  assert.equal(overRounds.violation.limit, "maxRounds");

  // Exceeds maxSimulations
  const overSims = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 5 },
    limits: BASE_LIMITS,
  });
  assert.equal(overSims.allowed, false);
  assert.equal(overSims.violation.limit, "maxSimulations");

  // Concurrency policy: train done + training report present, but eval incomplete -> still occupies a slot!
  const replicaIncompleteEval = [
    {
      manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 1, eval_runs: 1 },
      lifecycle: { status: "active", revision: 0 },
      results: [{ chunk_index: 0 }],
      training: { model_revision: "c".repeat(64) },
    },
    {
      manifest: { id: "s1:1:eval", series_id: "s1", round: 1, rounds: 1, phase: "eval", chunk_count: 1, eval_runs: 1 },
      lifecycle: { status: "active", revision: 0 },
      results: [],
    },
  ];
  assert.equal(isSeriesCompleteInReplica("s1", replicaIncompleteEval), false);

  const occ = computeConcurrencyOccupancy({
    authorizedSeries: ["s1"],
    replicaExperiments: replicaIncompleteEval,
    pendingReservations: [{ seriesId: "s2" }],
  });
  assert.equal(occ.occupiedCount, 2);
  const overConc = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: BASE_LIMITS,
    authorizedSeries: ["s1"],
    replicaExperiments: replicaIncompleteEval,
    pendingReservations: [{ seriesId: "s2" }],
  });
  assert.equal(overConc.allowed, false);
  assert.equal(overConc.violation.limit, "maxConcurrentSeries");

  // Once eval completes, s1 frees its concurrency slot!
  replicaIncompleteEval[1].results.push({ chunk_index: 0 });
  assert.equal(isSeriesCompleteInReplica("s1", replicaIncompleteEval), true);
  const nowAllowed = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: BASE_LIMITS,
    authorizedSeries: ["s1"],
    replicaExperiments: replicaIncompleteEval,
    pendingReservations: [{ seriesId: "s2" }],
  });
  assert.equal(nowAllowed.allowed, true);
});

test("conservative concurrency counts unobserved authorized series, stale reads, pending reissues, and pending extensions", () => {
  const oneSlotLimits = { ...BASE_LIMITS, maxConcurrentSeries: 1 };

  // Authorized published series absent from replica MUST still occupy a slot.
  const absentResult = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: oneSlotLimits,
    authorizedSeries: ["s-absent"],
    replicaExperiments: [],
  });
  assert.equal(absentResult.allowed, false);
  assert.equal(absentResult.violation.limit, "maxConcurrentSeries");
  assert.deepEqual(absentResult.occupancy.unobservedAuthorized, ["s-absent"]);

  // Complete-looking result count with a pending lifecycle reissue MUST NOT free a slot.
  const reissuingReplica = [
    {
      manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 1, eval_runs: 1 },
      lifecycle: { status: "active", revision: 1, reissue_chunks: [0] },
      results: [{ chunk_index: 0 }],
      training: { model_revision: "c".repeat(64) },
    },
    {
      manifest: { id: "s1:1:eval", series_id: "s1", round: 1, rounds: 1, phase: "eval", chunk_count: 1, eval_runs: 1 },
      lifecycle: { status: "active", revision: 0 },
      results: [{ chunk_index: 0 }],
    },
  ];
  assert.equal(hasPendingReissues(reissuingReplica[0]), true);
  assert.equal(isSeriesCompleteInReplica("s1", reissuingReplica), false);
  const reissueBlocked = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: oneSlotLimits,
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
  });
  assert.equal(reissueBlocked.allowed, false);
  assert.equal(reissueBlocked.violation.limit, "maxConcurrentSeries");

  // Clear reissue -> complete when replicaFresh is true, but still occupied when replicaFresh is false.
  reissuingReplica[0].lifecycle.reissue_chunks = [];
  assert.equal(isSeriesCompleteInReplica("s1", reissuingReplica), true);
  const staleBlocked = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: oneSlotLimits,
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
    replicaFresh: false,
  });
  assert.equal(staleBlocked.allowed, false);

  // Completed series frees slot until there is a pending extension intent for it.
  const freshAllowed = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: oneSlotLimits,
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
    replicaFresh: true,
  });
  assert.equal(freshAllowed.allowed, true);

  const pendingExtendBlocks = evaluateLaunchBudget({
    config: { rounds: 1, runsPerRound: 1, evalRuns: 0, simulations: 1 },
    limits: oneSlotLimits,
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
    pendingReservations: [{ seriesId: "s1", kind: "extend" }],
    replicaFresh: true,
  });
  assert.equal(pendingExtendBlocks.allowed, false);
  assert.equal(pendingExtendBlocks.violation.limit, "maxConcurrentSeries");

  // Extension budget: training alone fits (2*2=4 <= 5), but cumulative train+eval (2*(2+1)=6 > 5) fails.
  const evalFail = evaluateExtensionBudget({
    seriesId: "s1",
    currentRounds: 1,
    extraRounds: 1,
    runsPerRound: 2,
    evalRuns: 1,
    simulations: 1,
    limits: { ...oneSlotLimits, maxTotalRuns: 5 },
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
    replicaFresh: true,
  });
  assert.equal(evalFail.allowed, false);
  assert.equal(evalFail.violation.limit, "maxTotalRuns");
  assert.equal(evalFail.addedWorkload.totalRuns, 3);
  assert.equal(evalFail.totalWorkload.totalRuns, 6);

  // Within limits -> allowed and reports added + total workload.
  const extOk = evaluateExtensionBudget({
    seriesId: "s1",
    currentRounds: 1,
    extraRounds: 1,
    runsPerRound: 2,
    evalRuns: 1,
    simulations: 1,
    limits: { ...oneSlotLimits, maxTotalRuns: 6 },
    authorizedSeries: ["s1"],
    replicaExperiments: reissuingReplica,
    replicaFresh: true,
  });
  assert.equal(extOk.allowed, true);
  assert.equal(extOk.addedWorkload.rounds, 1);
  assert.equal(extOk.totalWorkload.rounds, 2);
  assert.equal(extOk.totalWorkload.totalRuns, 6);
});

test("ControllerStore persists intents atomically, enforces idempotency/conflicts, and rolls back on journal failure", async () => {
  const dir = await mkdtemp(join(tmpdir(), "sp-store-test-"));
  const filePath = join(dir, "controller-state.json");
  try {
    const store = await ControllerStore.open(filePath, BASE_SCOPE);
    const reqConfig = { launchMode: "fresh", initSeed: 7, rounds: 1, runsPerRound: 1, evalRuns: 1, simulations: 1 };
    const hash = computeLaunchRequestHash(BASE_SCOPE, reqConfig);

    // Journal write failure rolls back in-memory state cleanly.
    await assert.rejects(
      () => store.recordIntent({
        requestId: "req-fail",
        seriesId: "s-fail",
        normalizedRequest: reqConfig,
        requestHash: hash,
        reservation: { rounds: 1, runsPerRound: 1, evalRuns: 1, plannedRunsPerRound: 2, totalRuns: 2, simulations: 1 },
        faultHook: "journal_write_fail",
      }),
      (err) => err.code === "JOURNAL_FAILURE",
    );
    assert.equal(store.getRequest("req-fail"), null);
    assert.deepEqual(store.authorizedSeries, []);

    // Normal intent persistence + idempotent replay + conflict detection.
    const first = await store.recordIntent({
      requestId: "req-1",
      seriesId: "series-1",
      manifestId: "series-1:1",
      normalizedRequest: reqConfig,
      requestHash: hash,
      reservation: { rounds: 1, runsPerRound: 1, evalRuns: 1, plannedRunsPerRound: 2, totalRuns: 2, simulations: 1 },
    });
    assert.equal(first.created, true);
    assert.equal(first.entry.manifestId, "series-1:1");

    const replay = await store.recordIntent({
      requestId: "req-1",
      seriesId: "series-ignored",
      normalizedRequest: reqConfig,
      requestHash: hash,
      reservation: first.entry.reservation,
    });
    assert.equal(replay.created, false);
    assert.equal(replay.entry.seriesId, "series-1");

    const diffHash = computeLaunchRequestHash(BASE_SCOPE, { ...reqConfig, rounds: 2 });
    await assert.rejects(
      () => store.recordIntent({
        requestId: "req-1",
        seriesId: "series-2",
        normalizedRequest: { ...reqConfig, rounds: 2 },
        requestHash: diffHash,
        reservation: first.entry.reservation,
      }),
      (err) => err.code === "REQUEST_CONFLICT",
    );

    // Reload from disk preserves state and rejects mismatched scope.
    const reloaded = await ControllerStore.open(filePath, BASE_SCOPE);
    assert.deepEqual(reloaded.authorizedSeries, ["series-1"]);
    assert.equal(reloaded.getRequest("req-1").seriesId, "series-1");
    assert.equal(reloaded.activePendingReservations().length, 1);

    await assert.rejects(
      () => ControllerStore.open(filePath, { ...BASE_SCOPE, room: "other" }),
      (err) => err.code === "SCOPE_MISMATCH",
    );
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("request hashes retain pinned digests and ignore object key order", () => {
  const launch = { launchMode: "fresh", initSeed: 7, rounds: 1, runsPerRound: 1, evalRuns: 1, simulations: 1 };
  const reorderedLaunch = { simulations: 1, evalRuns: 1, runsPerRound: 1, rounds: 1, initSeed: 7, launchMode: "fresh" };
  const mutation = { seriesId: "s-legacy", rounds: 1 };
  const reorderedMutation = { rounds: 1, seriesId: "s-legacy" };

  assert.equal(computeLaunchRequestHash(BASE_SCOPE, launch), "7d2bea11d9b148244b182d2c416fa64d4c43551e635539d92242f08d755191c6");
  assert.equal(computeLaunchRequestHash(BASE_SCOPE, reorderedLaunch), computeLaunchRequestHash(BASE_SCOPE, launch));
  assert.equal(computeMutationRequestHash(BASE_SCOPE, "extend", mutation), "16ce8271e8503954c5e1c793aac5852f43d7cbf541599ff722382aad5133458e");
  assert.equal(computeMutationRequestHash(BASE_SCOPE, "extend", reorderedMutation), computeMutationRequestHash(BASE_SCOPE, "extend", mutation));
});

test("ControllerStore wraps atomic persistence failures as JOURNAL_FAILURE", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-controller-store-failure-"));
  const targetDir = join(dir, "controller-state.json");
  try {
    await mkdir(targetDir);
    const store = new ControllerStore(targetDir, {});
    await assert.rejects(() => store.persist(), (error) => error.code === "JOURNAL_FAILURE");
    assert.deepEqual(await readdir(dir), ["controller-state.json"]);
    assert.deepEqual(await readdir(targetDir), []);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("ControllerStore persists mutation intents, pausedSeries holds, and legacy launch compatibility", async () => {
  const dir = await mkdtemp(join(tmpdir(), "sp-mut-store-"));
  const filePath = join(dir, "controller-state.json");
  try {
    // Write a legacy v1 launch journal without `kind` or `pausedSeries` and verify backward compatibility.
    const launchCfg = { launchMode: "fresh", initSeed: 7, rounds: 1, runsPerRound: 1, evalRuns: 1, simulations: 1 };
    const launchHash = computeLaunchRequestHash(BASE_SCOPE, launchCfg);
    await writeFile(filePath, JSON.stringify({
      version: 1,
      scope: BASE_SCOPE,
      authorizedSeries: ["s-legacy"],
      requests: {
        "req-legacy": {
          requestId: "req-legacy",
          seriesId: "s-legacy",
          manifestId: "s-legacy:1",
          scope: BASE_SCOPE,
          requestHash: launchHash,
          normalizedRequest: launchCfg,
          reservation: { rounds: 1, runsPerRound: 1, evalRuns: 1, plannedRunsPerRound: 2, totalRuns: 2, simulations: 1 },
          state: "pending_intent",
        },
      },
    }), { mode: 0o600 });

    const store = await ControllerStore.open(filePath, BASE_SCOPE);
    assert.deepEqual(store.authorizedSeries, ["s-legacy"]);
    assert.deepEqual(store.pausedSeriesIds, []);
    assert.equal(store.activePendingReservations().length, 1);

    // Reusing req-legacy with an extend operation fails with REQUEST_CONFLICT.
    const extHash = computeMutationRequestHash(BASE_SCOPE, "extend", { seriesId: "s-legacy", rounds: 1 });
    await assert.rejects(
      () => store.recordMutationIntent({
        requestId: "req-legacy",
        kind: "extend",
        seriesId: "s-legacy",
        target: { manifestId: "s-legacy:2" },
        normalizedRequest: { seriesId: "s-legacy", rounds: 1 },
        requestHash: extHash,
      }),
      (err) => err.code === "REQUEST_CONFLICT",
    );

    // Record pause mutation + series hold, verify reload preserves both, then clear hold.
    const pauseHash = computeMutationRequestHash(BASE_SCOPE, "pause", { seriesId: "s-legacy" });
    const pauseRec = await store.recordMutationIntent({
      requestId: "req-pause-1",
      kind: "pause",
      seriesId: "s-legacy",
      target: { status: "paused", targets: [{ manifestId: "s-legacy:1", revision: 1, reissueChunks: [0] }] },
      normalizedRequest: { seriesId: "s-legacy" },
      requestHash: pauseHash,
      seriesHold: { requestId: "req-pause-1", pausedAt: 1000, manifestIds: ["s-legacy:1"] },
    });
    assert.equal(pauseRec.created, true);
    assert.deepEqual(store.pausedSeriesIds, ["s-legacy"]);
    assert.equal(store.activePendingMutations().length, 2);

    const reloaded = await ControllerStore.open(filePath, BASE_SCOPE);
    assert.deepEqual(reloaded.pausedSeriesIds, ["s-legacy"]);
    assert.deepEqual(reloaded.getSeriesHold("s-legacy").manifestIds, ["s-legacy:1"]);

    await reloaded.clearSeriesHold("s-legacy");
    assert.deepEqual(reloaded.pausedSeriesIds, []);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
