import assert from "node:assert/strict";
import test from "node:test";
import { cardCounts, cardResearch, metricPoints, trainingBehavior } from "./training_behavior.js";
import { scopedResultSummary, scopedRollupCounts } from "./round_aggregation.js";
import { compareWindows } from "./trends.js";

function fixture(round, { series = "study", count = 1, claims = 0, losses = count, cards = {} } = {}) {
  const id = `${series}:${round}`;
  return [{
    manifest: { id, phase: "train", round, created_at: round, series_id: series,
      ascension: 0, chunk_size: 1, chunk_count: 1, start_seed: 4, character: "all" },
    results: [{ chunk_index: 0, summary: {
      count, losses, card_claims: claims, card_skips: count - claims, act_ii: 0, act_iii: 0,
      combats: 0, combat_wins: 0, combat_hp: 0, combat_deck_size: 0,
    } }],
    training: { analytics_revision: id },
  }, [id, { version: 1, by_character: { ironclad: { runs: count, floors: 2 * count,
    wins: 0, cards, relics: {}, campfire: [1, 2], elites: [1, 0], shops: [0, 0],
    killed_by: { Slime: losses } } } }]];
}

test("uses weighted counts across non-overlapping windows and scopes them to a series and character", () => {
  const [a, b, c, other] = [fixture(1, { count: 9, claims: 8 }), fixture(2), fixture(3), fixture(4, { series: "other" })];
  const experiments = [a[0], b[0], c[0], other[0]];
  const rollups = new Map([a[1], c[1], other[1]]);
  const filters = { ascension: 0, character: "ironclad", series: "study" };
  const data = trainingBehavior(experiments, rollups, filters);
  assert.deepEqual(data.map(({ label }) => label), ["R1", "R2", "R3"]);
  const reward = compareWindows(data, ({ metrics }) => metrics.claims);
  assert.deepEqual(reward.map(({ rounds, counts }) => [rounds, counts]), [[["R1", "R2"], [8, 10]], [["R3"], [0, 1]]]);
  assert.deepEqual(reward.map(({ value }) => value), [.8, 0]);
  const rollupOnly = compareWindows(data, ({ metrics }) => metrics.campfire);
  assert.deepEqual(rollupOnly.map(({ loaded, counts }) => [loaded, counts]), [[1, [2, 3]], [1, [2, 3]]]);
  assert.deepEqual(metricPoints(data, ({ metrics }) => metrics.combatWins).map(({ value }) => value), [null, null, null]);
  assert.deepEqual(trainingBehavior(experiments, rollups, { ...filters, character: "silent" }), []);
});

test("card discovery uses offer counts in both windows and does not rank one-off cards", () => {
  const [a, b, c] = [fixture(1, { cards: { Defend: [4, 1, 0, 1, 0], Rare: [1, 1, 0, 1, 0] } }),
    fixture(2, { cards: { Defend: [8, 6, 2, 2, 1] } }), fixture(3, { cards: {} })];
  const rounds = trainingBehavior([a[0], b[0]], new Map([a[1], b[1]]), { ascension: 0, character: "all" });
  const card = { key: "Defend", picked: 7, offered: 12, upgraded: 2 };
  assert.equal(cardResearch([card, { key: "Rare", picked: 1, offered: 1, upgraded: 0 }], rounds, 1)
    .find(({ label }) => label === "Selection rose").card.delta, .5);
  assert.equal(cardResearch([card], rounds, 5).some(({ label }) => label === "Selection rose"), false);
  const [empty] = trainingBehavior([c[0]], new Map([c[1]]), { ascension: 0, character: "all" });
  assert.deepEqual(cardCounts(empty, "Defend"), [0, 0]);
});

test("training metrics preserve missing and zero counts, and exclude evaluation rounds", () => {
  const [train, digest] = fixture(1, { count: 0, claims: 0, losses: 0 });
  train.results[0].summary = { ...train.results[0].summary, card_skips: 0 };
  const evaluation = { ...train, manifest: { ...train.manifest, id: "eval", phase: "eval" } };
  const [row] = trainingBehavior([train, evaluation], new Map([digest]),
    { ascension: 0, series: "all", character: "ironclad" });
  assert.equal(row.losses, 0);
  assert.deepEqual(row.metrics.claims, [0, 0]);
  assert.deepEqual(row.metrics.deaths, [0, 0]);

  delete train.results[0].summary.card_skips;
  const [missingChoice] = trainingBehavior([train], new Map([digest]),
    { ascension: 0, series: "all", character: "ironclad" });
  assert.equal(missingChoice.metrics.claims, undefined);
  assert.equal(missingChoice.metrics.skips, undefined);

  train.results = [{ chunk_index: 0, summary: { ...train.results[0].summary, card_skips: 0 } }];
  train.manifest.character = "ironclad";
  const [otherCharacter] = trainingBehavior([train], new Map([digest]),
    { ascension: 0, series: "all", character: "silent" });
  assert.equal(otherCharacter, undefined);
});

test("specific-character result counts require one run per chunk", () => {
  const [entry, digest] = fixture(1);
  entry.manifest.chunk_size = 2;
  const [row] = trainingBehavior([entry], new Map([digest]),
    { ascension: 0, series: "all", character: "ironclad" });
  assert.deepEqual(row.metrics, {
    floors: [2, 1], wins: [0, 1], upgrades: [0, 1], campfire: [2, 3], resting: [1, 3],
    elites: [1, 1], eliteWins: [0, 1], buys: [0, 1], removals: [0, 1],
  });
  assert.equal(row.losses, undefined);
});

test("shared per-round helpers reject evaluation results and non-v1 rollup schemas", () => {
  const [entry, digest] = fixture(1);
  const evaluation = { ...entry, manifest: { ...entry.manifest, phase: "eval" } };
  assert.equal(scopedResultSummary(evaluation, "all").status, "missing");
  const mixed = { version: 1, by_character: {
    ironclad: { runs: 1, wins: 0, floors: 1, campfire: [0, 0], elites: [0, 0], shops: [0, 0],
      cards: { Shared: [1, 1, 0] }, relics: {}, killed_by: {} },
    silent: { runs: 1, wins: 0, floors: 1, campfire: [0, 0], elites: [0, 0], shops: [0, 0],
      cards: { Shared: [1, 1, 0, 1, 0] }, relics: {}, killed_by: {} },
  } };
  assert.equal(scopedRollupCounts(mixed, "all"), null);
  const compact = { version: 1, by_character: { ironclad: mixed.by_character.ironclad } };
  assert.equal(scopedRollupCounts(compact, "ironclad"), null);
  const missingRelicRow = { ...mixed.by_character.silent };
  delete missingRelicRow.relics;
  const missingRelics = { version: 1, by_character: { silent: missingRelicRow } };
  assert.equal(scopedRollupCounts(missingRelics, "silent"), null);
});
