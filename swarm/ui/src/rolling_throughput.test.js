import assert from "node:assert/strict";
import test from "node:test";
import { formatThroughput } from "./metrics.js";
import { rollingThroughput } from "./rolling_throughput.js";

test("60-second per-slot rates stay positive between 28-second campaign completions", () => {
  let now = 0;
  const { complete, rates } = rollingThroughput(2, () => now);
  assert.deepEqual(rates(), [0, 0]);

  now = 28_000;
  complete(0, 1);
  assert.deepEqual(rates(), [17, 0]);
  assert.equal(formatThroughput(rates()[0] / 1000), "0.02");

  now = 56_000;
  assert.deepEqual(rates(), [17, 0]);
  complete(0, 1);
  complete(1, 60);
  assert.deepEqual(rates(), [33, 1000]);

  now = 84_000;
  complete(0, 1);
  assert.deepEqual(rates(), [50, 1000]);
  now = 88_000;
  assert.deepEqual(rates(), [33, 1000]);
  now = 116_000;
  assert.deepEqual(rates(), [17, 0]);
  now = 144_000;
  assert.deepEqual(rates(), [0, 0]);
});
