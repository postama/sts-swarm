import assert from "node:assert/strict";
import { test } from "node:test";
import { pairedEvaluationReport } from "./evaluation_pairs.js";
import {
  buildExperimentShowReport,
  buildExperimentsListReport,
  buildRoundsCompareInputsReport,
  buildRoundsCompareReport,
} from "./observer_reports.js";
import { MAX_IPC_RESPONSE_BYTES } from "../../cli/config.mjs";

const engine = "e".repeat(64);

function makeSummary(total_floors, { capped = false, win = false } = {}) {
  return {
    count: 1,
    wins: win ? 1 : 0,
    losses: win || capped ? 0 : 1,
    truncated: capped ? 1 : 0,
    hp: win || capped ? 12 : 0,
    decisions: 40 + total_floors * 8,
    act_ii: Number(total_floors >= 8),
    act_iii: Number(total_floors >= 16),
    total_floors,
    combats: total_floors,
    combat_wins: Math.max(0, total_floors - 1),
    combat_hp: total_floors * 8,
    combat_deck_size: total_floors * 11,
    card_claims: total_floors,
    card_skips: 1,
  };
}

function makeManifest(overrides = {}) {
  return {
    id: `${overrides.series_id ?? "series-a"}:${overrides.round ?? 1}${overrides.phase === "eval" ? ":eval" : ""}`,
    series_id: "series-a",
    round: 1,
    rounds: 5,
    phase: "train",
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    heads: 2,
    layers: 1,
    learning_rate: 0.003,
    start_seed: 100,
    chunk_count: 2,
    chunk_size: 1,
    eval_runs: 7,
    eval_start_seed: 1_000_000,
    strategic_replay_rounds: 1,
    tactical_replay_rounds: 3,
    model_revision: "1".repeat(64),
    engine_version: engine,
    created_at: 1_700_000_000_000,
    ...overrides,
  };
}

function makeEvalEntry(seriesId, round, floors, { capped = [], model = "2".repeat(64), createdAt = 1_700_000_001_000, ...manifestOverrides } = {}) {
  const capSet = new Set(capped);
  const manifest = makeManifest({
    series_id: seriesId,
    round,
    phase: "eval",
    start_seed: manifestOverrides.eval_start_seed ?? 1_000_000,
    eval_start_seed: manifestOverrides.eval_start_seed ?? 1_000_000,
    eval_runs: manifestOverrides.eval_runs ?? floors.length,
    chunk_count: manifestOverrides.chunk_count ?? floors.length,
    model_revision: model,
    created_at: createdAt,
    ...manifestOverrides,
  });
  const results = floors.map((f, chunk_index) => ({
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "peer-1",
    digest: `${round}${String(chunk_index).padStart(63, "0")}`,
    summary: makeSummary(f, { capped: capSet.has(chunk_index) }),
  }));
  return {
    manifest,
    lifecycle: { status: "active", revision: 0 },
    results,
    training: null,
  };
}

function makeTrainEntry(seriesId, round, { createdAt = 1_700_000_000_000, completedAt = null, trainedModel = null, chunksObserved = 2, chunksExpected = 2, ...manifestOverrides } = {}) {
  const manifest = makeManifest({
    series_id: seriesId,
    round,
    phase: "train",
    chunk_count: chunksExpected,
    created_at: createdAt,
    ...manifestOverrides,
  });
  const results = Array.from({ length: chunksObserved }, (_, chunk_index) => ({
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "peer-1",
    digest: `9${String(chunk_index).padStart(63, "0")}`,
    summary: makeSummary(5 + chunk_index),
  }));
  const training = completedAt != null ? {
    manifest_id: manifest.id,
    model_revision: trainedModel ?? "3".repeat(64),
    initial_loss: 1.4,
    epochs: [[1.1, 0.3], [0.95, 0.25]],
    examples: 80,
    optimizer_steps: 16,
    completed_at: completedAt,
    strategic_initial_loss: 0.6,
    strategic_epochs: [[0.45, 0.2], [0.35, 0.15]],
    strategic_examples: 20,
    strategic_optimizer_steps: 5,
    analytics_revision: "a".repeat(64),
  } : null;
  return {
    manifest,
    lifecycle: { status: "active", revision: 0 },
    results,
    training,
  };
}

test("buildExperimentsListReport returns empty result for initialized empty replica", () => {
  const res = buildExperimentsListReport({ experiments: [], finalPanels: {} }, { limit: 3 });
  assert.equal(res.ok, true);
  assert.equal(res.report.totalSeries, 0);
  assert.equal(res.report.returned, 0);
  assert.equal(res.report.hasMore, false);
  assert.deepEqual(res.report.series, []);
});

