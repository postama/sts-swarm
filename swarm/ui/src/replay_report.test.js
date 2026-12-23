import assert from "node:assert/strict";
import { test } from "node:test";
import {
  DEFAULT_ANALYZE_EXAMPLE_LIMIT,
  DEFAULT_ANALYZE_LIMIT,
  DEFAULT_REPLAY_WINDOW_SIZE,
  executeRoundReplay,
  executeRoundsAnalyze,
  MAX_ANALYZE_EXAMPLE_LIMIT,
  MAX_ANALYZE_LIMIT,
  MAX_REPLAY_WINDOW_SIZE,
  validateRoundReplayParams,
  validateRoundsAnalyzeParams,
} from "./replay_report.js";
import { buildRoundsCompareReport } from "./observer_reports.js";

const ENGINE = "e".repeat(64);
const MODEL_1 = "1".repeat(64);
const MODEL_2 = "2".repeat(64);

function makeDigest(tag) {
  return tag.replace(/[^0-9a-f]/g, "a").padEnd(64, "0").slice(0, 64);
}

function makeEvalEntry(seriesId, round, modelRevision, rows) {
  const manifest = {
    id: `${seriesId}:r${round}:eval`,
    series_id: seriesId,
    label: "test-series",
    round,
    rounds: 3,
    phase: "eval",
    eval_panel: "development",
    workload: "campaign_self_play",
    character: "all",
    ascension: 0,
    simulations: 4,
    width: 16,
    layers: 1,
    heads: 2,
    learning_rate: 0.003,
    chunk_size: 1,
    chunk_count: rows.length,
    start_seed: 100,
    eval_start_seed: 100,
    eval_runs: rows.length,
    model_revision: modelRevision,
    engine_version: ENGINE,
    created_at: 1_700_000_000_000 + round * 10_000,
  };
  const results = rows.map((row, chunk_index) => ({
    type: "result",
    manifest_id: manifest.id,
    chunk_index,
    peer_id: "peer-1",
    digest: row.digest ?? makeDigest(`${round}0${chunk_index}`),
    summary: {
      count: 1,
      wins: row.win ? 1 : 0,
      losses: row.win || row.capped ? 0 : 1,
      truncated: row.capped ? 1 : 0,
      hp: row.win ? 40 : (row.capped ? 20 : 0),
      decisions: 20 + row.floors * 3,
      act_ii: Number(row.floors >= 8),
      act_iii: Number(row.floors >= 14),
      total_floors: row.floors,
      combats: 2,
      combat_wins: row.win ? 2 : 1,
      combat_hp: 20,
      combat_deck_size: 20,
      card_claims: 1,
      card_skips: 1,
    },
  }));
  return { manifest, lifecycle: { status: "active", revision: 0 }, results, training: null };
}

function makeTrace({
  encounter = "Jaw Worm",
  outcome = "won",
  exitHp = 60,
  openingCard = { key: "BGStrike", name: "Strike" },
  campfireAction = "smith",
  repeatFloor = false,
  turnsCount = 1,
} = {}) {
  const combatTurns = Array.from({ length: turnsCount }, (_, idx) => ({
    number: idx + 1,
    die: 3,
    hand: [
      { key: "BGStrike", name: "Strike" },
      { key: "BGDefend", name: "Defend" },
    ],
    enemies: [{ id: "e1", key: "JawWorm", name: "Jaw Worm", hp: 10, max_hp: 10, block: 0 }],
    actions: [
      { kind: "play", card: openingCard, target_id: "e1", target: "Jaw Worm" },
      { kind: "end_turn" },
    ],
    enemy_before: { hp: 70, block: 0 },
    enemy_after: { hp: exitHp, block: 0 },
  }));

  const floors = [
    {
      act: 1,
      floor: 1,
      room: "r1",
      kind: "combat",
      cleared: outcome === "won",
      before: { hp: 70, gold: 99 },
      after: { hp: exitHp, gold: 112 },
      decisions: [
        { kind: "enter_room" },
        { kind: "begin_combat" },
        { kind: "finish_combat" },
        {
          kind: "reward",
          reward: "normal",
          action: "claim",
          revealed: true,
          offered: [
            { key: "BGPommelStrike", name: "Pommel Strike" },
            { key: "BGShrugItOff", name: "Shrug It Off" },
          ],
          selected: [{ key: "BGPommelStrike", name: "Pommel Strike" }],
        },
        { kind: "finish_room" },
      ],
      combat: {
        encounter,
        outcome,
        turns: combatTurns,
      },
    },
    {
      act: 1,
      floor: repeatFloor ? 1 : 2,
      room: "r2",
      kind: "campfire",
      cleared: true,
      before: { hp: exitHp, gold: 112 },
      after: { hp: campfireAction === "rest" ? exitHp + 10 : exitHp, gold: 112 },
      decisions: [
        { kind: "enter_room" },
        campfireAction === "rest"
          ? { kind: "rest" }
          : { kind: "smith", card: { key: "BGStrike", name: "Strike" } },
        { kind: "finish_room" },
      ],
    },
  ];
  return { floors };
}

