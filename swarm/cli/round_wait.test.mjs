import assert from "node:assert/strict";
import test from "node:test";
import { buildRoundProgressReport } from "../ui/src/observer_reports.js";
import { SpireError } from "./config.mjs";
import { validateIpcRequest } from "./ipc.mjs";
import { waitForRound } from "./round_wait.mjs";

function makeProgressResponse(replica, { state = "synced_live", connState = "synced", coverageState = "synced" } = {}) {
  const built = buildRoundProgressReport(replica, { seriesId: "s1", round: 1 });
  return {
    ok: true,
    state,
    scope: { room: "main" },
    connection: { state: connState },
    sync: {},
    coverage: { state: coverageState },
    ...built.report,
  };
}

test("buildRoundProgressReport handles pending, reissue, no-eval, paused, and complete rounds", () => {
  // Missing / future round
  const missing = buildRoundProgressReport({ experiments: [] }, { seriesId: "s1", round: 2 });
  assert.equal(missing.ok, true);
  assert.equal(missing.report.progress.complete, false);
  assert.equal(missing.report.progress.train.status, "missing");
  assert.match(missing.report.progress.reason, /has not been observed/);

  // Complete-looking train + eval, but train has pending reissue_chunks -> NOT complete!
  const reissuing = buildRoundProgressReport({
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 1, eval_runs: 1, created_at: 100 },
        lifecycle: { status: "active", revision: 1, reissue_chunks: [0] },
        results: [{ chunk_index: 0 }],
        training: { completed_at: 200, model_revision: "a".repeat(64) },
      },
      {
        manifest: { id: "s1:1:eval", series_id: "s1", round: 1, rounds: 1, phase: "eval", chunk_count: 1, eval_runs: 1, created_at: 210 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
      },
    ],
  }, { seriesId: "s1", round: 1 });
  assert.equal(reissuing.report.progress.complete, false);
  assert.equal(reissuing.report.progress.train.status, "reissuing");
  assert.deepEqual(reissuing.report.progress.train.reissueChunks, [0]);

  // No-eval round completes as soon as training chunks + training report exist.
  const noEval = buildRoundProgressReport({
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 1, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
        training: { completed_at: 200, model_revision: "a".repeat(64) },
      },
    ],
  }, { seriesId: "s1", round: 1 });
  assert.equal(noEval.report.progress.complete, true);
  assert.equal(noEval.report.progress.evaluation.scheduled, false);
  assert.equal(noEval.report.progress.evaluation.status, "not_scheduled");
  assert.match(noEval.report.progress.reason, /evaluation disabled/);

  // Series hold pauses even when manifest lifecycle is still active.
  const held = buildRoundProgressReport({
    pausedSeries: ["s1"],
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 2, phase: "train", chunk_count: 1, eval_runs: 1, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
        training: null,
      },
    ],
  }, { seriesId: "s1", round: 1 });
  assert.equal(held.report.progress.complete, false);
  assert.equal(held.report.progress.paused, true);
  assert.equal(held.report.progress.seriesPaused, true);
});