test("buildExperimentsListReport orders by persisted latest activity with deterministic ties before limit", () => {
  // Series A launched earliest (1000) but has the newest training.completed_at (9000).
  // Series B launched latest (5000) with latest activity 5000.
  // Series C and Series D tie on latestActivityAt (7000) and launchedAt (2000) -> sorted by seriesId asc.
  const replica = {
    experiments: [
      makeTrainEntry("series-a", 1, { createdAt: 1000, completedAt: 9000 }),
      makeTrainEntry("series-b", 1, { createdAt: 5000 }),
      makeTrainEntry("series-d", 1, { createdAt: 2000, completedAt: 7000 }),
      makeTrainEntry("series-c", 1, { createdAt: 2000, completedAt: 7000 }),
    ],
    finalPanels: {},
  };

  const full = buildExperimentsListReport(replica, { limit: 10 });
  assert.equal(full.ok, true);
  assert.deepEqual(
    full.report.series.map((s) => s.seriesId),
    ["series-a", "series-c", "series-d", "series-b"],
  );
  assert.equal(full.report.series[0].latestActivityAt, 9000);
  assert.equal(full.report.series[0].launchedAt, 1000);
  assert.equal(full.report.series[0].progress.trainRunsPlanned, 10);
  assert.equal(full.report.series[0].config.chunkCount, 2);
  for (const key of ["chunkSize", "strategicReplayRounds", "tacticalReplayRounds"]) {
    assert.equal(Object.hasOwn(full.report.series[0].config, key), false);
  }

  const limited = buildExperimentsListReport(replica, { limit: 3 });
  assert.equal(limited.ok, true);
  assert.equal(limited.report.totalSeries, 4);
  assert.equal(limited.report.returned, 3);
  assert.equal(limited.report.hasMore, true);
  assert.deepEqual(
    limited.report.series.map((s) => s.seriesId),
    ["series-a", "series-c", "series-d"],
  );
});

test("buildExperimentShowReport represents gaps, missing training, in-progress eval, no-eval, provenance, and final panel", () => {
  const eval1 = makeEvalEntry("s-mixed", 1, [4, 6, 4, 7, 5, 3, 5], {
    capped: [0],
    model: "1".repeat(64),
    createdAt: 1_700_000_001_000,
    rounds: 5,
  });
  const eval2 = makeEvalEntry("s-mixed", 2, [8, 6, 3, 10, 7, 7, 9], {
    model: "2".repeat(64),
    createdAt: 1_700_000_002_000,
    rounds: 5,
  });
  const train1 = makeTrainEntry("s-mixed", 1, {
    createdAt: 1_700_000_000_500,
    completedAt: 1_700_000_000_900,
    trainedModel: "1".repeat(64),
    rounds: 5,
    launch_mode: "resume",
    parent_model_revision: "0".repeat(64),
    optimizer_state: "reset",
  });
  // Round 3 is missing completely (gap).
  // Round 4 has train chunks complete, missing training report, and an in-progress eval (3/7 chunks).
  const train4 = makeTrainEntry("s-mixed", 4, {
    createdAt: 1_700_000_004_000,
    completedAt: null,
    rounds: 5,
  });
  const partialEval4 = makeEvalEntry("s-mixed", 4, [5, 6, 4], {
    chunk_count: 7,
    eval_runs: 7,
    model: "4".repeat(64),
    createdAt: 1_700_000_004_500,
    rounds: 5,
  });
  // Separately reserved final panel must NOT appear in development rounds.
  const finalBaseline = makeEvalEntry("s-mixed", 5, [7, 8], {
    id: "s-mixed:final:baseline",
    eval_panel: "final",
    eval_role: "baseline",
    eval_start_seed: 9_000_000,
    eval_runs: 2,
    chunk_count: 2,
    createdAt: 1_700_000_009_000,
  });

  const replica = {
    experiments: [train1, eval1, eval2, train4, partialEval4, finalBaseline],
    finalPanels: {
      "s-mixed": { reserved_at: 1_700_000_008_000, eval_runs: 2, start_seed: 9_000_000 },
    },
    finalConflicts: {},
  };

  const res = buildExperimentShowReport(replica, { seriesId: "s-mixed" });
  assert.equal(res.ok, true);
  const r = res.report;
  assert.equal(r.roundsSummary.planned, 5);
  assert.equal(r.roundsSummary.observedCount, 3);
  assert.deepEqual(r.roundsSummary.missingRounds, [3, 5]);
  assert.deepEqual(r.roundsSummary.missingTrainingReportRounds, [4]);
  assert.deepEqual(r.roundsSummary.completedDevEvalRounds, [1, 2]);
  assert.deepEqual(r.roundsSummary.inProgressDevEvalRounds, [4]);
  assert.equal(r.eligibleBaseline.baselineRound, 1);
  assert.equal(r.eligibleBaseline.comparisonRound, 2);
  assert.equal(r.provenance.launchMode, "resume");
  assert.equal(r.provenance.parentModelRevision, "0".repeat(64));
  assert.equal(r.finalPanel.reserved, true);
  assert.equal(r.finalPanel.separateFromDevelopment, true);
  assert.equal(r.finalPanel.baseline.panel, "final");
  assert.equal(r.finalPanel.baseline.evalRole, "baseline");

  const round4 = r.rounds.find((x) => x.round === 4);
  assert.equal(round4.train.trainingReportPresent, false);
  assert.equal(round4.train.status, "awaiting_training_report");
  assert.equal(round4.evaluation.status, "in_progress");
  assert.equal(round4.evaluation.chunksObserved, 3);
  assert.equal(round4.evaluation.chunksExpected, 7);
  assert.equal(round4.evaluation.runsExpected, 7);
  assert.equal(round4.evaluation.completedForPairing, false);

  // Separate series with eval_runs: 0 explicitly reports evaluation.status === "not_scheduled".
  const noEvalReplica = {
    experiments: [makeTrainEntry("s-no-eval", 1, { eval_runs: 0, eval_start_seed: null, completedAt: 2000 })],
    finalPanels: {},
  };
  const noEval = buildExperimentShowReport(noEvalReplica, { seriesId: "s-no-eval" });
  assert.equal(noEval.ok, true);
  assert.equal(noEval.report.rounds[0].evaluation.scheduled, false);
  assert.equal(noEval.report.rounds[0].evaluation.status, "not_scheduled");
});

