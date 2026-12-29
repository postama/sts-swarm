import assert from "node:assert/strict";
import { mkdir, mkdtemp, readdir, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { checkFollowUpLaunchBudget, WatchLedger, validateFollowUpBudget } from "./watch_ledger.mjs";
import { sendRoundWaitRequest, validateIpcParams } from "./ipc.mjs";

const scope = { origin: "http://127.0.0.1:8787", room: "main", admin: "a".repeat(64), engineVersion: "e".repeat(64) };
const budget = { maxRounds: 2, maxRunsPerRound: 4, maxTotalRuns: 8, maxSimulations: 2 };

test("watch ledger persists scoped OTP settlements and idempotent decisions", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-ledger-"));
  const file = join(dir, "watches-state.json");
  try {
    const ledger = await WatchLedger.open(file, scope);
    await ledger.createWatch({ watchId: "w1", seriesId: "s1", round: 1, now: 100 });
    const settled = await ledger.applyAuthoritativeWatch({ id: "w1", status: "completed", kind: "durable", reason: "done", progress: { complete: true } }, { settled: true, now: 200 });
    assert.equal(settled.event.eventId, "evt:w1:round_completed");
    const replay = await ledger.applyAuthoritativeWatch({ id: "w1", status: "completed", kind: "durable" }, { settled: true, now: 201 });
    assert.equal(replay.event, null);
    const decision = await ledger.recordDecision({ eventId: "evt:w1:round_completed", action: "recommend", summary: "review" });
    assert.equal(decision.created, true);
    assert.equal((await ledger.recordDecision({ eventId: "evt:w1:round_completed", action: "recommend", summary: "review" })).idempotentReplay, true);
    await assert.rejects(
      () => ledger.recordDecision({ eventId: "evt:w1:round_completed", action: "dismiss" }),
      (error) => error.code === "DECISION_EXISTS",
    );
    await assert.rejects(
      () => ledger.recordDecision({ eventId: "evt:w1:round_completed", watchId: "other", action: "recommend", summary: "review" }),
      (error) => error.code === "WATCH_MISMATCH",
    );

    await ledger.createWatch({ watchId: "w2", seriesId: "s1", round: 2, now: 90 });
    const statusPayload = { observedAt: 100, connection: { state: "synced" }, sync: { synced: true }, coverage: { state: "live" } };
    await ledger.applyAuthoritativeWatch({ id: "w2", kind: "durable", status: "active", connectivity: "synced", lastObservationAt: 100, lastObservationConnectivity: "synced", lastObservation: { complete: false, reason: "last timely progress" } }, { statusPayload, now: 100 });
    const timeout = await ledger.applyAuthoritativeWatch({ id: "w2", kind: "durable", status: "timed_out", reason: "deadline", lastObservation: { complete: false, reason: "last timely progress" }, lastObservationAt: 100, lastObservationConnectivity: "synced", lastDisconnectAt: 300, lastDisconnectReason: "closed" }, { settled: true, statusPayload, now: 300 });
    assert.equal(timeout.watch.lastObservation.progress.reason, "last timely progress");
    assert.equal(timeout.watch.lastObservation.observedAt, 100);
    assert.equal(timeout.watch.lastObservation.connectionState, "synced");
    assert.equal(timeout.watch.lastDisconnectAt, 300);
    assert.equal(timeout.watch.lastDisconnectReason, "closed");
    assert.equal(timeout.event.observation.progress.reason, "last timely progress");
    assert.equal(timeout.event.observation.observedAt, 100);
    assert.equal(timeout.event.observation.connectionState, "synced");

    await ledger.createWatch({ watchId: "same-ms", seriesId: "s1", round: 3, now: 90 });
    await ledger.applyAuthoritativeWatch({ id: "same-ms", status: "active", lastObservationAt: 500,
      lastObservation: { progressKey: "pending", complete: false } }, { now: 500 });
    const completed = await ledger.applyAuthoritativeWatch({ id: "same-ms", status: "completed",
      lastObservationAt: 500, lastObservation: { progressKey: "complete", complete: true } }, { settled: true, now: 501 });
    assert.equal(completed.watch.lastObservation.progress.progressKey, "complete");
    assert.equal(completed.watch.lastObservation.progress.complete, true);

    const reopened = await WatchLedger.open(file, scope);
    assert.equal(reopened.getWatch("w1").status, "completed");
    await assert.rejects(() => WatchLedger.open(file, { ...scope, room: "other" }), (error) => error.code === "SCOPE_MISMATCH");
  } finally { await rm(dir, { recursive: true, force: true }); }
});

