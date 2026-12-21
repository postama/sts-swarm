import test from "node:test";
import assert from "node:assert/strict";
import {
  completedEvaluation, defaultEvaluationPair, floorDistribution, pairEvaluations,
  pairedEvaluationReport, pairedIntervalMethod, pairedMetrics, pairedReportFilename,
  pairedReportJson, pairedReportMarkdown, studentTCritical95,
} from "./evaluation_pairs.js";

function evaluation(round, floors, overrides, truncated = []) {
  const truncatedSet = new Set(truncated);
  const manifest = { id: `series:${round}:eval`, series_id: "series", round, engine_version: "engine",
    phase: "eval", workload: "campaign_self_play", character: "all", ascension: 0, simulations: 1,
    start_seed: 1000000, eval_start_seed: 1000000, eval_runs: floors.length, chunk_count: floors.length,
    chunk_size: 1, ...overrides };
  return { manifest, results: floors.map((total_floors, chunk_index) => {
    const isTruncated = truncatedSet.has(chunk_index);
    const wins = !isTruncated && total_floors === 20 ? 1 : 0;
    const losses = !isTruncated && !wins ? 1 : 0;
    return {
      chunk_index,
      summary: {
        count: 1, total_floors, wins, losses, truncated: Number(isTruncated),
        act_ii: Number(total_floors >= 8), act_iii: 0,
      },
    };
  }) };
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

const assertClose = (actual, expected, tolerance = 1e-6) => {
  assert.ok(Math.abs(actual - expected) <= tolerance, `Expected ${actual} to be within ${tolerance} of ${expected}`);
};

test("computes accurate two-sided 95% Student-t critical values", () => {
  assert.equal(studentTCritical95(0), null);
  assert.equal(studentTCritical95(-1), null);
  assert.equal(studentTCritical95(1.5), null);
  const reference = [
    [1, 12.706204736], [2, 4.302652730], [3, 3.182446305], [7, 2.364624251],
    [15, 2.131449546], [30, 2.042272456], [100, 1.983971519],
  ];
  for (const [df, expected] of reference) {
    assertClose(studentTCritical95(df), expected, 1e-6);
  }
});

test("reports known paired deltas, confidence intervals overall and by character, and reverses cleanly on swap", () => {
  // 8 seeds (1000000..1000007): 2 each for ironclad, silent, defect, watcher.
  // Deltas: [2, 4, 0, 2, -2, 0, 4, 6]
  //   ironclad (0,4): [2, -2] -> mean 0, sd sqrt(8), se 2, df 1, t = 12.706204736
  //   silent   (1,5): [4, 0]  -> mean 2, sd sqrt(8), se 2, df 1
  //   defect   (2,6): [0, 4]  -> mean 2, sd sqrt(8), se 2, df 1
  //   watcher  (3,7): [2, 6]  -> mean 4, sd sqrt(8), se 2, df 1
  // Overall: mean = 16/8 = 2, sumSq = 0+4+4+0+16+4+4+16 = 48, sd = sqrt(48/7), se = sqrt(48/56) = sqrt(6/7)
  const baseline = evaluation(1, [4, 3, 5, 2, 6, 4, 3, 1]);
  const comparison = evaluation(2, [6, 7, 5, 4, 4, 4, 7, 7]);
  const report = pairedEvaluationReport(baseline, comparison);

  assert.equal(report.version, 1);
  assert.equal(report.method.name, pairedIntervalMethod.name);
  assert.equal(report.method.confidenceLevel, 0.95);
  assert.equal(report.method.minimumPairs, 2);
  assert.deepEqual(report.manifests, { baseline: baseline.manifest, comparison: comparison.manifest });

  const expectedSe = Math.sqrt(6 / 7);
  const expectedMargin = studentTCritical95(7) * expectedSe;
  assert.equal(report.overall.pairs, 8);
  assertClose(report.overall.baselineMeanFloors, 3.5);
  assertClose(report.overall.comparisonMeanFloors, 5.5);
  assertClose(report.overall.meanDelta, 2.0);
  assertClose(report.overall.sampleSd, Math.sqrt(48 / 7));
  assertClose(report.overall.standardError, expectedSe);
  assert.equal(report.overall.degreesOfFreedom, 7);
  assert.equal(report.overall.confidenceInterval.available, true);
  assertClose(report.overall.confidenceInterval.lower, 2.0 - expectedMargin);
  assertClose(report.overall.confidenceInterval.upper, 2.0 + expectedMargin);
  assert.deepEqual(report.overall.caps, { baseline: 0, comparison: 0, either: 0, both: 0 });

  assert.deepEqual(report.byCharacter.map(({ character }) => character), ["ironclad", "silent", "defect", "watcher"]);
  const expectedCharMeans = [0, 2, 2, 4];
  const charMargin = studentTCritical95(1) * 2;
  for (const [index, group] of report.byCharacter.entries()) {
    assert.equal(group.pairs, 2);
    assertClose(group.meanDelta, expectedCharMeans[index]);
    assertClose(group.standardError, 2);
    assert.equal(group.confidenceInterval.available, true);
    assertClose(group.confidenceInterval.lower, expectedCharMeans[index] - charMargin);
    assertClose(group.confidenceInterval.upper, expectedCharMeans[index] + charMargin);
  }

  // Swapping rounds reverses the mean difference, confidence interval bounds, manifests, and row deltas.
  const swapped = pairedEvaluationReport(comparison, baseline);
  assert.deepEqual(swapped.manifests, { baseline: comparison.manifest, comparison: baseline.manifest });
  assertClose(swapped.overall.meanDelta, -report.overall.meanDelta);
  assertClose(swapped.overall.confidenceInterval.lower, -report.overall.confidenceInterval.upper);
  assertClose(swapped.overall.confidenceInterval.upper, -report.overall.confidenceInterval.lower);
  assert.deepEqual(swapped.rows.map(({ delta }) => delta), report.rows.map(({ delta }) => delta === 0 ? 0 : -delta));
  for (const [index, group] of swapped.byCharacter.entries()) {
    const original = report.byCharacter[index];
    assert.equal(group.character, original.character);
    assertClose(group.meanDelta, -original.meanDelta);
    assertClose(group.confidenceInterval.lower, -original.confidenceInterval.upper);
    assertClose(group.confidenceInterval.upper, -original.confidenceInterval.lower);
  }
});

test("reports zero-width [0, 0] confidence interval for identical outcomes with at least 2 pairs", () => {
  const baseline = evaluation(1, [5, 7, 3, 9]);
  const comparison = evaluation(2, [5, 7, 3, 9]);
  const report = pairedEvaluationReport(baseline, comparison);

  assert.equal(report.overall.pairs, 4);
  assert.equal(report.overall.meanDelta, 0);
  assert.equal(report.overall.sampleSd, 0);
  assert.equal(report.overall.standardError, 0);
  assert.deepEqual(report.overall.confidenceInterval, {
    level: 0.95, lower: 0, upper: 0, available: true, reason: null,
  });
  assert.equal(Object.is(report.overall.meanDelta, -0), false);
  assert.equal(Object.is(report.overall.confidenceInterval.lower, -0), false);
});

test("marks small character groups (n < 2) as insufficient for a confidence interval", () => {
  // 5 seeds: ironclad gets 2 pairs (seeds 1000000, 1000004), while silent/defect/watcher each get 1 pair.
  const baseline = evaluation(1, [3, 4, 5, 6, 7]);
  const comparison = evaluation(2, [5, 6, 5, 4, 11]);
  const report = pairedEvaluationReport(baseline, comparison);

  assert.equal(report.overall.confidenceInterval.available, true);
  const byChar = Object.fromEntries(report.byCharacter.map((group) => [group.character, group]));
  assert.equal(byChar.ironclad.pairs, 2);
  assert.equal(byChar.ironclad.confidenceInterval.available, true);
  assertClose(byChar.ironclad.meanDelta, 3);

  for (const small of ["silent", "defect", "watcher"]) {
    assert.equal(byChar[small].pairs, 1);
    assert.equal(byChar[small].confidenceInterval.available, false);
    assert.equal(byChar[small].confidenceInterval.lower, null);
    assert.equal(byChar[small].confidenceInterval.upper, null);
    assert.match(byChar[small].confidenceInterval.reason, /at least 2/);
  }

  // Incompatible rounds produce empty report with unavailable CI.
  const empty = pairedEvaluationReport(baseline, evaluation(2, [5, 6, 5, 4, 11], { engine_version: "other" }));
  assert.equal(empty.overall.pairs, 0);
  assert.equal(empty.overall.meanDelta, null);
  assert.equal(empty.overall.confidenceInterval.available, false);
  assert.deepEqual(empty.byCharacter, []);
  assert.deepEqual(empty.rows, []);
});

test("tracks one-sided caps separately by round, includes capped floors in estimates, and exports matching report", () => {
  // Pair 0 (ironclad): baseline capped at 6 floors, comparison uncapped defeat at 10 floors (delta +4).
  // Pair 1 (silent): uncapped 5 -> 7 (delta +2).
  // Pair 2 (ironclad): uncapped 4 -> 4 (delta 0).
  const baseline = evaluation(1, [6, 5, 4], { eval_runs: 3, chunk_count: 3 }, [0]);
  const comparison = evaluation(2, [10, 7, 4], { eval_runs: 3, chunk_count: 3 }, []);
  const report = pairedEvaluationReport(baseline, comparison);

  assert.deepEqual(report.overall.caps, { baseline: 1, comparison: 0, either: 1, both: 0 });
  assertClose(report.overall.meanDelta, 2);
  assert.equal(report.rows[0].baseline.capped, true);
  assert.equal(report.rows[0].baseline.outcome, "Run capped");
  assert.equal(report.rows[0].comparison.capped, false);
  assert.equal(report.rows[0].delta, 4);
  assert.equal(report.rows[1].baseline.capped, false);
  assert.equal(report.rows[1].comparison.capped, false);

  const swapped = pairedEvaluationReport(comparison, baseline);
  assert.deepEqual(swapped.overall.caps, { baseline: 0, comparison: 1, either: 1, both: 0 });
  assert.equal(swapped.rows[0].baseline.capped, false);
  assert.equal(swapped.rows[0].comparison.capped, true);
  assertClose(swapped.overall.meanDelta, -2);
  assertClose(swapped.overall.confidenceInterval.lower, -report.overall.confidenceInterval.upper);
  assertClose(swapped.overall.confidenceInterval.upper, -report.overall.confidenceInterval.lower);

  // JSON and Markdown exports preserve manifests, method, caps, and matched rows.
  assert.equal(pairedReportFilename(report), "paired-eval-series-r1-vs-r2.json");
  const parsed = JSON.parse(pairedReportJson(report));
  assert.deepEqual(parsed, report);
  const markdown = pairedReportMarkdown(report);
  assert.match(markdown, /Paired Held-Out Evaluation · Round 1 → Round 2/);
  assert.match(markdown, /Baseline manifest: `series:1:eval`/);
  assert.match(markdown, /Comparison manifest: `series:2:eval`/);
  assert.match(markdown, /Capped runs: Baseline 1\/3 · Comparison 0\/3 · Affected pairs 1\/3/);
  assert.match(markdown, /Two-sided 95% paired Student-t confidence interval/);
  assert.match(markdown, /\| 1000000 \| Ironclad \| 6 \| Yes \| 10 \| No \| \+4 \|/);
});

test("final panel reports distinguish final from development, reject cross-panel pairing, and preserve panel settings, checkpoints, and ancestry", () => {
  const devEval = evaluation(1, [4, 5, 6, 7]);
  const baseFinal = evaluation(1, [4, 5, 6, 7], {
    id: "series:final:baseline",
    eval_panel: "final",
    eval_role: "baseline",
    start_seed: 2_000_000,
    eval_start_seed: 2_000_000,
    model_revision: "1".repeat(64),
    width: 16,
    layers: 1,
    heads: 2,
  });
  const candFinal = evaluation(1, [6, 7, 6, 9], {
    id: "series:final:candidate",
    eval_panel: "final",
    eval_role: "candidate",
    start_seed: 2_000_000,
    eval_start_seed: 2_000_000,
    model_revision: "2".repeat(64),
    width: 16,
    layers: 1,
    heads: 2,
  });

  // Cannot pair a development eval with a final eval.
  assert.deepEqual(pairEvaluations(devEval, baseFinal), []);
  // Cannot pair two baseline final evals or mismatched settings.
  assert.deepEqual(pairEvaluations(baseFinal, { ...candFinal, manifest: { ...candFinal.manifest, eval_role: "baseline" } }), []);
  assert.deepEqual(pairEvaluations(baseFinal, { ...candFinal, manifest: { ...candFinal.manifest, width: 32 } }), []);

  const finalPanel = {
    version: 1,
    series_id: "series",
    reserved_at: 1000,
    panel: { start_seed: 2_000_000, eval_runs: 4, simulations: 1, character: "all", ascension: 0 },
    comparison: {
      frozen_at: 2000,
      baseline: { label: "Round 1 (11111111)", model_revision: "1".repeat(64), series_id: "series", round: 1, source: "trained" },
      candidate: { label: "Round 2 (22222222)", model_revision: "2".repeat(64), series_id: "series", round: 2, source: "trained" },
      ancestry: { status: "unknown", complete: false, series: { complete: true }, baseline: { complete: false }, candidate: { complete: true } },
    },
  };

  const report = pairedEvaluationReport(baseFinal, candFinal, { finalPanel });
  assert.equal(report.panel, "final");
  assert.equal(report.panelSettings.start_seed, 2_000_000);
  assert.equal(report.panelSettings.end_seed, 2_000_003);
  assert.equal(report.panelSettings.eval_runs, 4);
  assert.equal(report.checkpoints.baseline.model_revision, "1".repeat(64));
  assert.equal(report.checkpoints.candidate.model_revision, "2".repeat(64));
  assert.equal(report.ancestry.status, "unknown");
  assert.equal(report.ancestry.complete, false);
  assert.equal(report.reservedAt, 1000);
  assert.equal(report.frozenAt, 2000);
  assert.equal(pairedReportFilename(report), "final-eval-series.json");

  const markdown = pairedReportMarkdown(report);
  assert.match(markdown, /Final Held-Out Evaluation · Frozen Baseline vs Candidate/);
  assert.match(markdown, /Evaluation panel: Final \(reserved held-out\)/);
  assert.match(markdown, /seeds 2000000–2000003 \(4 runs\)/);
  assert.match(markdown, /Ancestry coverage: unknown \(incomplete ancestry\)/);
  assert.match(markdown, /Baseline checkpoint: `1{64}`/);
  assert.match(markdown, /Candidate checkpoint: `2{64}`/);

  // Development report is explicitly tagged as panel: "development".
  const devReport = pairedEvaluationReport(devEval, evaluation(2, [5, 6, 7, 8]));
  assert.equal(devReport.panel, "development");
  assert.match(pairedReportMarkdown(devReport), /Evaluation panel: Development/);
});
