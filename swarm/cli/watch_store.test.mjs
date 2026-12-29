import assert from "node:assert/strict";
import { mkdir, mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
  checkFollowUpLaunchBudget,
  pollActiveWatch,
  validateFollowUpBudget,
  WatchStore,
} from "./watch_store.mjs";
import { serveIpcStub } from "./test/ipc_stub.mjs";

const SCOPE_A = {
  origin: "http://127.0.0.1:8787",
  room: "main",
  admin: "a".repeat(64),
  engineVersion: "e".repeat(64),
};

test("public IPC boundary requires unattended opt-in and enforces watch bounds", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-ipc-"));
  const stub = await serveIpcStub(join(dir, "run", "d.sock"));
  const base = { seriesId: "s1", round: 1, mode: "unattended", followUpBudget: {
    maxRounds: 2, maxRunsPerRound: 4, maxTotalRuns: 8, maxSimulations: 2,
  } };
  try {
    const missingOptIn = await stub.request("watches.create", base);
    assert.equal(missingOptIn.ok, false);
    assert.equal(missingOptIn.error.code, "UNATTENDED_OPT_IN_REQUIRED");
    const valid = await stub.request("watches.create", { ...base, unattendedOptIn: true });
    assert.equal(valid.ok, true);
    assert.equal(valid.action, "watches.create");
    const invalidTimeout = await stub.request("watches.create", { ...base, mode: "interactive", timeoutMs: 1 });
    assert.equal(invalidTimeout.ok, false);
    assert.equal(invalidTimeout.error.code, "BAD_REQUEST");
  } finally {
    await stub.close();
    await rm(dir, { recursive: true, force: true });
  }
});