test("buildExperimentShowReport paginates long histories cleanly with beforeRound", () => {
  const experiments = [];
  for (let round = 1; round <= 55; round += 1) {
    experiments.push(makeTrainEntry("long-series", round, {
      rounds: 60,
      createdAt: 1_700_000_000_000 + round * 1000,
      completedAt: 1_700_000_000_500 + round * 1000,
      eval_runs: 0,
    }));
  }
  const replica = { experiments, finalPanels: {} };

  const page1 = buildExperimentShowReport(replica, { seriesId: "long-series", limit: 20 });
  assert.equal(page1.ok, true);
  assert.equal(page1.report.pagination.returned, 20);
  assert.equal(page1.report.pagination.totalObservedRounds, 55);
  assert.equal(page1.report.pagination.windowStartRound, 36);
  assert.equal(page1.report.pagination.windowEndRound, 55);
  assert.equal(page1.report.pagination.hasMore, true);
  assert.equal(page1.report.pagination.nextBeforeRound, 36);

  const page2 = buildExperimentShowReport(replica, { seriesId: "long-series", limit: 20, beforeRound: 36 });
  assert.equal(page2.ok, true);
  assert.equal(page2.report.pagination.returned, 20);
  assert.equal(page2.report.pagination.windowStartRound, 16);
  assert.equal(page2.report.pagination.windowEndRound, 35);
  assert.equal(page2.report.pagination.hasMore, true);
  assert.equal(page2.report.pagination.nextBeforeRound, 16);

  const page3 = buildExperimentShowReport(replica, { seriesId: "long-series", limit: 20, beforeRound: 16 });
  assert.equal(page3.ok, true);
  assert.equal(page3.report.pagination.returned, 15);
  assert.equal(page3.report.pagination.windowStartRound, 1);
  assert.equal(page3.report.pagination.windowEndRound, 15);
  assert.equal(page3.report.pagination.hasMore, false);
  assert.equal(page3.report.pagination.nextBeforeRound, null);
  assert.deepEqual(page3.report.roundsSummary.missingRounds, [56, 57, 58, 59, 60]);
});

