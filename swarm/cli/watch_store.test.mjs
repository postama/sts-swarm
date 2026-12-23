import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { validateIpcRequest } from "./ipc.mjs";
import {
  checkFollowUpLaunchBudget,
  deriveFollowUpRequestId,
  validateFollowUpBudget,
  WatchStore,
} from "./watch_store.mjs";

const SCOPE_A = {
  origin: "http://127.0.0.1:8787",
  room: "main",
  admin: "a".repeat(64),
  engineVersion: "e".repeat(64),
};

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
      consumerId: "test-consumer-1",
      now: 9_000,
    });
    assert.equal(d1.created, true);
    assert.equal(d1.idempotentReplay, false);
    assert.equal(d1.decision.executionState, "recorded");

    // Exact replay is idempotent
    const dReplay = await store.recordDecision({
      eventId: stalled.event.eventId,
      watchId: "watch-stall",
      action: "recommend",
      summary: "Check worker connectivity and retry.",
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

    // Derived follow-up requestId is deterministic and valid
    const req1 = deriveFollowUpRequestId("watch-1", "evt:watch-1:round_completed");
    const req2 = deriveFollowUpRequestId("watch-1", "evt:watch-1:round_completed");
    assert.equal(req1, req2);
    assert.match(req1, /^followup-[0-9a-f]{24}$/);
  } finally {
    await rm(dir, { recursive: true, force: true });
  }
});

test("follow-up budget and IPC validation enforce unattended opt-in and bounds", () => {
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

  // Unattended watch without unattendedOptIn: true is rejected at IPC validation
  assert.throws(
    () => validateIpcRequest(JSON.stringify({
      action: "watches.create",
      params: {
        seriesId: "s1",
        round: 1,
        mode: "unattended",
        followUpBudget: validBudget,
      },
    })),
    (err) => err.code === "UNATTENDED_OPT_IN_REQUIRED",
  );

  // Unattended watch with opt-in and budget passes IPC validation
  const req = validateIpcRequest(JSON.stringify({
    action: "watches.create",
    params: {
      seriesId: "s1",
      round: 1,
      mode: "unattended",
      unattendedOptIn: true,
      followUpBudget: validBudget,
    },
  }));
  assert.equal(req.action, "watches.create");
  assert.equal(req.params.unattendedOptIn, true);
});
