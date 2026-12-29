import assert from "node:assert/strict";
import test from "node:test";
import {
  buildExperimentBehaviorReport,
  fetchBehaviorRollups,
  planBehaviorScope,
} from "./behavior_report.js";
import { MAX_BEHAVIOR_ROUND_SPAN } from "./operation_rules.js";
import { aggregateTrends } from "./trends.js";

const d1 = "1".repeat(64);
const d2 = "2".repeat(64);
const d3 = "3".repeat(64);
const d4 = "4".repeat(64);
const dBad = "b".repeat(64);
const dMiss = "f".repeat(64);


test("public behavior planning enforces bounded ranges and characters", () => {
  const entry = makeTrainEntry(1, { rounds: 80 });
  const range = planBehaviorScope({ experiments: [entry] }, {
    seriesId: "s-beh", fromRound: 1, toRound: MAX_BEHAVIOR_ROUND_SPAN + 1,
  });
  assert.equal(range.ok, false);
  assert.equal(range.error.code, "RANGE_TOO_LARGE");
  assert.deepEqual(range.error.details, { requestedSpan: 51, maxRoundSpan: 50, suggestedToRound: 50 });
  assert.equal(range.error.details.suggestedToRound, MAX_BEHAVIOR_ROUND_SPAN);

  const character = planBehaviorScope({ experiments: [entry] }, { seriesId: "s-beh", character: "hermit" });
  assert.equal(character.ok, false);
  assert.equal(character.error.code, "BAD_ARGS");
  assert.match(character.error.message, /character must be one of/);
});

function makeRollup(by_character) {
  return { version: 1, by_character };
}

function makeCharBucket(overrides = {}) {
  return {
    runs: 1,
    wins: 0,
    floors: 4,
    cards: { BGBodySlam: [4, 1, 1, 4, 0], BGDropkick: [2, 0, 0, 0, 0] },
    relics: { "BoardGame:BurningBlood": [1, 4, 0] },
    killed_by: { "BoardGame:Gremlin Nob": 1 },
    campfire: [1, 2],
    elites: [2, 1],
    shops: [2, 1],
    ...overrides,
  };
}

function makeTrainEntry(round, {
  seriesId = "s-beh",
  rounds = 4,
  character = "all",
  startSeed = 100,
  chunkSize = 1,
  chunkCount = 2,
  observedChunks = chunkCount,
  analyticsRevision = null,
  withTraining = true,
  summaries = null,
} = {}) {
  const results = Array.from({ length: observedChunks }, (_, chunk_index) => ({
    chunk_index,
    summary: summaries?.[chunk_index] ?? {
      count: 1,
      wins: 0,
      losses: 1,
      truncated: 0,
      act_ii: 0,
      act_iii: 0,
      combats: 2,
      combat_wins: 1,
      combat_hp: 20,
      combat_deck_size: 24,
      card_claims: 1,
      card_skips: 1,
    },
  }));
  return {
    manifest: {
      id: `${seriesId}:${round}`,
      series_id: seriesId,
      label: "beh-test",
      round,
      rounds,
      phase: "train",
      workload: "campaign_self_play",
      ascension: 0,
      character,
      start_seed: startSeed,
      chunk_size: chunkSize,
      chunk_count: chunkCount,
      model_revision: `${round}`.repeat(64),
      created_at: 1000 + round * 100,
    },
    lifecycle: { status: "active", revision: 0 },
    results,
    training: withTraining
      ? {
        completed_at: 1050 + round * 100,
        model_revision: `${round + 1}`.repeat(64),
        ...(analyticsRevision ? { analytics_revision: analyticsRevision } : {}),
      }
      : null,
  };
}