test("buildRoundsCompareReport matches pairedEvaluationReport, handles reversal, seed lookup, and error boundaries", () => {
  const eval1 = makeEvalEntry("s-pair", 1, [4, 6, 4, 7, 5, 3, 5], { capped: [0], model: "1".repeat(64) });
  const eval2 = makeEvalEntry("s-pair", 2, [8, 6, 3, 10, 7, 7, 9], { model: "2".repeat(64) });
  const partial3 = makeEvalEntry("s-pair", 3, [5, 5], { chunk_count: 7, eval_runs: 7, model: "3".repeat(64) });
  const incompatible4 = makeEvalEntry("s-pair", 4, [6, 7, 5, 8, 6, 5, 7], {
    eval_start_seed: 2_000_000,
    model: "4".repeat(64),
  });
  const final5 = makeEvalEntry("s-pair", 5, [7, 8, 9, 10, 11, 12, 13], {
    id: "s-pair:final:candidate",
    eval_panel: "final",
    eval_role: "candidate",
    model: "5".repeat(64),
  });

  const replica = {
    experiments: [eval1, eval2, partial3, incompatible4, final5],
    finalPanels: {},
  };

  const expectedForward = pairedEvaluationReport(eval1, eval2);
  const forward = buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 2 });
  assert.equal(forward.ok, true);
  assert.deepEqual(forward.report.overall, expectedForward.overall);
  assert.deepEqual(forward.report.byCharacter, expectedForward.byCharacter);
  assert.deepEqual(forward.report.metrics, expectedForward.metrics);
  assert.deepEqual(forward.report.distribution, expectedForward.distribution);
  assert.deepEqual(forward.report.method, expectedForward.method);
  assert.equal(forward.report.totalMatchedRows, 7);
  assert.equal(forward.report.seedLookup, undefined);

  // Reversal
  const expectedSwapped = pairedEvaluationReport(eval2, eval1);
  const swapped = buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 2, comparisonRound: 1 });
  assert.equal(swapped.ok, true);
  assert.deepEqual(swapped.report.overall, expectedSwapped.overall);
  assert.equal(swapped.report.overall.meanDelta, -forward.report.overall.meanDelta);

  // Matched seed lookup must NOT change aggregate population.
  const withSeed = buildRoundsCompareReport(replica, {
    seriesId: "s-pair",
    baselineRound: 1,
    comparisonRound: 2,
    seed: 1_000_000,
  });
  assert.equal(withSeed.ok, true);
  assert.deepEqual(withSeed.report.overall, expectedForward.overall);
  assert.equal(withSeed.report.seedLookup.matched, true);
  assert.deepEqual(withSeed.report.seedLookup.row, expectedForward.rows[0]);

  // Unmatched seed lookup explicitly states no matched row and preserves aggregates.
  const missingSeed = buildRoundsCompareReport(replica, {
    seriesId: "s-pair",
    baselineRound: 1,
    comparisonRound: 2,
    seed: 9_999_999,
  });
  assert.equal(missingSeed.ok, true);
  assert.deepEqual(missingSeed.report.overall, expectedForward.overall);
  assert.equal(missingSeed.report.seedLookup.matched, false);
  assert.equal(missingSeed.report.seedLookup.row, null);
  assert.match(missingSeed.report.seedLookup.message, /No matched pair/);

  // Error boundaries
  assert.equal(
    buildRoundsCompareReport(replica, { seriesId: "unknown", baselineRound: 1, comparisonRound: 2 }).error.code,
    "SERIES_NOT_FOUND",
  );
  assert.equal(
    buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 1 }).error.code,
    "INVALID_COMPARISON",
  );
  assert.equal(
    buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 99 }).error.code,
    "ROUND_NOT_FOUND",
  );
  // Final panel round 5 is excluded from development rounds.
  assert.equal(
    buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 5 }).error.code,
    "ROUND_NOT_FOUND",
  );
  const incompleteErr = buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 3 });
  assert.equal(incompleteErr.ok, false);
  assert.equal(incompleteErr.error.code, "INCOMPLETE_EVALUATION");
  assert.equal(incompleteErr.error.details.comparison.chunksObserved, 2);
  assert.equal(incompleteErr.error.details.comparison.chunksExpected, 7);

  const incompatErr = buildRoundsCompareReport(replica, { seriesId: "s-pair", baselineRound: 1, comparisonRound: 4 });
  assert.equal(incompatErr.ok, false);
  assert.equal(incompatErr.error.code, "INCOMPATIBLE_EVALUATIONS");
  assert.equal(incompatErr.error.details.mismatches[0].field, "eval_start_seed");
});

