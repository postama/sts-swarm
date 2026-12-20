import assert from "node:assert/strict";
import test from "node:test";
import {
  ascensionsFor, comparisonData, evalAvailable, filterExperiments, formatElapsed, groupSeries, overlayData,
  trainingLosses,
} from "./metrics.js";

function round(series, number, {
  ascension = 2, phase = "train", createdAt = 1000, completedAt,
  chunkCount = 2, wins = 1, hp = 8, label, pending = false, evalRuns = 2, rounds = 2,
} = {}) {
  const isEval = phase === "eval";
  return {
    manifest: {
      id: `${series}:${number}${isEval ? ":eval" : ""}`, series_id: series, round: number, rounds,
      workload: "campaign_self_play", phase, ascension, created_at: createdAt, label, width: 20, layers: 2, heads: 4,
      learning_rate: 0.002, simulations: 1, eval_runs: evalRuns, eval_start_seed: 1000,
      chunk_size: 1, chunk_count: chunkCount,
    },
    lifecycle: { status: "active" },
    results: Array.from({ length: pending ? 1 : chunkCount }, (_, i) => ({
      summary: {
        count: 1, wins: Number(i < wins), losses: Number(i >= wins), truncated: 0, hp, decisions: 50,
        act_ii: 1, act_iii: Number(i === 0), total_floors: 16 + 2 * i,
        combats: 5, combat_wins: 4, combat_hp: 30, combat_deck_size: 80, card_claims: 4, card_skips: 1,
      },
    })),
    training: completedAt == null ? undefined : {
      completed_at: completedAt, epochs: [[0.3], [0.2]],
      strategic_epochs: [[-0.1]],
    },
  };
}

test("a skipped Strategic phase leaves the Tactical loss visible and chartable", () => {
  const first = round("campaign", 1, { completedAt: 2000 });
  const second = round("campaign", 2, { completedAt: 3000 });
  second.training.strategic_epochs = [];

  assert.deepEqual(trainingLosses(second.training), [["Strategic loss", null], ["Tactical loss", 0.2]]);
  const groups = groupSeries([first, second]);
  const tactical = overlayData(groups, "tactical_loss", "training", "runs");
  assert.deepEqual(tactical[0].data.map(({ y }) => y), [0.2, 0.2]);
  assert.equal(tactical[0].data.at(-1).sampleCount, undefined);
  const strategic = overlayData(groups, "strategic_loss", "training", "runs");
  assert.deepEqual(strategic[0].data.map(({ y }) => y), [-0.1]);
});

test("Ascension defaults to the most recent launch and filters by level", () => {
  const samples = [
    round("new", 1, { ascension: 8, createdAt: 3000 }),
    round("old", 2, { createdAt: 5000 }), round("old", 1),
    round("campaign", 1, { ascension: 13 }),
  ];
  assert.deepEqual(ascensionsFor(samples), [8, 13, 2]);
  const selected = filterExperiments(samples, 8);
  const groups = groupSeries(selected);
  assert.deepEqual(overlayData(groups, "wins", "training", "runs").map(({ id }) => id), ["new"]);
  assert.deepEqual(comparisonData(groups, 8, []).rows.map(({ seriesId }) => seriesId), ["new"]);
});

test("overlays keep per-series cumulative training runs and signed elapsed times, switching the metric source", () => {
  const groups = groupSeries([
    round("fast", 2, { createdAt: 4000, completedAt: 5000, label: "Smaller" }),
    round("slow", 1, { createdAt: 2000, completedAt: 12_000, chunkCount: 3 }),
    round("fast", 1, { completedAt: 2500, label: "Smaller" }),
    round("fast", 1, { phase: "eval", wins: 2 }),
    round("fast", 2, { phase: "eval", pending: true }),
  ]);
  const points = (metric, source, axis) => overlayData(groups, metric, source, axis).map(({ data }) =>
    data.map(({ x, y }) => [x, y]));
  assert.equal(evalAvailable(groups), true);
  assert.deepEqual(points("wins", "training", "runs"), [[[2, 50], [4, 50]], [[3, 100 / 3]]]);
  assert.deepEqual(points("wins", "training", "elapsed"), [[[1.5, 50], [2.5, 50]], [[10, 100 / 3]]]);
  assert.deepEqual(points("wins", "eval", "runs"), [[[2, 100]]]);
  assert.deepEqual(points("wins", "eval", "elapsed"), [[[1.5, 100]]]);
  assert.deepEqual(points("tactical_loss", "eval", "elapsed"), []);
  assert.deepEqual(points("tactical_loss", "training", "elapsed"), [[[1.5, 0.2], [2.5, 0.2]], [[10, 0.2]]]);
  const [fast, slow] = overlayData(groups, "wins", "training", "runs");
  assert.equal(fast.label, "Smaller");
  assert.equal(slow.label, "Full-run self-play · Ascension 2");
  assert.notEqual(fast.borderColor, slow.borderColor);
  assert.deepEqual(fast.data[1].details, ["Round 2 of 2 · Training", "2 runs in this sample", "4 cumulative training runs · 2.5 s"]);
  assert.deepEqual([0.25, 80, 7170, null].map(formatElapsed), ["0.3 s", "1.3 min", "2 h", "—"]);
});