test("validateRoundReplayParams and validateRoundsAnalyzeParams enforce bounds", () => {
  assert.equal(validateRoundReplayParams({ seriesId: "", round: 1, seed: 100 }).ok, false);
  assert.equal(validateRoundReplayParams({ seriesId: "s1", round: 0, seed: 100 }).ok, false);
  assert.equal(validateRoundReplayParams({ seriesId: "s1", round: 1, seed: -1 }).ok, false);
  assert.equal(validateRoundReplayParams({ seriesId: "s1", round: 1, seed: 100, phase: "final" }).ok, false);
  assert.equal(validateRoundReplayParams({ seriesId: "s1", round: 1, seed: 100, windowSize: MAX_REPLAY_WINDOW_SIZE + 1 }).ok, false);
  assert.equal(validateRoundReplayParams({ seriesId: "s1", round: 1, seed: 100, cursor: -1 }).ok, false);
  const validReplay = validateRoundReplayParams({ seriesId: "s1", round: 2, seed: 100 });
  assert.equal(validReplay.ok, true);
  assert.equal(validReplay.params.phase, "eval");
  assert.equal(validReplay.params.windowSize, DEFAULT_REPLAY_WINDOW_SIZE);

  assert.equal(validateRoundsAnalyzeParams({ seriesId: "s1", baselineRound: 1, comparisonRound: 1 }).error.code, "INVALID_COMPARISON");
  assert.equal(validateRoundsAnalyzeParams({ seriesId: "s1", baselineRound: 1, comparisonRound: 2, limit: MAX_ANALYZE_LIMIT + 1 }).ok, false);
  assert.equal(validateRoundsAnalyzeParams({ seriesId: "s1", baselineRound: 1, comparisonRound: 2, exampleLimit: MAX_ANALYZE_EXAMPLE_LIMIT + 1 }).ok, false);
  assert.equal(validateRoundsAnalyzeParams({ seriesId: "s1", baselineRound: 1, comparisonRound: 2, character: "unknown" }).ok, false);
  assert.equal(validateRoundsAnalyzeParams({ seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [] }).ok, false);
  const validAnalyze = validateRoundsAnalyzeParams({
    seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [101, 100, 101],
  });
  assert.equal(validAnalyze.ok, true);
  assert.deepEqual(validAnalyze.params.seeds, [101, 100]);
  assert.equal(validAnalyze.params.limit, DEFAULT_ANALYZE_LIMIT);
  assert.equal(validAnalyze.params.exampleLimit, DEFAULT_ANALYZE_EXAMPLE_LIMIT);
});

