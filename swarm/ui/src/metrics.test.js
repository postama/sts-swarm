import assert from "node:assert/strict";
import test from "node:test";
import {
  ascensionsFor, comparisonData, evalAvailable, filterExperiments, formatElapsed, groupSeries, overlayData, progressData,
  trainingLosses,
} from "./metrics.js";

function round(series, number, {
  ascension = 2, workload = "tactical_self_play", phase = "train", createdAt = 1000, completedAt,
  chunkCount = 2, wins = 1, hp = 8, label, pending = false, evalRuns = 2,
} = {}) {
  const isEval = phase === "eval";
  return {
    manifest: {
      id: `${series}:${number}${isEval ? ":eval" : ""}`, series_id: series, round: number, rounds: 2,
      workload, phase, ascension, created_at: createdAt, label, width: 20, layers: 2, heads: 4,
      learning_rate: 0.002, simulations: 5, eval_runs: evalRuns, eval_start_seed: 1000,
      chunk_size: 1, chunk_count: chunkCount,
    },
    lifecycle: { status: "active" },
    results: Array.from({ length: pending ? 1 : chunkCount }, (_, i) => ({
      summary: { count: 1, wins: Number(i < wins), hp, act_ii: 1, act_iii: Number(i === 0), total_floors: 16 + 2 * i },
    })),
    training: completedAt == null ? undefined : {
      completed_at: completedAt, epochs: [[0.3], [0.2]],
      ...(workload === "campaign_self_play" ? { strategic_epochs: [[-0.1]] } : {}),
    },
  };
}

test("a skipped Strategic phase leaves the Tactical loss visible and chartable", () => {
  const workload = "campaign_self_play";
  const first = round("campaign", 1, { workload, completedAt: 2000 });
  const second = round("campaign", 2, { workload, completedAt: 3000 });
  second.training.strategic_epochs = [];

  assert.deepEqual(trainingLosses(second.training), [["Strategic loss", null], ["Tactical loss", 0.2]]);
  const groups = groupSeries([first, second]);
  const tactical = overlayData(groups, "tactical_loss", "training", "runs");
  assert.deepEqual(tactical[0].data.map(({ y }) => y), [0.2, 0.2]);
  assert(tactical[0].data.at(-1).details.includes("Strategic loss —"));
  const strategic = overlayData(groups, "strategic_loss", "training", "runs");
  assert.deepEqual(strategic[0].data.map(({ y }) => y), [-0.1]);
});

test("Ascension defaults to the most recent launch and isolates workloads and legacy A0 benchmarks", () => {
  const legacy = { manifest: { id: "old", workload: "combat", chunk_size: 1, chunk_count: 1 }, results: [] };
  const benchmark = { ...legacy, manifest: { ...legacy.manifest, id: "new", ascension: 3 } };
  const samples = [
    round("new", 1, { ascension: 8, createdAt: 3000 }), legacy,
    round("old", 2, { createdAt: 5000 }), round("old", 1), benchmark,
    round("campaign", 1, { workload: "campaign_self_play", ascension: 13 }),
  ];
  assert.deepEqual(ascensionsFor(samples, "tactical_self_play"), [8, 2]);
  assert.deepEqual(ascensionsFor(samples, "campaign_self_play"), [13]);
  assert.deepEqual(ascensionsFor(samples, "combat"), [3, 0]);
  const selected = filterExperiments(samples, "tactical_self_play", 8);
  const groups = groupSeries(selected);
  assert.deepEqual(overlayData(groups, "wins", "training", "runs").map(({ id }) => id), ["new"]);
  assert.deepEqual(comparisonData(groups, "tactical_self_play", 8, []).rows.map(({ seriesId }) => seriesId), ["new"]);
  assert.deepEqual(progressData(samples, "combat", "wins", 3).labels, ["#1 · new"]);
  assert.deepEqual(progressData(samples, "combat", "wins", 0).labels, ["#1 · old"]);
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
  assert.deepEqual(points("wins", "training", "elapsed"), [[[1.5, 50], [4, 50]], [[10, 100 / 3]]]);
  assert.deepEqual(points("wins", "eval", "runs"), [[[2, 100]]]);
  assert.deepEqual(points("wins", "eval", "elapsed"), [[[1.5, 100]]]);
  assert.deepEqual(points("loss", "eval", "elapsed"), []);
  assert.deepEqual(points("loss", "training", "elapsed"), [[[1.5, 0.2], [4, 0.2]], [[10, 0.2]]]);
  const [fast, slow] = overlayData(groups, "wins", "training", "runs");
  assert.equal(fast.label, "Smaller");
  assert.equal(slow.label, "20×2×4 · lr 0.002 · slow");
  assert.notEqual(fast.borderColor, slow.borderColor);
  assert.ok(fast.data[1].details.includes("Eval 1/2 runs"));
  assert.ok(fast.data[1].details.includes("Training loss 0.2000"));
  assert.deepEqual([0.25, 80, 7170, null].map(formatElapsed), ["0.3 s", "1.3 min", "2 h", "—"]);
});

