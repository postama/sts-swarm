import assert from "node:assert/strict";
import test from "node:test";
import { highlightedRuns, performanceReading, seriesWork } from "./experiment_research.js";
import { evalAvailable, groupSeries, seriesTitle } from "./metrics.js";

const run = (id, overrides = {}, results = []) => ({
  manifest: { id, series_id: id, character: "silent", ascension: 7, phase: "train", round: 1, rounds: 2,
    start_seed: 101, chunk_count: 3, ...overrides },
  lifecycle: { status: "active" }, results,
});
const result = (index, floors, wins = 0) => ({
  chunk_index: index, summary: { count: 1, wins, losses: 1 - wins, truncated: 0, total_floors: floors },
});

test("series identity prefers a name and disambiguates otherwise identical series", () => {
  assert.equal(seriesTitle(run("x", { label: " Replay study " }).manifest), "Replay study");
  assert.equal(seriesTitle(run("x", { character: "all", ascension: 0 }).manifest), "All characters · Ascension 0");
  const groups = groupSeries([run("a"), run("b"), run("c", { ascension: 1 })]);
  assert.deepEqual(groups.map(({ label }) => label),
    ["Silent · Ascension 7 · a", "Silent · Ascension 7 · b", "Silent · Ascension 1"]);
});

test("performance gives the observed change and distinguishes missing and single samples", () => {
  assert.equal(performanceReading([], "total_floors"), undefined);
  const first = { y: 3, round: 1, sampleCount: 2 };
  const second = { y: 4.125, round: 2, sampleCount: 8 };
  assert.equal(performanceReading([first], "total_floors").delta, undefined);
  assert.deepEqual(performanceReading([first, second], "total_floors"), {
    latest: second, previous: first, value: "4.1", previousValue: "3.0", delta: 1.1,
  });
  assert.equal(evalAvailable(groupSeries([run("a", { phase: "eval", chunk_count: 1 }, [result(0, 3)])])), false);
});

test("run highlights are selective, distinct, and link to the actual evaluation manifest and seed", () => {
  const training = run("a", { character: "all" }, [result(0, 4), result(1, 1), result(2, 3)]);
  const evaluation = run("eval-a", { series_id: "a", phase: "eval", character: "all", start_seed: 1000 }, [result(0, 12, 1)]);
  const [group] = groupSeries([training, evaluation]);
  assert.deepEqual(highlightedRuns(group.rounds).map(({ label, manifest, character, seed }) =>
    [label, manifest.id, character, seed]), [["Winning run", "eval-a", "ironclad", 1000], ["Early defeat", "a", "defect", 102]]);
  assert.deepEqual(highlightedRuns(groupSeries([run("empty")])[0].rounds), []);
  assert.equal(highlightedRuns(groupSeries([evaluation])[0].rounds).length, 1);
});

test("workload separates active model training and pending evaluation from run counts", () => {
  const [group] = groupSeries([run("a", {}, [result(0, 2), result(1, 3), result(2, 4)])]);
  const training = seriesWork({ ...group, row: { status: "Training" } }, "a");
  assert.equal(training.trainingActive, true);
  assert.equal(training.phase, "Model training");
  const pending = seriesWork({ ...group, row: { status: "Awaiting eval" } });
  assert.equal(pending.preparingEvaluation, true);
  assert.equal(pending.round, 1);
});