test("executeRoundReplay returns bounded windows, repeat visits, navigation cursors, and preserves summary when unavailable", async () => {
  const eval1 = makeEvalEntry("s1", 1, MODEL_1, [
    { floors: 4, win: false },
    { floors: 7, win: false, capped: true },
  ]);
  const replica = { connected: 0, experiments: [eval1] };
  const trace = makeTrace({ repeatFloor: true });

  // Available cached replay with window pagination
  const page1 = await executeRoundReplay({
    replica,
    options: { seriesId: "s1", round: 1, phase: "eval", seed: 100, cursor: 0, windowSize: 4 },
    replayAvailability: () => true,
    inspect: async (_manifestId, _chunkIndex, _seed, opts) => {
      assert.equal(opts.mode, "playback");
      return trace;
    },
  });
  assert.equal(page1.ok, true);
  assert.equal(page1.report.evidenceStatus, "available");
  assert.equal(page1.report.manifestId, eval1.manifest.id);
  assert.equal(page1.report.character, "ironclad");
  assert.equal(page1.report.engineVersion, ENGINE);
  assert.equal(page1.report.modelRevision, MODEL_1);
  assert.equal(page1.report.offlinePlayback.usableOfflineWithPinnedAssets, true);
  assert.equal(page1.report.window.returned, 4);
  assert.equal(page1.report.window.hasPrevious, false);
  assert.equal(page1.report.window.hasNext, true);
  assert.equal(page1.report.window.nextCursor, 4);
  assert.deepEqual(page1.report.window.navigation.nextRequest, {
    seriesId: "s1", round: 1, phase: "eval", seed: 100, cursor: 4, windowSize: 4,
  });

  // Follow nextCursor to check repeatVisit on second floor (act 1, floor 1 visited twice)
  const page2 = await executeRoundReplay({
    replica,
    options: { seriesId: "s1", round: 1, phase: "eval", seed: 100, cursor: 8, windowSize: 10 },
    replayAvailability: () => true,
    inspect: async () => trace,
  });
  assert.equal(page2.ok, true);
  assert.equal(page2.report.window.hasPrevious, true);
  assert.equal(page2.report.window.previousCursor, 0);
  assert.ok(page2.report.window.items.some((item) => item.act === 1 && item.floor === 1 && item.repeatVisit === 2));

  // Out-of-range cursor returns INVALID_CURSOR
  const badCursor = await executeRoundReplay({
    replica,
    options: { seriesId: "s1", round: 1, phase: "eval", seed: 100, cursor: 999 },
    replayAvailability: () => true,
    inspect: async () => trace,
  });
  assert.equal(badCursor.ok, false);
  assert.equal(badCursor.error.code, "INVALID_CURSOR");

  // Outside retention preserves summary
  const outside = await executeRoundReplay({
    replica,
    options: { seriesId: "s1", round: 1, phase: "eval", seed: 101 },
    replayAvailability: () => false,
    inspect: async () => { throw new Error("should not call inspect when outside retention"); },
  });
  assert.equal(outside.ok, true);
  assert.equal(outside.report.evidenceStatus, "outside_retention");
  assert.equal(outside.report.capped, true);
  assert.equal(outside.report.floors, 7);
  assert.equal(outside.report.window, null);

  // Asset unavailable returns specific status and preserves summary
  const assetFail = await executeRoundReplay({
    replica,
    options: { seriesId: "s1", round: 1, phase: "eval", seed: 100 },
    replayAvailability: () => true,
    inspect: async () => {
      const err = new Error("Pinned playback assets are unavailable: Failed to fetch");
      err.code = "PLAYBACK_ASSET_UNAVAILABLE";
      throw err;
    },
  });
  assert.equal(assetFail.ok, true);
  assert.equal(assetFail.report.evidenceStatus, "asset_unavailable");
  assert.equal(assetFail.report.floors, 4);
  assert.equal(assetFail.report.window, null);
});

