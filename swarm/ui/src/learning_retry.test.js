import assert from "node:assert/strict";
import test from "node:test";
import { deferAdvance, resetAdvance } from "./learning_retry.js";

test("a missing series backs off independently and reconnect makes it immediately eligible", () => {
  const blocked = {};
  const ready = {};
  const now = 1_000_000;
  for (const delay of [5000, 10_000, 20_000, 40_000, 80_000, 160_000, 300_000, 300_000]) {
    deferAdvance(blocked, now, "Waiting for experience");
    assert.equal(blocked.nextAdvanceAt, now + delay);
    assert.equal(blocked.advanceStatus, "Waiting for experience");
    assert.equal([blocked, ready].find((run) => now >= (run.nextAdvanceAt ?? 0)), ready);
  }
  resetAdvance(blocked);
  assert.equal(blocked.nextAdvanceAt, 0);
  assert.equal(blocked.advanceStatus, undefined);
  deferAdvance(blocked, now, "Waiting again");
  assert.equal(blocked.nextAdvanceAt, now + 5000);
});