test("waitForRound distinguishes cached_offline completion, paused, stalled, disconnected, and timeout", async () => {
  let clock = 1000;
  const now = () => clock;
  const sleep = async (ms) => { clock += ms; };

  // 1. Offline cached completion answers immediately with visible cached_offline label.
  const completeReplica = {
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 1, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
        training: { completed_at: 200, model_revision: "a".repeat(64) },
      },
    ],
  };
  const offlineDone = await waitForRound({
    poll: async () => makeProgressResponse(completeReplica, { state: "cached_offline", connState: "disconnected", coverageState: "cached_offline" }),
    seriesId: "s1",
    round: 1,
    timeoutMs: 5000,
    now,
    sleep,
  });
  assert.equal(offlineDone.ok, true);
  assert.equal(offlineDone.wait.status, "completed");
  assert.equal(offlineDone.wait.cachedOffline, true);
  assert.equal(offlineDone.wait.offlineLabel, "cached_offline");

  // 2. Paused round exits immediately with ROUND_PAUSED.
  const pausedReplica = {
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 2, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "paused", revision: 1 },
        results: [{ chunk_index: 0 }],
      },
    ],
  };
  const pausedRes = await waitForRound({
    poll: async () => makeProgressResponse(pausedReplica),
    seriesId: "s1",
    round: 1,
    timeoutMs: 5000,
    now,
    sleep,
  });
  assert.equal(pausedRes.ok, false);
  assert.equal(pausedRes.error.code, "ROUND_PAUSED");
  assert.equal(pausedRes.wait.status, "paused");

  // 3. Stalled round triggers after bounded stallMs while connected before deadline.
  const pendingReplica = {
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 2, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
      },
    ],
  };
  const stalledRes = await waitForRound({
    poll: async () => makeProgressResponse(pendingReplica),
    seriesId: "s1",
    round: 1,
    timeoutMs: 5000,
    stallMs: 400,
    pollIntervalMs: 100,
    now,
    sleep,
  });
  assert.equal(stalledRes.ok, false);
  assert.equal(stalledRes.error.code, "ROUND_STALLED");
  assert.equal(stalledRes.wait.status, "stalled");
  assert.ok(stalledRes.wait.stallCriterion.noProgressMs >= 400);

  // 4. Short deadline timeout (timeoutMs < stallMs) returns WAIT_TIMEOUT, not stalled.
  const timeoutRes = await waitForRound({
    poll: async () => makeProgressResponse(pendingReplica),
    seriesId: "s1",
    round: 1,
    timeoutMs: 300,
    stallMs: 5000,
    pollIntervalMs: 100,
    now,
    sleep,
  });
  assert.equal(timeoutRes.ok, false);
  assert.equal(timeoutRes.error.code, "WAIT_TIMEOUT");
  assert.equal(timeoutRes.wait.status, "timeout");
  assert.equal(timeoutRes.wait.progress.train.chunksObserved, 1);
  assert.equal(timeoutRes.wait.progress.train.chunksExpected, 2);

  // 5. Daemon disconnect mid-wait returns DISCONNECTED with interveningDisconnect + last progress.
  let pollCount = 0;
  const discRes = await waitForRound({
    poll: async () => {
      pollCount += 1;
      if (pollCount === 1) return makeProgressResponse(pendingReplica);
      throw new SpireError("DAEMON_NOT_RUNNING", "Observer daemon is not running.");
    },
    seriesId: "s1",
    round: 1,
    timeoutMs: 5000,
    stallMs: 5000,
    pollIntervalMs: 100,
    now,
    sleep,
  });
  assert.equal(discRes.ok, false);
  assert.equal(discRes.error.code, "DISCONNECTED");
  assert.equal(discRes.wait.status, "disconnected");
  assert.equal(discRes.wait.interveningDisconnect, true);
  assert.equal(discRes.wait.progress.train.chunksObserved, 1);
  assert.ok(discRes.wait.remainingTimeoutMs > 0);
});

test("IPC validates rounds.progress parameters", () => {
  const req = validateIpcRequest(JSON.stringify({
    version: 1,
    action: "rounds.progress",
    params: { seriesId: "s1", round: 3 },
  }));
  assert.equal(req.action, "rounds.progress");
  assert.equal(req.params.seriesId, "s1");
  assert.equal(req.params.round, 3);

  assert.throws(
    () => validateIpcRequest(JSON.stringify({
      version: 1,
      action: "rounds.progress",
      params: { seriesId: "s1", round: 0 },
    })),
    /round must be an integer/,
  );
});