test("comparison aggregates by series and shows metrics only when the latest trained revision has completed eval", () => {
  const data = comparisonData(groupSeries([
    round("done", 1, { completedAt: 2000 }), round("done", 1, { phase: "eval", hp: 13, wins: 2 }),
    round("done", 2, { pending: true }),
    round("pending", 1, { completedAt: 3100 }), round("pending", 1, { phase: "eval" }),
    round("pending", 2, { completedAt: 11_000 }), round("pending", 2, { phase: "eval", pending: true }),
    round("disabled", 1, { evalRuns: 0, completedAt: 5000 }),
  ]), "tactical_self_play", 2, []);
  const [done, pending, disabled] = data.rows;
  assert.deepEqual(done, {
    seriesId: "done", label: "20×2×4 · lr 0.002 · done", latestRound: "done:2",
    config: { width: 20, layers: 2, heads: 4, learningRate: 0.002, simulations: 5, evalRuns: 2, evalStartSeed: 1000 },
    roundsCompleted: 1, roundsTotal: 2, runsCompleted: 3, runsTotal: 4, elapsedSeconds: 1,
    evalRound: 1, evalMetrics: { winPercent: 100, meanHp: 13 }, losses: [["Training loss", 0.2]], status: "Queued",
  });
  assert.equal(pending.evalMetrics, null);
  assert.equal(pending.evalRound, 2);
  assert.equal(pending.elapsedSeconds, 10);
  assert.equal(pending.status, "Eval queued");
  assert.equal(disabled.evalMetrics, null);
  assert.equal(disabled.config.evalStartSeed, null);

  const options = { workload: "campaign_self_play" };
  const [campaign] = comparisonData(groupSeries([
    round("campaign", 1, { ...options, completedAt: 2000 }),
    round("campaign", 1, { ...options, phase: "eval" }),
  ]), options.workload, 2, []).rows;
  assert.deepEqual(campaign.evalMetrics, { winPercent: 50, meanFloors: 17, actIIPercent: 100, actIIIPercent: 50 });
  assert.deepEqual(campaign.losses, [["Strategic loss", -0.1], ["Tactical loss", 0.2]]);
});

test("elapsed overlays wait for timestamps and a matching training round", () => {
  const groups = groupSeries([
    round("missing", 2, { completedAt: 5000 }), round("missing", 2, { phase: "eval" }),
    round("active", 1, { pending: true }), round("eval-only", 1, { phase: "eval" }),
  ]);
  assert.deepEqual(overlayData(groups, "wins", "training", "elapsed"), []);
  assert.deepEqual(overlayData(groups, "wins", "eval", "elapsed"), []);
  assert.deepEqual(overlayData(groups, "wins", "eval", "runs"), []);
  assert.equal(comparisonData(groups, "tactical_self_play", 2, []).rows.at(-1).runsTotal, null);
  assert.equal(evalAvailable(groupSeries([round("pending", 1, { phase: "eval", pending: true })])), false);
});
