import test from "node:test";
import assert from "node:assert/strict";
import { completedEvaluation, defaultEvaluationPair, pairEvaluations, pairedMetrics, floorDistribution } from "./evaluation_pairs.js";

function evaluation(round, floors, overrides) {
  const manifest = { id: `series:${round}:eval`, series_id: "series", round, engine_version: "engine",
    phase: "eval", workload: "campaign_self_play", character: "all", ascension: 0, simulations: 1,
    start_seed: 1000000, eval_start_seed: 1000000, eval_runs: 3, chunk_count: 3, chunk_size: 1, ...overrides };
  return { manifest, results: floors.map((total_floors, chunk_index) => ({ chunk_index,
    summary: { count: 1, total_floors, wins: Number(total_floors === 20), act_ii: Number(total_floors >= 8), act_iii: 0 },
  })) };
}

test("pairs seed and character independently of result arrival order", () => {
  const a = evaluation(1, [5, 4, 9]);
  const b = evaluation(2, [20, 4, 8]);
  b.results.reverse();
  const pairs = pairEvaluations(a, b);
  assert.deepEqual(pairs.map(({ seed, character, delta }) => [seed, character, delta]), [
    [1000000, "ironclad", 15], [1000001, "silent", 0], [1000002, "defect", -1],
  ]);
  assert.deepEqual(pairedMetrics(pairs).slice(0, 3).map(({ a, b, deltaUnit }) => [a, b, deltaUnit]),
    [[6, 32 / 3, ""], [0, 100 / 3, " pp"], [100 / 3, 200 / 3, " pp"]]);
  assert.equal(pairedMetrics(pairs)[1].delta, 100 / 3);
  assert.deepEqual(floorDistribution(pairs), [{ delta: -1, count: 1 }, { delta: 0, count: 1 }, { delta: 15, count: 1 }]);
  assert.deepEqual(pairEvaluations(b, a).map(({ delta }) => delta), [-15, 0, 1]);
  assert.equal(pairedMetrics(pairs.slice(0, 1))[1].delta, 100);
  assert.equal(pairedMetrics([])[0].delta, null);
});

test("rejects incompatible or incomplete rounds and picks the latest compatible rounds", () => {
  const a = evaluation(1, [1, 2, 3]);
  const b = evaluation(2, [1, 2, 3]);
  assert.equal(completedEvaluation(undefined), false);
  assert.equal(completedEvaluation({ ...a, results: a.results.slice(1) }), false);
  assert.equal(completedEvaluation({ ...a, results: [a.results[0], ...a.results.slice(0, 2)] }), false);
  for (const override of [{ phase: "train" }, { engine_version: "old" }, { engine_version: undefined }, { character: "silent" },
    { ascension: 1 }, { series_id: "other" }, { eval_runs: 0 }, { simulations: 2 },
    { start_seed: 200, eval_start_seed: 200 }]) {
    assert.deepEqual(pairEvaluations(a, evaluation(3, [1, 2, 3], override)), []);
  }
  const c = evaluation(3, [1, 2, 3]);
  assert.deepEqual(defaultEvaluationPair([a, b, c]), [b, c]);
  assert.deepEqual(defaultEvaluationPair([a, b, c], a), [a, c]);
  assert.deepEqual(defaultEvaluationPair([a, b, c, evaluation(4, [1, 2, 3], { engine_version: "old" })]), [b, c]);
});