test("executeRoundsAnalyze selects by |delta| with seed tie-break, preserves full aggregates, counts unchanged opportunities, and reverses direction", async () => {
  // 4 seeds: 100 (ironclad), 101 (silent), 102 (defect), 103 (watcher)
  // Deltas: seed 100 => +3, seed 101 => -3 (tie on |delta|=3, 100 comes before 101), seed 102 => +1, seed 103 => 0
  const r1 = makeEvalEntry("s1", 1, MODEL_1, [
    { floors: 4, win: false },
    { floors: 8, win: false, capped: true },
    { floors: 5, win: false },
    { floors: 6, win: false },
  ]);
  const r2 = makeEvalEntry("s1", 2, MODEL_2, [
    { floors: 7, win: true },
    { floors: 5, win: false },
    { floors: 6, win: false },
    { floors: 6, win: false },
  ]);
  const replica = { connected: 1, experiments: [r1, r2] };

  const tracesByKey = new Map([
    [`${r1.manifest.id}:100`, makeTrace({ exitHp: 55, campfireAction: "rest", turnsCount: 2 })],
    [`${r2.manifest.id}:100`, makeTrace({ exitHp: 65, campfireAction: "smith", turnsCount: 1 })],
    [`${r1.manifest.id}:101`, makeTrace({ exitHp: 60, campfireAction: "rest", turnsCount: 2 })],
    [`${r2.manifest.id}:101`, makeTrace({ exitHp: 68, campfireAction: "smith", turnsCount: 1 })],
    [`${r1.manifest.id}:102`, makeTrace({ exitHp: 50, campfireAction: "smith", turnsCount: 1 })],
    [`${r2.manifest.id}:102`, makeTrace({ exitHp: 50, campfireAction: "smith", turnsCount: 1 })],
    [`${r1.manifest.id}:103`, makeTrace({ exitHp: 60, campfireAction: "smith", turnsCount: 1 })],
    [`${r2.manifest.id}:103`, makeTrace({ exitHp: 60, campfireAction: "smith", turnsCount: 1 })],
  ]);

  const expectedCompare = buildRoundsCompareReport(replica, { seriesId: "s1", baselineRound: 1, comparisonRound: 2 });
  assert.equal(expectedCompare.ok, true);

  // Limit=2 should pick seeds [100, 101], exampleLimit=1 caps examples without changing occurrences/affectedSeeds/eligibleOpportunities
  const analyzed = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, limit: 2, exampleLimit: 1 },
    replayAvailability: () => true,
    inspect: async (manifestId, _chunkIndex, seed) => tracesByKey.get(`${manifestId}:${seed}`),
  });
  assert.equal(analyzed.ok, true);
  assert.deepEqual(analyzed.report.selection.selectedSeeds, [100, 101]);
  assert.equal(analyzed.report.selection.candidatePopulationCount, 4);
  // Full aggregates must match rounds compare identically!
  assert.deepEqual(analyzed.report.overall, expectedCompare.report.overall);
  assert.deepEqual(analyzed.report.byCharacter, expectedCompare.report.byCharacter);
  assert.equal(analyzed.report.direction, "comparison_minus_baseline");
  assert.equal(analyzed.report.replayCoverage.requestedPairs, 2);
  assert.equal(analyzed.report.replayCoverage.inWindowEligiblePairs, 2);
  assert.equal(analyzed.report.replayCoverage.verifiedRecordings, 4);
  assert.equal(analyzed.report.replayCoverage.analyzedPairs, 2);

  // Check finding counts vs capped examples
  const campfireFinding = analyzed.report.findings.find((f) => f.pattern === "Rest → Upgrade");
  assert.ok(campfireFinding, "expected Rest → Upgrade finding");
  assert.equal(campfireFinding.occurrences, 2);
  assert.equal(campfireFinding.affectedSeeds, 2);
  assert.equal(campfireFinding.eligibleOpportunities, 2);
  assert.equal(campfireFinding.examplesReturned, 1);
  assert.equal(campfireFinding.examplesTruncated, true);
  assert.equal(campfireFinding.examples.length, 1);
  const ex = campfireFinding.examples[0];
  assert.equal(ex.replayRefs.baseline.round, 1);
  assert.equal(ex.replayRefs.comparison.round, 2);

  // Reopen the referenced cursor via executeRoundReplay and confirm it points to the campfire action
  const reopened = await executeRoundReplay({
    replica,
    options: { ...ex.replayRefs.baseline, windowSize: 1 },
    replayAvailability: () => true,
    inspect: async (manifestId, _chunkIndex, seed) => tracesByKey.get(`${manifestId}:${seed}`),
  });
  assert.equal(reopened.ok, true);
  assert.equal(reopened.report.window.items[0].cursor, ex.baselineCursor);
  assert.equal(reopened.report.window.items[0].actionKind, "rest");

  // Unchanged qualifying opportunities (e.g., Room destination, Card rewards) are preserved
  const unchangedOpp = analyzed.report.opportunities.find(
    (o) => o.category === "Routes" && o.context === "Room destination",
  );
  assert.ok(unchangedOpp);
  assert.equal(unchangedOpp.unchanged, unchangedOpp.eligible);
  assert.equal(unchangedOpp.changed, 0);

  // Direction reversal: swapping baseline/comparison flips Rest → Upgrade to Upgrade → Rest and Fewer -> More recorded turns
  const reversed = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 2, comparisonRound: 1, seeds: [100, 101] },
    replayAvailability: () => true,
    inspect: async (manifestId, _chunkIndex, seed) => tracesByKey.get(`${manifestId}:${seed}`),
  });
  assert.equal(reversed.ok, true);
  assert.ok(reversed.report.findings.some((f) => f.pattern === "Upgrade → Rest" && f.occurrences === 2));
  assert.ok(reversed.report.findings.some((f) => f.pattern === "More recorded turns" && f.occurrences === 2));

  // Character filter applies ONLY to replay analysis; aggregate comparison stays full 4-seed population!
  const silentOnly = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, character: "silent" },
    replayAvailability: () => true,
    inspect: async (manifestId, _chunkIndex, seed) => tracesByKey.get(`${manifestId}:${seed}`),
  });
  assert.equal(silentOnly.ok, true);
  assert.deepEqual(silentOnly.report.selection.selectedSeeds, [101]);
  assert.equal(silentOnly.report.overall.pairs, 4);
  assert.deepEqual(silentOnly.report.overall, expectedCompare.report.overall);
});

