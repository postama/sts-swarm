import assert from "node:assert/strict";
import test from "node:test";
import { createWakeLockController, shouldHoldWakeLock } from "./wake_lock.js";

function experiment({ series = "a", phase = "train", round = 1, rounds = 1, evalRuns = 0,
  status = "active", chunks = 0, training } = {}) {
  return {
    manifest: { series_id: series, phase, round, rounds, eval_runs: evalRuns, chunk_count: 2 },
    lifecycle: { status }, results: Array.from({ length: chunks }, () => ({})), training,
  };
}

test("active training and evaluation chunks keep the series in progress", () => {
  for (const phase of ["train", "eval"]) {
    const experiments = [experiment({ phase, chunks: 1 })];
    assert.equal(shouldHoldWakeLock({ workers: 2, experiments }), true);
  }
});

test("completed training chunks keep peers awake through the training, eval and next-round gaps", () => {
  const untrained = experiment({ chunks: 2 });
  const waitForEval = experiment({ chunks: 2, training: {}, evalRuns: 2 });
  const waitForRound = experiment({ chunks: 2, training: {}, rounds: 2 });
  for (const entry of [untrained, waitForEval, waitForRound]) {
    assert.equal(shouldHoldWakeLock({ workers: 1, experiments: [entry] }), true);
  }
  const oldEval = experiment({ phase: "eval", chunks: 2 });
  const otherEval = experiment({ phase: "eval", series: "b", round: 2, chunks: 2 });
  const current = experiment({ round: 2, rounds: 2, chunks: 2, training: {}, evalRuns: 2 });
  assert.equal(shouldHoldWakeLock({ workers: 1, experiments: [oldEval, otherEval, current] }), true);
  assert.equal(shouldHoldWakeLock({ workers: 1, experiments: [oldEval, experiment({ phase: "eval", round: 2, chunks: 2 }), current] }), false);
  assert.equal(shouldHoldWakeLock({ workers: 1, experiments: [waitForRound, experiment({ round: 2, rounds: 2, chunks: 2, training: {} })] }), false);
});

test("completed, paused and canceled series allow sleep", () => {
  const completed = experiment({ chunks: 2, training: {}, evalRuns: 2 });
  const paused = experiment({ status: "paused" });
  const cases = [
    [],
    [experiment({ chunks: 2, training: {} })],
    [completed, experiment({ phase: "eval", chunks: 2 })],
    [completed, experiment({ phase: "eval", status: "paused" })],
    [paused],
    [experiment({ status: "paused", chunks: 2, rounds: 2 })],
    [experiment({ chunks: 2, training: {}, rounds: 2 }), experiment({ status: "paused", round: 2, rounds: 2 })],
    [experiment(), experiment({ phase: "eval", status: "canceled" })],
  ];
  for (const experiments of cases) {
    assert.equal(shouldHoldWakeLock({ canSign: true, workers: 2, experiments }), false);
  }
  assert.equal(shouldHoldWakeLock({ canSign: true, workers: 1, experiments: [experiment({ status: "canceled" }), experiment({ series: "b" })] }), true);
});

test("wake lock follows the peer's role and local worker activity", () => {
  const experiments = [experiment()];
  const slots = [{ status: "Running" }];
  assert.equal(shouldHoldWakeLock({ canSign: true, experiments }), true);
  assert.equal(shouldHoldWakeLock({ canSign: true, trainingActive: true }), true);
  assert.equal(shouldHoldWakeLock({ workers: 2, slots }), true);
  assert.equal(shouldHoldWakeLock({ initializing: true, experiments }), true);
  assert.equal(shouldHoldWakeLock({ workers: 2, slots: [{ status: "Ready" }, { status: "Booting" }] }), false);
  assert.equal(shouldHoldWakeLock({ workers: 0, slots, experiments, trainingActive: true }), false);
  assert.equal(shouldHoldWakeLock({ canSign: true, workers: 0, experiments }), true);
});

test("stale training retry text lets admins sleep after a series pauses or is canceled", () => {
  for (const status of ["paused", "canceled"]) {
    const report = {
      canSign: true, trainingActive: false, trainingStatus: "Round 1 will retry",
      experiments: [experiment({ status, chunks: 2, rounds: 2 })],
    };
    assert.equal(shouldHoldWakeLock(report), false);
  }
});

test("locked, clearing and missing reports never request a wake lock", () => {
  const working = { canSign: true, trainingActive: true, workers: 1, experiments: [experiment()] };
  assert.equal(shouldHoldWakeLock({ ...working, locked: true }), false);
  assert.equal(shouldHoldWakeLock({ ...working, clearingCache: true }), false);
  assert.equal(shouldHoldWakeLock(), false);
});