test("buildExperimentBehaviorReport matches shared UI aggregateTrends and weighted windows with unequal samples", () => {
  // 3 rounds with unequal sample sizes: R1 (9 ironclad runs), R2 (1 ironclad run), R3 (2 ironclad runs)
  const e1 = makeTrainEntry(1, {
    rounds: 3,
    character: "ironclad",
    chunkCount: 1,
    analyticsRevision: d1,
    summaries: [{
      count: 9, wins: 0, losses: 9, truncated: 0, act_ii: 3, act_iii: 0,
      combats: 18, combat_wins: 12, combat_hp: 180, combat_deck_size: 216, card_claims: 8, card_skips: 2,
    }],
  });
  const e2 = makeTrainEntry(2, {
    rounds: 3,
    character: "ironclad",
    chunkCount: 1,
    analyticsRevision: d2,
    summaries: [{
      count: 1, wins: 0, losses: 1, truncated: 0, act_ii: 0, act_iii: 0,
      combats: 2, combat_wins: 1, combat_hp: 10, combat_deck_size: 20, card_claims: 0, card_skips: 1,
    }],
  });
  const e3 = makeTrainEntry(3, {
    rounds: 3,
    character: "ironclad",
    chunkCount: 1,
    analyticsRevision: d3,
    summaries: [{
      count: 2, wins: 1, losses: 1, truncated: 0, act_ii: 2, act_iii: 1,
      combats: 6, combat_wins: 5, combat_hp: 90, combat_deck_size: 72, card_claims: 2, card_skips: 2,
    }],
  });

  const rollups = new Map([
    [d1, makeRollup({
      ironclad: makeCharBucket({
        runs: 9, wins: 0, floors: 18,
        cards: { BGBodySlam: [10, 2, 1, 4, 0], BGDropkick: [4, 0, 0, 0, 0] },
        relics: { "BoardGame:BurningBlood": [9, 18, 0] },
        killed_by: { "BoardGame:Gremlin Nob": 9 },
        campfire: [3, 6], elites: [4, 1], shops: [5, 2],
      }),
    })],
    [d2, makeRollup({
      ironclad: makeCharBucket({
        runs: 1, wins: 0, floors: 4,
        cards: { BGBodySlam: [2, 1, 0, 4, 0] },
        relics: { "BoardGame:BurningBlood": [1, 4, 0] },
        killed_by: { "BoardGame:2 Louse": 1 },
        campfire: [1, 0], elites: [0, 0], shops: [1, 0],
      }),
    })],
    [d3, makeRollup({
      ironclad: makeCharBucket({
        runs: 2, wins: 1, floors: 20,
        cards: { BGBodySlam: [4, 3, 2, 30, 2], BGInflame: [3, 3, 1, 30, 2] },
        relics: { "BoardGame:BurningBlood": [2, 20, 1], "BoardGame:Anchor": [1, 12, 1] },
        killed_by: { "BoardGame:Gremlin Nob": 1 },
        campfire: [0, 4], elites: [2, 2], shops: [3, 1],
      }),
    })],
  ]);

  const replica = { experiments: [e1, e2, e3] };
  const planned = planBehaviorScope(replica, { seriesId: "s-beh", fromRound: 1, toRound: 3, character: "ironclad" });
  assert.equal(planned.ok, true);
  assert.deepEqual(planned.scope.digestsToFetch, [d1, d2, d3]);

  const rollupOutcomes = new Map([...rollups.entries()].map(([k, rollup]) => [k, { status: "loaded", rollup }]));
  const built = buildExperimentBehaviorReport(planned.scope, { rollupOutcomes });
  assert.equal(built.ok, true);
  const r = built.report;

  // Compare directly against UI aggregateTrends().
  const uiView = aggregateTrends([e1, e2, e3], rollups, { ascension: 0, series: "s-beh", character: "ironclad" });
  assert.equal(r.mix.runs, uiView.mix.runs);
  assert.equal(r.mix.meanFloors, uiView.mix.meanFloors);
  assert.equal(r.mix.winRate, uiView.mix.winRate);
  assert.equal(r.mix.restRate, uiView.mix.restRate);
  assert.equal(r.mix.smithRate, uiView.mix.smithRate);
  assert.equal(r.mix.eliteWinRate, uiView.mix.eliteWinRate);
  assert.equal(r.mix.buysPerRun, uiView.mix.buysPerRun);
  assert.equal(r.mix.removalsPerRun, uiView.mix.removalsPerRun);
  assert.equal(r.tables.runEnders.losses, uiView.losses);

  // Cards, relics, run-enders match UI calculations.
  for (const uiCard of uiView.cards) {
    const cliCard = r.tables.cards.rows.find((c) => c.key === uiCard.key);
    assert.ok(cliCard);
    assert.equal(cliCard.offered, uiCard.offered);
    assert.equal(cliCard.picked, uiCard.picked);
    assert.equal(cliCard.upgraded, uiCard.upgraded);
    assert.equal(cliCard.pickRate, uiCard.pickRate);
    assert.equal(cliCard.avgFloors, uiCard.avgFloors);
    assert.equal(cliCard.winRate, uiCard.winRate);
    assert.equal(cliCard.pickRateDelta, uiCard.pickRateDelta);
  }
  for (const uiRelic of uiView.relics) {
    const cliRelic = r.tables.relics.rows.find((x) => x.key === uiRelic.key);
    assert.equal(cliRelic.acquired, uiRelic.acquired);
    assert.equal(cliRelic.avgFloors, uiRelic.avgFloors);
    assert.equal(cliRelic.winRate, uiRelic.winRate);
  }
  for (const uiEnder of uiView.runEnders) {
    const cliEnder = r.tables.runEnders.rows.find((x) => x.key === uiEnder.key);
    assert.equal(cliEnder.deaths, uiEnder.deaths);
    assert.equal(cliEnder.lossShare, uiEnder.lossShare);
  }

  // Weighted windows with unequal samples: early = [R1, R2] -> floors = (18 + 4) / (9 + 1) = 2.2 (NOT mean(2, 4)=3).
  assert.deepEqual(r.windowSplit.earlyRounds, [1, 2]);
  assert.deepEqual(r.windowSplit.lateRounds, [3]);
  assert.equal(r.windows.floors.early.numerator, 22);
  assert.equal(r.windows.floors.early.denominator, 10);
  assert.equal(r.windows.floors.early.value, 2.2);
  assert.equal(r.windows.floors.late.numerator, 20);
  assert.equal(r.windows.floors.late.denominator, 2);
  assert.equal(r.windows.floors.late.value, 10);

  // Zero-denominator metric (R2 eliteWins has 0 elite entries -> status: "zero_denominator", distinct from "missing").
  assert.equal(r.rounds[1].metrics.eliteWins.status, "zero_denominator");
  assert.equal(r.rounds[1].metrics.eliteWins.numerator, 0);
  assert.equal(r.rounds[1].metrics.eliteWins.denominator, 0);
  assert.equal(r.rounds[1].metrics.eliteWins.value, null);
  assert.equal(r.behaviorCoverage.perMetric.eliteWins.zeroDenominatorRounds, 1);
  assert.equal(r.behaviorCoverage.perMetric.eliteWins.contributingRounds, 2);
});