test("removeWatch restores in-memory state when persistence fails", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-remove-failure-"));
  const target = join(dir, "watches-state.json");
  const watch = { watchId: "w", status: "active" };
  try {
    await mkdir(target);
    const ledger = new WatchLedger(target, { version: 1, scope, watches: { w: watch }, events: {} });
    await assert.rejects(() => ledger.removeWatch("w"), (error) => error.code === "WATCH_STORE_FAILURE");
    assert.deepEqual(ledger.getWatch("w"), watch);
  } finally { await rm(dir, { recursive: true, force: true }); }
});

test("ledger wraps atomic persistence failures as WATCH_STORE_FAILURE", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-ledger-failure-"));
  const target = join(dir, "watches-state.json");
  try {
    await mkdir(target);
    const ledger = new WatchLedger(target, { version: 1, scope, watches: {}, events: {} });
    await assert.rejects(() => ledger.persist(), (error) => error.code === "WATCH_STORE_FAILURE");
    assert.deepEqual(await readdir(target), []);
  } finally { await rm(dir, { recursive: true, force: true }); }
});

test("watches.create IPC enforces unattended opt-in and rejects obsolete polling fields", () => {
  const params = { seriesId: "s1", round: 1, mode: "unattended", followUpBudget: budget };
  assert.throws(() => validateIpcParams("watches.create", params), (error) => error.code === "UNATTENDED_OPT_IN_REQUIRED");
  assert.throws(() => validateIpcParams("watches.create", { seriesId: "s1", round: 1, pollIntervalMs: 250 }), (error) => error.code === "BAD_REQUEST");
});

test("budget events deduplicate and follow-up limits are bounded", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-budget-"));
  try {
    const ledger = await WatchLedger.open(join(dir, "watches-state.json"), scope);
    assert.equal(validateFollowUpBudget(budget).maxRounds, 2);
    assert.equal(checkFollowUpLaunchBudget({ rounds: 1, runsPerRound: 2, evalRuns: 1, simulations: 1 }, budget).allowed, true);
    const args = { requestId: "req1", operation: "launch", violation: { message: "too much" } };
    assert.equal((await ledger.recordBudgetRejection(args)).created, true);
    assert.equal((await ledger.recordBudgetRejection(args)).created, false);
    assert.equal(ledger.getEvent("evt:budget:req1").kind, "budget_rejected");
  } finally { await rm(dir, { recursive: true, force: true }); }
});

test("round wait IPC validates and returns disconnect fallback", async () => {
  const params = { seriesId: "s1", round: 1, timeoutMs: 1000, stallMs: 500 };
  assert.deepEqual(validateIpcParams("rounds.wait", params), params);
  const response = await sendRoundWaitRequest(join(tmpdir(), `missing-spire-${process.pid}.sock`), params);
  assert.equal(response.error.code, "DISCONNECTED");
  assert.equal(response.wait.status, "disconnected");
});


test("concurrent watch ledger mutations serialize without losing watch or event updates", async () => {
  const dir = await mkdtemp(join(tmpdir(), "spire-watch-ledger-concurrent-"));
  try {
    const ledger = await WatchLedger.open(join(dir, "watches-state.json"), scope);
    await Promise.all(Array.from({ length: 12 }, (_, index) => ledger.createWatch({
      watchId: `parallel-${index}`, seriesId: "s", round: index + 1, now: 100 + index,
    })));
    await Promise.all(Array.from({ length: 12 }, (_, index) => ledger.recordBudgetRejection({
      requestId: `parallel-req-${index}`, operation: "launch", violation: { message: "over budget" }, now: 200 + index,
    })));
    await ledger.flush();
    assert.equal(ledger.listWatches({ limit: 100 }).total, 12);
    assert.equal(ledger.listEvents({ limit: 100 }).total, 12);
    const reopened = await WatchLedger.open(join(dir, "watches-state.json"), scope);
    assert.equal(reopened.listWatches({ limit: 100 }).total, 12);
    assert.equal(reopened.listEvents({ limit: 100 }).total, 12);
  } finally { await rm(dir, { recursive: true, force: true }); }
});