class Sentinel extends EventTarget {
  released = false;

  async release() {
    this.released = true;
    this.dispatchEvent(new Event("release"));
  }
}

function browser(request = async () => new Sentinel()) {
  const document = new EventTarget();
  document.visibilityState = "visible";
  const requests = [];
  const changes = [];
  const navigator = { wakeLock: { request(type) { requests.push(type); return request(); } } };
  const controller = createWakeLockController({ navigator, document, onChange: (status) => changes.push(status) });
  function visibility(state) {
    document.visibilityState = state;
    document.dispatchEvent(new Event("visibilitychange"));
  }
  return { controller, requests, changes, visibility };
}

test("acquires, releases and reports status transitions", async () => {
  const sentinel = new Sentinel();
  const { controller, requests, changes } = browser(async () => sentinel);
  assert.equal(controller.status(), "idle");
  await controller.sync(true);
  assert.equal(controller.status(), "active");
  assert.deepEqual(requests, ["screen"]);
  await controller.sync(false);
  assert.equal(sentinel.released, true);
  assert.deepEqual(changes, ["active", "idle"]);
});

test("recovers from a rejected release and ignores late events from the old sentinel", async () => {
  const first = new Sentinel();
  first.release = async () => { throw new Error("Release failed"); };
  const second = new Sentinel();
  const sentinels = [first, second];
  const { controller, requests, changes } = browser(async () => sentinels.shift());

  await controller.sync(true);
  await controller.sync(false);
  assert.equal(controller.status(), "idle");
  await controller.sync(true);
  first.dispatchEvent(new Event("release"));
  assert.equal(controller.status(), "active");
  await controller.sync(false);

  assert.equal(second.released, true);
  assert.deepEqual(requests, ["screen", "screen"]);
  assert.deepEqual(changes, ["active", "idle", "active", "idle"]);
});

test("shares an in-flight request across repeated updates", async () => {
  const { promise, resolve } = Promise.withResolvers();
  const { controller, requests } = browser(() => promise);
  const first = controller.sync(true);
  await Promise.resolve();
  const second = controller.sync(true);
  resolve(new Sentinel());
  await Promise.all([first, second]);
  assert.deepEqual(requests, ["screen"]);
  assert.equal(controller.status(), "active");
  await controller.destroy();
});

test("releases a late sentinel after work stops or the controller is destroyed", async () => {
  for (const cancel of [(controller) => controller.sync(false), (controller) => controller.destroy()]) {
    const { promise, resolve } = Promise.withResolvers();
    const { controller, requests, changes } = browser(() => promise);
    const starting = controller.sync(true);
    await Promise.resolve();
    const stopping = cancel(controller);
    const sentinel = new Sentinel();
    resolve(sentinel);
    await Promise.all([starting, stopping]);
    assert.deepEqual(requests, ["screen"]);
    assert.equal(sentinel.released, true);
    assert.equal(controller.status(), "idle");
    assert.deepEqual(changes, []);
  }
});

test("clears a browser-revoked lock and reacquires on return to the visible tab", async () => {
  const first = new Sentinel();
  const second = new Sentinel();
  const sentinels = [first, second];
  const { controller, visibility, requests, changes } = browser(async () => sentinels.shift());
  visibility("hidden");
  await controller.sync(true);
  assert.deepEqual(requests, []);
  visibility("visible");
  await new Promise(setImmediate);
  assert.equal(controller.status(), "active");
  await first.release();
  assert.equal(controller.status(), "idle");
  visibility("hidden");
  visibility("visible");
  await new Promise(setImmediate);
  assert.deepEqual(requests, ["screen", "screen"]);
  assert.deepEqual(changes, ["active", "idle", "active"]);
  await controller.destroy();
  assert.equal(second.released, true);
  visibility("visible");
  await new Promise(setImmediate);
  assert.equal(requests.length, 2);
});

test("handles unsupported browsers and retries denied requests when visibility changes", async () => {
  const unsupported = createWakeLockController({});
  await unsupported.sync(true);
  await unsupported.destroy();
  assert.equal(unsupported.status(), "unsupported");

  let denied = true;
  const { controller, visibility, requests } = browser(async () => {
    if (denied) throw new DOMException("Low battery", "NotAllowedError");
    return new Sentinel();
  });
  await controller.sync(true);
  assert.equal(controller.status(), "blocked");
  await controller.sync(true);
  assert.deepEqual(requests, ["screen"]);
  denied = false;
  visibility("hidden");
  visibility("visible");
  await new Promise(setImmediate);
  assert.equal(controller.status(), "active");
  await controller.destroy();
});