test("sparse range distinguishes missing manifest, missing training report, partial results, unavailable/invalid rollups, and keeps fixed windows", () => {
  // Requested R1..R6:
  // R1: complete + loaded rollup
  // R2: missing manifest (gap stays in early window [R1, R2, R3]!)
  // R3: trained + unavailable rollup, complete results -> result-summary metrics still available!
  // R4: missing training report, complete results -> result-summary metrics still available!
  // R5: trained + invalid rollup
  // R6: trained + loaded rollup, PARTIAL results (1/2 chunks) -> loss denominator incomplete!
  const e1 = makeTrainEntry(1, { rounds: 6, character: "ironclad", chunkCount: 1, analyticsRevision: d1 });
  const e3 = makeTrainEntry(3, { rounds: 6, character: "ironclad", chunkCount: 1, analyticsRevision: dMiss });
  const e4 = makeTrainEntry(4, { rounds: 6, character: "ironclad", chunkCount: 1, withTraining: false });
  const e5 = makeTrainEntry(5, { rounds: 6, character: "ironclad", chunkCount: 1, analyticsRevision: dBad });
  const e6 = makeTrainEntry(6, { rounds: 6, character: "ironclad", chunkCount: 2, observedChunks: 1, analyticsRevision: d4 });

  const planned = planBehaviorScope(
    { experiments: [e1, e3, e4, e5, e6] },
    { seriesId: "s-beh", fromRound: 1, toRound: 6, character: "ironclad" },
  );
  assert.equal(planned.ok, true);
  assert.deepEqual(planned.scope.digestsToFetch, [d1, dMiss, dBad, d4]);

  const rollupOutcomes = new Map([
    [d1, { status: "loaded", rollup: makeRollup({ ironclad: makeCharBucket() }) }],
    [dMiss, { status: "unavailable", reason: "No peers are connected." }],
    [dBad, { status: "invalid", reason: "Unsupported rollup version: 99." }],
    [d4, { status: "loaded", rollup: makeRollup({ ironclad: makeCharBucket({ floors: 6 }) }) }],
  ]);

  const built = buildExperimentBehaviorReport(planned.scope, { rollupOutcomes });
  const r = built.report;

  assert.deepEqual(r.behaviorCoverage.missingManifestRounds, [2]);
  assert.deepEqual(r.behaviorCoverage.unavailableRollupRounds, [3]);
  assert.deepEqual(r.behaviorCoverage.missingTrainingReportRounds, [4]);
  assert.deepEqual(r.behaviorCoverage.invalidRollupRounds, [5]);
  assert.deepEqual(r.behaviorCoverage.partialResultRounds, [6]);
  assert.deepEqual(r.behaviorCoverage.loadedRollupRounds, [1, 6]);

  // Fixed requested-round windows: early=[1,2,3], late=[4,5,6] (gap R2 does NOT disappear).
  assert.deepEqual(r.windowSplit.earlyRounds, [1, 2, 3]);
  assert.deepEqual(r.windowSplit.lateRounds, [4, 5, 6]);

  // Missing/unavailable rollup at R3 and missing training report at R4 still leave result-summary metrics available!
  assert.equal(r.rounds[2].rollupStatus, "unavailable");
  assert.equal(r.rounds[2].metrics.floors.status, "missing");
  assert.equal(r.rounds[2].metrics.claims.status, "ok");
  assert.equal(r.rounds[3].status, "missing_training_report");
  assert.equal(r.rounds[3].metrics.claims.status, "ok");

  // Per-metric coverage is distinct from fetched blob count (2 blobs loaded, but 4 rounds contribute to claims!).
  assert.equal(r.behaviorCoverage.rollupFetch.digestsLoaded, 2);
  assert.equal(r.behaviorCoverage.perMetric.floors.contributingRounds, 2);
  assert.equal(r.behaviorCoverage.perMetric.claims.contributingRounds, 4);

  // Partial results at R6 invalidate the complete loss denominator.
  assert.equal(r.behaviorCoverage.lossDenominator.complete, false);
  assert.equal(r.tables.runEnders.lossDenominatorComplete, false);
  assert.equal(r.tables.runEnders.losses, null);
  assert.equal(r.tables.runEnders.rows[0].lossShare, null);
});

