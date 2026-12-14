import assert from "node:assert/strict";
import test from "node:test";
import { launchIssue, launchWorkload } from "./experiment_launch.js";

test("workload repeats both training and held-out runs each round", () => {
  assert.deepEqual(launchWorkload(3, 8, 8), { training: 24, heldOut: 24, total: 48 });
  assert.deepEqual(launchWorkload(2, 5, 0), { training: 10, heldOut: 0, total: 10 });
  assert.equal(launchWorkload(undefined, 8, 8), undefined);
});

test("validation identifies the field for incompatible heads and invalid seed ranges", () => {
  const config = { start_seed: 101, chunk_count: 8, rounds: 3, width: 16, heads: 2, eval_runs: 8, eval_start_seed: 125 };
  assert.equal(launchIssue(config), undefined);
  assert.equal(launchIssue({ ...config, heads: 3 })[0], "heads");
  assert.equal(launchIssue({ ...config, start_seed: Number.MAX_SAFE_INTEGER })[0], "seed");
  assert.equal(launchIssue({ ...config, eval_start_seed: Number.MAX_SAFE_INTEGER })[0], "eval-start-seed");
  assert.match(launchIssue({ ...config, eval_start_seed: 124 })[1], /101–124/);
  assert.equal(launchIssue({ ...config, eval_start_seed: 124, eval_runs: 0 }), undefined);
});