test("executeRoundsAnalyze classifies missing/outside/invalid/timed-out without substituting seeds and recovers on follow-up", async () => {
  const r1 = makeEvalEntry("s1", 1, MODEL_1, [
    { floors: 4 },
    { floors: 5 },
    { floors: 6 },
    { floors: 7 },
  ]);
  const r2 = makeEvalEntry("s1", 2, MODEL_2, [
    { floors: 8 },
    { floors: 8 },
    { floors: 8 },
    { floors: 8 },
  ]);
  const replica = { connected: 1, experiments: [r1, r2] };
  const trace = makeTrace();
  const outsideDigest = r1.results[1].digest; // seed 101

  // Coverage buckets: 100 analyzed, 101 outside_retention, 102 unavailable, 103 invalid
  const mixed = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [100, 101, 102, 103] },
    replayAvailability: (digest) => digest !== outsideDigest,
    inspect: async (_manifestId, _chunkIndex, seed) => {
      if (seed === 100) return trace;
      if (seed === 102) throw new Error("No peer started the recording transfer.");
      if (seed === 103) throw new Error("Experience SHA-256 mismatch.");
      return trace;
    },
  });
  assert.equal(mixed.ok, true);
  assert.deepEqual(mixed.report.selection.selectedSeeds, [100, 101, 102, 103]);
  assert.equal(mixed.report.replayCoverage.requestedPairs, 4);
  assert.equal(mixed.report.replayCoverage.inWindowEligiblePairs, 3);
  assert.equal(mixed.report.replayCoverage.analyzedPairs, 1);
  assert.deepEqual(mixed.report.replayCoverage.outsideRetention.seeds, [101]);
  assert.deepEqual(mixed.report.replayCoverage.unavailable.seeds, [102]);
  assert.deepEqual(mixed.report.replayCoverage.invalidOrFailedReconstruction.seeds, [103]);

  // Timeout stops starting new pairs, aborts in-flight, and follow-up works
  let calls = 0;
  const timedOutRes = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [100, 101, 102], timeoutMs: 30 },
    replayAvailability: () => true,
    inspect: async (_manifestId, _chunkIndex, seed, { signal }) => {
      calls += 1;
      if (seed === 100) return trace;
      return await new Promise((_resolve, reject) => {
        signal.addEventListener("abort", () => reject(signal.reason), { once: true });
      });
    },
  });
  assert.equal(timedOutRes.ok, true);
  assert.equal(timedOutRes.report.replayCoverage.deadlineExceeded, true);
  assert.equal(timedOutRes.report.replayCoverage.analyzedPairs, 1);
  assert.deepEqual(timedOutRes.report.replayCoverage.timedOut.seeds, [101]);
  assert.deepEqual(timedOutRes.report.replayCoverage.unattempted.seeds, [102]);
  assert.equal(calls, 3); // 2 for seed 100, 1 aborted for seed 101, 0 for seed 102

  // Follow-up normal request succeeds cleanly
  const followUp = await executeRoundsAnalyze({
    replica,
    options: { seriesId: "s1", baselineRound: 1, comparisonRound: 2, seeds: [101] },
    replayAvailability: () => true,
    inspect: async () => trace,
  });
  assert.equal(followUp.ok, true);
  assert.equal(followUp.report.replayCoverage.analyzedPairs, 1);
});