test("fetchBehaviorRollups deduplicates digests, bounds concurrency, and cancels on timeout or close", async () => {
  let active = 0;
  let maxActive = 0;
  const started = [];
  const digests = [d1, d1, d2, d3, d4, dBad, dMiss];

  const res = await fetchBehaviorRollups({
    digests,
    concurrency: 2,
    timeoutMs: 120,
    loadAnalytics: async (digest, { signal }) => {
      started.push(digest);
      active += 1;
      maxActive = Math.max(maxActive, active);
      try {
        if (digest === d1 || digest === d2) {
          await new Promise((r) => setTimeout(r, 10));
          return makeRollup({ ironclad: makeCharBucket() });
        }
        if (digest === d3) {
          return makeRollup({ ironclad: { ...makeCharBucket(), cards: { Strike: [1, 2] } } });
        }
        // Hang until aborted by timeout
        await new Promise((resolve, reject) => {
          signal.addEventListener("abort", () => reject(new Error("aborted")), { once: true });
        });
      } finally {
        active -= 1;
      }
    },
  });

  assert.ok(maxActive <= 2, `concurrency exceeded: ${maxActive}`);
  assert.equal(res.fetchMeta.timedOut, true);
  assert.equal(res.rollupOutcomes.get(d1).status, "loaded");
  assert.equal(res.rollupOutcomes.get(d2).status, "loaded");
  assert.equal(res.rollupOutcomes.get(d3).status, "invalid");
  assert.match(res.rollupOutcomes.get(d3).reason, /rollup|card/i);
  assert.equal(started.filter((x) => x === d1).length, 1, "duplicate digest must only be fetched once");
  assert.ok(
    ["timeout", "skipped_timeout"].includes(res.rollupOutcomes.get(dMiss).status),
    `expected timeout/skipped_timeout for tail digest, got ${res.rollupOutcomes.get(dMiss).status}`,
  );
});

test("fetchBehaviorRollups uses its default timeout when omitted", async () => {
  const res = await fetchBehaviorRollups({
    digests: [d1],
    loadAnalytics: async () => makeRollup({ ironclad: makeCharBucket() }),
  });
  assert.equal(res.fetchMeta.timedOut, false);
  assert.equal(res.rollupOutcomes.get(d1).status, "loaded");
});