test("buildRoundsCompareInputsReport paginates bounded inputs, binds observationFingerprint, and recomputes exact pairedEvaluationReport", async () => {
  const floors1 = Array.from({ length: 125 }, (_, i) => 4 + (i % 9));
  const floors2 = Array.from({ length: 125 }, (_, i) => 5 + ((i * 3) % 10));
  const eval1 = makeEvalEntry("s-page", 1, floors1, { capped: [2, 17, 105] });
  const eval2 = makeEvalEntry("s-page", 2, floors2, { capped: [17, 60] });
  const replica = { experiments: [eval1, eval2] };

  const expectedCompare = buildRoundsCompareReport(replica, {
    seriesId: "s-page",
    baselineRound: 1,
    comparisonRound: 2,
  });
  assert.equal(expectedCompare.ok, true);

  const page1 = await buildRoundsCompareInputsReport(replica, {
    seriesId: "s-page",
    baselineRound: 1,
    comparisonRound: 2,
    offset: 0,
    limit: 100,
  });
  assert.equal(page1.ok, true);
  assert.equal(page1.report.pagination.totalChunks, 125);
  assert.equal(page1.report.pagination.returned, 100);
  assert.equal(page1.report.pagination.hasMore, true);
  assert.equal(page1.report.pagination.nextOffset, 100);
  assert.match(page1.report.observationFingerprint, /^[0-9a-f]{64}$/);
  assert.equal(page1.report.observationFingerprint, "c7a758422f6dcc889ff008c09c12adfade3fc7def9368ae56f9f963cd69e1439");
  assert.ok(Buffer.byteLength(JSON.stringify(page1.report)) < MAX_IPC_RESPONSE_BYTES);

  const reorderedReplica = { experiments: structuredClone(replica.experiments) };
  for (const entry of reorderedReplica.experiments) {
    entry.manifest = Object.fromEntries(Object.entries(entry.manifest).reverse());
    for (const result of entry.results) {
      result.summary = Object.fromEntries(Object.entries(result.summary).reverse());
    }
  }
  const reorderedPage = await buildRoundsCompareInputsReport(reorderedReplica, {
    seriesId: "s-page",
    baselineRound: 1,
    comparisonRound: 2,
    offset: 0,
    limit: 100,
  });
  assert.equal(reorderedPage.report.observationFingerprint, page1.report.observationFingerprint);

  const page2 = await buildRoundsCompareInputsReport(replica, {
    seriesId: "s-page",
    baselineRound: 1,
    comparisonRound: 2,
    offset: page1.report.pagination.nextOffset,
    limit: 100,
  });
  assert.equal(page2.ok, true);
  assert.equal(page2.report.pagination.returned, 25);
  assert.equal(page2.report.pagination.hasMore, false);
  assert.equal(page2.report.pagination.nextOffset, null);
  assert.equal(page2.report.observationFingerprint, page1.report.observationFingerprint);

  // Recompute offline from paged inputs alone
  const recomputed = pairedEvaluationReport(
    {
      manifest: page1.report.manifests.baseline,
      results: [...page1.report.baselineResults, ...page2.report.baselineResults],
    },
    {
      manifest: page1.report.manifests.comparison,
      results: [...page1.report.comparisonResults, ...page2.report.comparisonResults],
    },
  );
  assert.deepEqual(recomputed.overall, expectedCompare.report.overall);
  assert.deepEqual(recomputed.byCharacter, expectedCompare.report.byCharacter);
  assert.deepEqual(recomputed.metrics, expectedCompare.report.metrics);
  assert.deepEqual(recomputed.distribution, expectedCompare.report.distribution);
  assert.equal(recomputed.rows.length, expectedCompare.report.totalMatchedRows);

  // Mutating any result changes observationFingerprint
  const mutatedEval2 = structuredClone(eval2);
  mutatedEval2.results[10].summary.total_floors += 1;
  const pageMutated = await buildRoundsCompareInputsReport(
    { experiments: [eval1, mutatedEval2] },
    { seriesId: "s-page", baselineRound: 1, comparisonRound: 2, offset: 100, limit: 100 },
  );
  assert.equal(pageMutated.ok, true);
  assert.notEqual(pageMutated.report.observationFingerprint, page1.report.observationFingerprint);
});

test("buildRoundsCompareInputsReport rejects explicit null pagination values", async () => {
  for (const options of [{ offset: null }, { limit: null }]) {
    const result = await buildRoundsCompareInputsReport({}, { seriesId: "s", baselineRound: 1, comparisonRound: 2, ...options });
    assert.equal(result.ok, false);
    assert.equal(result.error.code, "BAD_ARGS");
  }
});