test("waitForRound bounds in-flight polls to the remaining deadline and rejects late completions", async () => {
  const pendingReplica = {
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 2, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }],
      },
    ],
  };
  const completeReplica = {
    experiments: [
      {
        manifest: { id: "s1:1", series_id: "s1", round: 1, rounds: 1, phase: "train", chunk_count: 2, eval_runs: 0, created_at: 100 },
        lifecycle: { status: "active", revision: 0 },
        results: [{ chunk_index: 0 }, { chunk_index: 1 }],
        training: { completed_at: 200, model_revision: "a".repeat(64) },
      },
    ],
  };

  // 1. Deterministic clock regression: first poll timely (1/2 chunks), second poll completes at 900ms > 250ms deadline.
  let clock = 1000;
  const seenTimeouts = [];
  let callIndex = 0;
  const lateCompleted = await waitForRound({
    poll: async ({ remainingMs, timeoutMs }) => {
      seenTimeouts.push({ remainingMs, timeoutMs });
      callIndex += 1;
      if (callIndex === 1) {
        clock += 50;
        return makeProgressResponse(pendingReplica);
      }
      // Response arrives at t=1900 (900ms elapsed against 250ms deadline).
      clock += 800;
      return makeProgressResponse(completeReplica);
    },
    seriesId: "s1",
    round: 1,
    timeoutMs: 250,
    stallMs: 5000,
    pollIntervalMs: 50,
    now: () => clock,
    sleep: async (ms) => { clock += ms; },
  });
  assert.equal(lateCompleted.ok, false);
  assert.equal(lateCompleted.error.code, "WAIT_TIMEOUT");
  assert.equal(lateCompleted.wait.status, "timeout");
  // Must preserve the last timely observation (1/2 chunks, NOT the late 2/2 completed response).
  assert.equal(lateCompleted.wait.progress.complete, false);
  assert.equal(lateCompleted.wait.progress.train.chunksObserved, 1);
  assert.equal(lateCompleted.wait.progress.train.chunksExpected, 2);
  // Per-poll timeout shrinks with remaining deadline (no 1-second floor).
  assert.deepEqual(seenTimeouts, [
    { remainingMs: 250, timeoutMs: 250 },
    { remainingMs: 150, timeoutMs: 150 },
  ]);

  // 2. Real-time regression: slow poll that takes 900ms against a 120ms deadline times out promptly with WAIT_TIMEOUT.
  const wallStart = Date.now();
  let aborted = false;
  const slowWall = await waitForRound({
    poll: async ({ signal }) => {
      signal.addEventListener("abort", () => { aborted = true; }, { once: true });
      await new Promise((resolve) => setTimeout(resolve, 900));
      return makeProgressResponse(completeReplica);
    },
    seriesId: "s1",
    round: 1,
    timeoutMs: 120,
    stallMs: 5000,
    pollIntervalMs: 50,
  });
  const wallElapsed = Date.now() - wallStart;
  assert.equal(slowWall.ok, false);
  assert.equal(slowWall.error.code, "WAIT_TIMEOUT");
  assert.equal(slowWall.wait.status, "timeout");
  assert.equal(aborted, true, "deadline timeout must abort the in-flight poll signal");
  assert.ok(wallElapsed < 600, `expected prompt timeout near 120ms, took ${wallElapsed}ms`);

  // 3. REQUEST_TIMEOUT when poll budget equals remaining deadline produces WAIT_TIMEOUT (not DISCONNECTED).
  let reqClock = 5000;
  let reqCalls = 0;
  const reqTimeoutRes = await waitForRound({
    poll: async ({ remainingMs }) => {
      reqCalls += 1;
      if (reqCalls === 1) {
        reqClock += 50;
        return makeProgressResponse(pendingReplica);
      }
      reqClock += remainingMs;
      throw new SpireError("REQUEST_TIMEOUT", "Timed out waiting for daemon response (rounds.progress).");
    },
    seriesId: "s1",
    round: 1,
    timeoutMs: 250,
    stallMs: 5000,
    pollIntervalMs: 50,
    now: () => reqClock,
    sleep: async (ms) => { reqClock += ms; },
  });
  assert.equal(reqTimeoutRes.ok, false);
  assert.equal(reqTimeoutRes.error.code, "WAIT_TIMEOUT");
  assert.equal(reqTimeoutRes.wait.status, "timeout");
  assert.equal(reqTimeoutRes.wait.interveningDisconnect, false);
  assert.equal(reqTimeoutRes.wait.progress.train.chunksObserved, 1);
});