test("comparison aggregates by series and shows metrics only when the latest trained revision has completed eval", () => {
  const data = comparisonData(groupSeries([
    round("done", 1, { completedAt: 2000 }), round("done", 1, { phase: "eval", hp: 13, wins: 2 }),
    round("done", 2, { pending: true }),
    round("pending", 1, { completedAt: 3100 }), round("pending", 1, { phase: "eval" }),
    round("pending", 2, { completedAt: 11_000 }), round("pending", 2, { phase: "eval", pending: true }),
    round("disabled", 1, { evalRuns: 0, completedAt: 5000 }),
  ]), 2, []);
  const [done, pending, disabled] = data.rows;
  assert.equal(done.provenance.launchMode, "unavailable");
  assert.equal(done.provenance.ascension, 2);
  assert.equal(done.provenance.search.simulations, 1);
  const { provenance: _doneProvenance, ...doneSummary } = done;
  assert.deepEqual(doneSummary, {
    seriesId: "done", label: "Full-run self-play · Ascension 2 · done", latestRound: "done:2",
    config: { width: 20, layers: 2, heads: 4, learningRate: 0.002, simulations: 1, evalRuns: 2, evalStartSeed: 1000 },
    roundsCompleted: 1, roundsTotal: 2, runsCompleted: 3, runsTotal: 4, elapsedSeconds: 1,
    evalRound: 1, evalMetrics: { winPercent: 100, meanFloors: 17, actIIPercent: 100, actIIIPercent: 50 }, losses: [["Strategic loss", -0.1], ["Tactical loss", 0.2]], status: "Queued",
  });
  assert.equal(pending.evalMetrics, null);
  assert.equal(pending.evalRound, 2);
  assert.equal(pending.elapsedSeconds, 12.1);
  assert.equal(pending.status, "Eval queued");
  assert.equal(disabled.evalMetrics, null);
  assert.equal(disabled.config.evalStartSeed, null);

});

test("an extension updates series totals and accumulates only active training time", () => {
  const first = round("extended", 1, { createdAt: 1000, completedAt: 3000 });
  const second = round("extended", 2, { createdAt: 3000, completedAt: 4500 });
  const third = round("extended", 3, { rounds: 4, createdAt: 60_000, pending: true });
  const queued = groupSeries([third, first, second]);
  const [row] = comparisonData(queued, 2, []).rows;
  assert.equal(queued[0].manifest.rounds, 4);
  assert.equal(row.roundsCompleted, 2);
  assert.equal(row.roundsTotal, 4);
  assert.equal(row.runsTotal, 8);
  assert.equal(row.elapsedSeconds, 3.5);

  const groups = groupSeries([
    first, second, round("extended", 3, { rounds: 4, createdAt: 60_000, completedAt: 61_000 }),
    round("extended", 4, { rounds: 4, createdAt: 62_000, completedAt: 61_999 }),
    round("extended", 3, { rounds: 4, phase: "eval" }),
  ]);
  const [curve] = overlayData(groups, "wins", "training", "elapsed");
  assert.equal(curve.id, "extended");
  assert.deepEqual(curve.data.map(({ x }) => x), [2, 3.5, 4.5, 4.5]);
  assert.match(curve.data[0].details[0], /Round 1 of 4/);
  assert.equal(overlayData(groups, "wins", "eval", "elapsed")[0].data[0].x, 4.5);
});

test("elapsed overlays wait for timestamps and a matching training round", () => {
  const groups = groupSeries([
    round("missing", 2, { completedAt: 5000 }), round("missing", 2, { phase: "eval" }),
    round("active", 1, { pending: true }), round("eval-only", 1, { phase: "eval" }),
  ]);
  assert.deepEqual(overlayData(groups, "wins", "training", "elapsed"), []);
  assert.deepEqual(overlayData(groups, "wins", "eval", "elapsed"), []);
  assert.deepEqual(overlayData(groups, "wins", "eval", "runs"), []);
  assert.equal(comparisonData(groups, 2, []).rows.at(-1).runsTotal, null);
  assert.equal(evalAvailable(groupSeries([round("pending", 1, { phase: "eval", pending: true })])), false);
});
