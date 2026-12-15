import assert from "node:assert/strict";
import test from "node:test";
import { cardCounts, cardResearch, cardWindows, metricPoints, trainingBehavior } from "./training_behavior.js";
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
    wins: 0, cards, campfire: [1, 2], elites: [1, 0], shops: [0, 0], killed_by: { Slime: losses } } } }]];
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
  const [a, b, c] = [fixture(1, { cards: { Defend: [4, 1, 0], Rare: [1, 1, 0] } }),
    fixture(2, { cards: { Defend: [8, 6, 2] } }), fixture(3, { cards: {} })];
  const rounds = trainingBehavior([a[0], b[0]], new Map([a[1], b[1]]), { ascension: 0, character: "all" });
  const card = { key: "Defend", picked: 7, offered: 12, upgraded: 2 };
  assert.equal(cardResearch([card, { key: "Rare", picked: 1, offered: 1, upgraded: 0 }], rounds, 1)
    .find(({ label }) => label === "Selection rose").card.delta, .5);
  assert.equal(cardResearch([card], rounds, 5).some(({ label }) => label === "Selection rose"), false);
  assert.deepEqual(cardWindows(rounds, "Defend").map(({ counts }) => counts), [[1, 4], [6, 8]]);
  const [empty] = trainingBehavior([c[0]], new Map([c[1]]), { ascension: 0, character: "all" });
  assert.deepEqual(cardCounts(empty, "Defend"), [0, 0]);
  assert.deepEqual(cardWindows([empty], "Defend"), []);
});