test("behavior metrics share missing versus zero semantics and reject unscoped or evaluation results", () => {
  const entry = makeTrainEntry(1, {
    rounds: 1, character: "ironclad", chunkCount: 1, chunkSize: 2, withTraining: false,
    summaries: [{ count: 0, losses: 0, act_ii: 0, act_iii: 0, combats: 0, combat_wins: 0,
      combat_hp: 0, combat_deck_size: 0, card_claims: 0 }],
  });
  const evalEntry = { ...entry, manifest: { ...entry.manifest, id: "s-beh:1:eval", phase: "eval" } };
  const plan = planBehaviorScope({ experiments: [entry, evalEntry] }, {
    seriesId: "s-beh", fromRound: 1, toRound: 1, character: "ironclad",
  });
  assert.equal(plan.ok, true);
  assert.equal(plan.scope.requestedRounds.length, 1);
  const report = buildExperimentBehaviorReport(plan.scope).report;
  assert.equal(report.rounds[0].resultCoverage.status, "unscoped_chunk_size");
  assert.equal(report.rounds[0].metrics.claims.status, "missing");

  entry.manifest.chunk_size = 1;
  const completePlan = planBehaviorScope({ experiments: [entry] }, {
    seriesId: "s-beh", fromRound: 1, toRound: 1, character: "ironclad",
  });
  const completeReport = buildExperimentBehaviorReport(completePlan.scope).report;
  assert.equal(completeReport.rounds[0].metrics.combatWins.status, "zero_denominator");
  assert.equal(completeReport.rounds[0].metrics.claims.status, "missing");
  assert.equal(completeReport.rounds[0].metrics.deaths.status, "missing");

  entry.results[0].summary.card_skips = 0;
  entry.training = { analytics_revision: null };
  const zeroPlan = planBehaviorScope({ experiments: [entry] }, {
    seriesId: "s-beh", fromRound: 1, toRound: 1, character: "ironclad",
  });
  const zeroReport = buildExperimentBehaviorReport(zeroPlan.scope).report;
  assert.equal(zeroReport.rounds[0].metrics.claims.status, "zero_denominator");
  assert.equal(zeroReport.rounds[0].metrics.skips.status, "zero_denominator");
});

test("a loaded rollup without the requested character bucket contributes no zero counts", () => {
  const first = makeTrainEntry(1, { rounds: 2, character: "all", startSeed: 100, chunkCount: 1, analyticsRevision: d1 });
  const second = makeTrainEntry(2, { rounds: 2, character: "ironclad", chunkCount: 1, analyticsRevision: d2 });
  const plan = planBehaviorScope({ experiments: [first, second] }, {
    seriesId: "s-beh", fromRound: 1, toRound: 2, character: "ironclad",
  });
  const report = buildExperimentBehaviorReport(plan.scope, { rollupOutcomes: new Map([
    [d1, { status: "loaded", rollup: makeRollup({ silent: makeCharBucket() }) }],
    [d2, { status: "loaded", rollup: makeRollup({ ironclad: makeCharBucket({
      cards: { BGBodySlam: [2, 1, 0, 4, 0] },
    }) }) }],
  ]) }).report;

  assert.equal(report.rounds[0].rollupStatus, "loaded");
  assert.equal(report.rounds[0].metrics.floors.status, "missing");
  assert.equal(report.rounds[1].metrics.floors.status, "ok");
  assert.equal(report.tables.cards.rows.find(({ key }) => key === "BGBodySlam").contributingRounds, 1);
  assert.equal(report.behaviorCoverage.lossDenominator.losses, null);
});

test("behavior rollup loss denominator preserves complete zero and rejects incomplete coverage", () => {
  const entries = [1, 2].map((n) => makeTrainEntry(n, {
    rounds: 2, character: "ironclad", chunkCount: 1, analyticsRevision: n === 1 ? d1 : d2,
    summaries: [{ count: 1, wins: 0, losses: 0, truncated: 0, act_ii: 0, act_iii: 0,
      combats: 0, combat_wins: 0, combat_hp: 0, combat_deck_size: 0, card_claims: 0, card_skips: 0 }],
  }));
  const outcomes = new Map([[d1, { status: "loaded", rollup: makeRollup({
    ironclad: makeCharBucket({ killed_by: { "BoardGame:Gremlin Nob": 1 } }),
  }) }], [d2, { status: "loaded", rollup: makeRollup({
    ironclad: makeCharBucket({ killed_by: {} }),
  }) }]]);
  const scope = planBehaviorScope({ experiments: entries }, { seriesId: "s-beh", fromRound: 1, toRound: 2, character: "ironclad" }).scope;
  const report = () => buildExperimentBehaviorReport(scope, { rollupOutcomes: outcomes }).report;
  assert.equal(report().behaviorCoverage.lossDenominator.losses, 0);
  assert.equal(report().tables.runEnders.rows[0].lossShare, null);
  entries[1].results[0].summary.losses = undefined;
  assert.equal(report().behaviorCoverage.lossDenominator.losses, null);
  assert.equal(report().tables.runEnders.rows[0].lossShare, null);
});