test("WatchStore wraps atomic persistence failures as WATCH_STORE_FAILURE", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-store-failure-"));
  const targetDir = join(dir, "watches-state.json");
  try {
    await mkdir(targetDir);
    const store = new WatchStore(targetDir, {});
    await assert.rejects(() => store.persist(), (error) => error.code === "WATCH_STORE_FAILURE");
    assert.deepEqual(await readdir(dir), ["watches-state.json"]);
    assert.deepEqual(await readdir(targetDir), []);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

function makeProgressResponse({
  connectionState = "synced",
  progressKey = "k1",
  complete = false,
  paused = false,
  canceled = false,
  reason = "Training in progress",
  observedAt = 10_000,
} = {}) {
  return {
    ok: true,
    observedAt,
    connection: { state: connectionState },
    sync: { synced: connectionState === "synced" },
    coverage: { state: connectionState === "synced" ? "live" : "cached_offline" },
    progress: {
      seriesFound: true,
      seriesPaused: paused,
      manifestIds: { train: "s1:r1", eval: "s1:r1:eval" },
      train: { observed: 2, expected: 4 },
      evaluation: { observed: 0, expected: 4 },
      complete,
      paused,
      canceled,
      progressKey,
      lastActivityAt: observedAt,
      reason,
    },
  };
}

test("WatchStore persists watches across restart, enforces scope, and never stalls/completes on disconnect", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-unit-"));
  const storePath = join(dir, "watches-state.json");
  try {
    const store1 = await WatchStore.open(storePath, SCOPE_A);
    const created = await store1.createWatch({
      watchId: "watch-s1-r1",
      seriesId: "series-1",
      round: 1,
      pollIntervalMs: 500,
      timeoutMs: 60_000,
      stallMs: 5_000,
      now: 1_000,
    });
    assert.equal(created.status, "active");
    assert.equal(created.deadlineAt, 61_000);

    // First timely observation while connected
    const obs1 = await store1.recordWatchObservation(
      "watch-s1-r1",
      makeProgressResponse({ progressKey: "p1", observedAt: 2_000 }),
      { now: 2_000 },
    );
    assert.equal(obs1.transitioned, false);
    assert.equal(obs1.watch.lastObservation.progress.progressKey, "p1");

    // Simulate disconnect lasting LONGER than stallMs (e.g., 20s) — MUST NOT stall or complete!
    const obsDisc = await store1.recordWatchObservation(
      "watch-s1-r1",
      makeProgressResponse({ connectionState: "disconnected", complete: true, observedAt: 25_000 }),
      { now: 25_000 },
    );
    assert.equal(obsDisc.transitioned, false);
    assert.equal(obsDisc.event, null);
    assert.equal(obsDisc.watch.status, "active");
    assert.equal(obsDisc.watch.interveningDisconnect, true);

    // Reopen store (simulating daemon restart) with mismatched scope -> rejected
    await assert.rejects(
      () => WatchStore.open(storePath, { ...SCOPE_A, engineVersion: "f".repeat(64) }),
      (err) => err.code === "SCOPE_MISMATCH",
    );

    // Reopen store with original scope -> preserves watch and original deadlineAt
    const store2 = await WatchStore.open(storePath, SCOPE_A);
    const reloaded = store2.getWatch("watch-s1-r1");
    assert.equal(reloaded.status, "active");
    assert.equal(reloaded.deadlineAt, 61_000);
    assert.equal(reloaded.interveningDisconnect, true);

    // Reconnect and observe completion -> emits exactly one durable event
    const obsDone = await store2.recordWatchObservation(
      "watch-s1-r1",
      makeProgressResponse({ connectionState: "synced", progressKey: "p2", complete: true, reason: "Round 1 complete", observedAt: 30_000 }),
      { now: 30_000 },
    );
    assert.equal(obsDone.transitioned, true);
    assert.equal(obsDone.watch.status, "completed");
    assert.equal(obsDone.event.eventId, "evt:watch-s1-r1:round_completed");
    assert.equal(obsDone.event.kind, "round_completed");
    assert.equal(obsDone.event.status, "pending");

    // Further observations on completed watch are no-ops
    const obsAfter = await store2.recordWatchObservation(
      "watch-s1-r1",
      makeProgressResponse({ connectionState: "synced", progressKey: "p2", complete: true, observedAt: 31_000 }),
      { now: 31_000 },
    );
    assert.equal(obsAfter.transitioned, false);
    assert.equal(obsAfter.event, null);
    assert.equal(store2.listEvents().total, 1);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("WatchStore detects connected stall, deduplicates budget rejections, and enforces single decision per event", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-stall-"));
  const storePath = join(dir, "watches-state.json");
  try {
    const store = await WatchStore.open(storePath, SCOPE_A);
    await store.createWatch({
      watchId: "watch-stall",
      seriesId: "series-2",
      round: 1,
      pollIntervalMs: 500,
      timeoutMs: 30_000,
      stallMs: 4_000,
      now: 1_000,
    });

    await store.recordWatchObservation("watch-stall", makeProgressResponse({ progressKey: "k1", observedAt: 2_000 }), { now: 2_000 });
    const stalled = await store.recordWatchObservation("watch-stall", makeProgressResponse({ progressKey: "k1", observedAt: 6_500 }), { now: 6_500 });
    assert.equal(stalled.transitioned, true);
    assert.equal(stalled.watch.status, "stalled");
    assert.equal(stalled.event.kind, "round_stalled");

    // Budget rejection deduplication by stable requestId
    const b1 = await store.recordBudgetRejection({
      requestId: "req-over-budget-1",
      operation: "launch",
      violation: { code: "BUDGET_EXCEEDED", field: "maxRounds", message: "Too many rounds." },
      now: 7_000,
    });
    assert.equal(b1.created, true);
    assert.equal(b1.event.eventId, "evt:budget:req-over-budget-1");
    const b2 = await store.recordBudgetRejection({
      requestId: "req-over-budget-1",
      operation: "launch",
      violation: { code: "BUDGET_EXCEEDED", field: "maxRounds", message: "Too many rounds." },
      now: 8_000,
    });
    assert.equal(b2.created, false);
    assert.equal(store.listEvents({ kind: "budget_rejected" }).total, 1);

    // Interactive decision recording & deduplication
    const d1 = await store.recordDecision({
      eventId: stalled.event.eventId,
      watchId: "watch-stall",
      action: "recommend",
      summary: "Check worker connectivity and retry.",
      recommendation: { nested: { a: 1, b: 2 } },
      consumerId: "test-consumer-1",
      now: 9_000,
    });
    assert.equal(d1.created, true);
    assert.equal(d1.idempotentReplay, false);
    assert.equal(d1.decision.executionState, "recorded");
    assert.equal(d1.decision.decisionHash, "92a0da4b26f34cb025f5fde0e120183f9414f3efdbb3607102e4e8c394d1a0ba");

    // Exact replay is idempotent
    const dReplay = await store.recordDecision({
      eventId: stalled.event.eventId,
      watchId: "watch-stall",
      action: "recommend",
      summary: "Check worker connectivity and retry.",
      recommendation: { nested: { b: 2, a: 1 } },
      consumerId: "test-consumer-1",
      now: 9_500,
    });
    assert.equal(dReplay.created, false);
    assert.equal(dReplay.idempotentReplay, true);

    // Conflicting second decision is rejected
    await assert.rejects(
      () => store.recordDecision({
        eventId: stalled.event.eventId,
        watchId: "watch-stall",
        action: "dismiss",
        summary: "Different decision",
        now: 10_000,
      }),
      (err) => err.code === "DECISION_EXISTS",
    );

    // Wrong watchId is rejected
    await assert.rejects(
      () => store.recordDecision({
        eventId: stalled.event.eventId,
        watchId: "other-watch",
        action: "recommend",
        summary: "Check worker connectivity and retry.",
      }),
      (err) => err.code === "WATCH_MISMATCH",
    );

  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("follow-up budget enforces unattended limits", () => {
  const controllerLimits = { maxRounds: 5, maxRunsPerRound: 8, maxTotalRuns: 40, maxSimulations: 4, maxConcurrentSeries: 2 };
  const validBudget = validateFollowUpBudget({ maxRounds: 2, maxRunsPerRound: 4, maxTotalRuns: 8, maxSimulations: 2 }, controllerLimits);
  assert.equal(validBudget.maxTotalRuns, 8);

  assert.throws(
    () => validateFollowUpBudget({ maxRounds: 6, maxRunsPerRound: 4, maxTotalRuns: 8, maxSimulations: 2 }, controllerLimits),
    (err) => err.code === "BUDGET_EXCEEDED",
  );

  const okCheck = checkFollowUpLaunchBudget({ rounds: 2, runsPerRound: 2, evalRuns: 2, simulations: 2 }, validBudget);
  assert.equal(okCheck.allowed, true);
  const badCheck = checkFollowUpLaunchBudget({ rounds: 3, runsPerRound: 2, evalRuns: 2, simulations: 2 }, validBudget);
  assert.equal(badCheck.allowed, false);
  assert.equal(badCheck.code, "FOLLOWUP_BUDGET_EXCEEDED");

});

test("WatchStore expires before accepting a late completion and preserves last timely progress", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-late-"));
  const storePath = join(dir, "watches-state.json");
  try {
    const store = await WatchStore.open(storePath, SCOPE_A);
    const created = await store.createWatch({
      watchId: "watch-late-unattended",
      seriesId: "series-late",
      round: 1,
      pollIntervalMs: 250,
      timeoutMs: 1_000,
      stallMs: 5_000,
      mode: "unattended",
      unattendedOptIn: true,
      followUpBudget: { maxRounds: 1, maxRunsPerRound: 2, maxTotalRuns: 2, maxSimulations: 2 },
      now: 1_000,
    });
    assert.equal(created.deadlineAt, 2_000);

    // Timely pending progress before deadline
    const timely = await store.recordWatchObservation(
      "watch-late-unattended",
      makeProgressResponse({
        progressKey: "p-timely",
        complete: false,
        reason: "Training 1/2",
        observedAt: 1_500,
      }),
      { now: 1_500 },
    );
    assert.equal(timely.transitioned, false);
    assert.equal(timely.watch.lastObservation.progress.progressKey, "p-timely");

    // Late completion arriving at 3,000 ms (after 2,000 ms deadline) MUST emit watch_timeout, NOT round_completed
    const late = await store.recordWatchObservation(
      "watch-late-unattended",
      makeProgressResponse({
        progressKey: "p-late-complete",
        complete: true,
        reason: "Round 1 complete",
        observedAt: 3_000,
      }),
      { now: 3_000 },
    );
    assert.equal(late.transitioned, true);
    assert.equal(late.watch.status, "timed_out");
    assert.equal(late.event.kind, "watch_timeout");
    assert.equal(late.event.eventId, "evt:watch-late-unattended:watch_timeout");
    assert.equal(late.event.observation.progress.progressKey, "p-timely");
    assert.equal(late.event.observation.progress.complete, false);
    assert.equal(late.watch.lastObservation.progress.progressKey, "p-timely");
    assert.equal(store.listEvents({ watchId: "watch-late-unattended" }).total, 1);
    assert.equal(store.listEvents({ watchId: "watch-late-unattended", kind: "round_completed" }).total, 0);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("pollActiveWatch enforces deadline before polling, bounds poll timeoutMs, and expires slow polls promptly", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-poll-"));
  const storePath = join(dir, "watches-state.json");
  try {
    const store = await WatchStore.open(storePath, SCOPE_A);

    // 1. Watch already past deadline -> expires without starting any browser query
    const wPast = await store.createWatch({
      watchId: "watch-past-due",
      seriesId: "series-1",
      round: 1,
      pollIntervalMs: 250,
      timeoutMs: 1_000,
      stallMs: 5_000,
      now: 1_000,
    });
    let pastCalls = 0;
    const pastRes = await pollActiveWatch({
      watchStore: store,
      watch: wPast,
      now: () => 2_500,
      queryRoundProgress: async () => {
        pastCalls += 1;
        return makeProgressResponse({ complete: true, observedAt: 2_500 });
      },
    });
    assert.equal(pastCalls, 0, "must not start a browser query after watch deadline");
    assert.equal(pastRes.transitioned, true);
    assert.equal(pastRes.watch.status, "timed_out");
    assert.equal(pastRes.event.kind, "watch_timeout");

    // 2. Poll timeoutMs shrinks to remaining deadline and late completion is rejected
    await store.createWatch({
      watchId: "watch-bounded",
      seriesId: "series-1",
      round: 1,
      pollIntervalMs: 250,
      timeoutMs: 1_000,
      stallMs: 5_000,
      now: 1_000,
    });
    let clock = 1_400;
    const seenTimeouts = [];
    const r1 = await pollActiveWatch({
      watchStore: store,
      watch: store.getWatch("watch-bounded"),
      now: () => clock,
      queryRoundProgress: async (_params, { timeoutMs }) => {
        seenTimeouts.push(timeoutMs);
        clock = 1_450;
        return makeProgressResponse({ progressKey: "p1", complete: false, reason: "Pending 1/2", observedAt: 1_450 });
      },
    });
    assert.equal(r1.transitioned, false);

    clock = 1_800;
    const r2 = await pollActiveWatch({
      watchStore: store,
      watch: store.getWatch("watch-bounded"),
      now: () => clock,
      queryRoundProgress: async (_params, { timeoutMs }) => {
        seenTimeouts.push(timeoutMs);
        clock = 2_300; // finishes after 2,000 ms deadline
        return makeProgressResponse({ progressKey: "p2", complete: true, reason: "Late complete", observedAt: 2_300 });
      },
    });
    assert.deepEqual(seenTimeouts, [600, 200]);
    assert.equal(r2.transitioned, true);
    assert.equal(r2.watch.status, "timed_out");
    assert.equal(r2.event.kind, "watch_timeout");
    assert.equal(r2.event.observation.progress.progressKey, "p1");
    assert.equal(r2.event.observation.progress.complete, false);
    assert.equal(r2.watch.interveningDisconnect, false);

    // 3. Real-time slow poll is raced against remaining deadline and expires promptly
    const realStart = Date.now();
    await store.createWatch({
      watchId: "watch-slow-real",
      seriesId: "series-1",
      round: 1,
      pollIntervalMs: 250,
      timeoutMs: 1_000,
      stallMs: 5_000,
      now: realStart - 880, // ~120ms remaining
    });
    const slowRes = await pollActiveWatch({
      watchStore: store,
      watch: store.getWatch("watch-slow-real"),
      queryRoundProgress: async () => {
        await new Promise((resolve) => setTimeout(resolve, 900));
        return makeProgressResponse({ complete: true });
      },
    });
    const elapsed = Date.now() - realStart;
    assert.equal(slowRes.transitioned, true);
    assert.equal(slowRes.watch.status, "timed_out");
    assert.equal(slowRes.event.kind, "watch_timeout");
    assert.ok(elapsed < 600, `expected prompt deadline expiry near 120ms, took ${elapsed}ms`);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("WatchStore resets connected stall clock on reopen while retaining deadline and last timely evidence", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-reopen-stall-"));
  const storePath = join(dir, "watches-state.json");
  try {
    const store1 = await WatchStore.open(storePath, SCOPE_A);
    await store1.createWatch({
      watchId: "watch-reopen-stall",
      seriesId: "series-stall",
      round: 1,
      pollIntervalMs: 500,
      timeoutMs: 60_000,
      stallMs: 5_000,
      now: 1_000,
    });

    // Record connected pending progress at 2,000 ms
    const obs1 = await store1.recordWatchObservation(
      "watch-reopen-stall",
      makeProgressResponse({ progressKey: "k-pending", observedAt: 2_000 }),
      { now: 2_000 },
    );
    assert.equal(obs1.transitioned, false);
    assert.equal(obs1.watch.connectedObservations, 1);
    assert.equal(obs1.watch.lastConnectedProgressAt, 2_000);
    assert.equal(obs1.watch.interveningDisconnect, false);

    // Reopen watch store (simulating daemon stopped across > stallMs)
    const store2 = await WatchStore.open(storePath, SCOPE_A);
    const recovered = store2.getWatch("watch-reopen-stall");
    assert.equal(recovered.status, "active");
    assert.equal(recovered.deadlineAt, 61_000);
    assert.equal(recovered.lastObservation.progress.progressKey, "k-pending");
    assert.equal(recovered.connectedObservations, 0);
    assert.equal(recovered.lastConnectedProgressAt, null);
    assert.equal(recovered.interveningDisconnect, true);

    // First fresh connected observation at 9,000 ms with same progress MUST NOT stall; starts new window
    const obs2 = await store2.recordWatchObservation(
      "watch-reopen-stall",
      makeProgressResponse({ progressKey: "k-pending", observedAt: 9_000 }),
      { now: 9_000 },
    );
    assert.equal(obs2.transitioned, false);
    assert.equal(obs2.event, null);
    assert.equal(obs2.watch.status, "active");
    assert.equal(obs2.watch.connectedObservations, 1);
    assert.equal(obs2.watch.lastConnectedProgressAt, 9_000);

    // 4,000 ms of connected no-progress (13,000 ms) is still below 5,000 ms threshold
    const obs3 = await store2.recordWatchObservation(
      "watch-reopen-stall",
      makeProgressResponse({ progressKey: "k-pending", observedAt: 13_000 }),
      { now: 13_000 },
    );
    assert.equal(obs3.transitioned, false);
    assert.equal(obs3.watch.status, "active");
    assert.equal(obs3.watch.connectedObservations, 2);

    // 5,000 ms of connected no-progress (14,000 ms) detects the genuine connected stall
    const obs4 = await store2.recordWatchObservation(
      "watch-reopen-stall",
      makeProgressResponse({ progressKey: "k-pending", observedAt: 14_000 }),
      { now: 14_000 },
    );
    assert.equal(obs4.transitioned, true);
    assert.equal(obs4.watch.status, "stalled");
    assert.equal(obs4.event.kind, "round_stalled");
    assert.equal(store2.listEvents({ watchId: "watch-reopen-stall" }).total, 1);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});
