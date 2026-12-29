import assert from "node:assert/strict";
import { test } from "node:test";
import { aggregateTrends, matchingRounds, trendsJson, trendsMarkdown } from "./trends.js";

const card = "BGBodySlam";
const relic = "BoardGame:BurningBlood";
const killer = "BoardGame:Gremlin Nob";
const secondKiller = "BoardGame:2 Louse";

function totals(overrides = {}) {
  return {
    runs: 1, wins: 0, floors: 4,
    cards: { [card]: [4, 1, 1, 4, 0], BGDropkick: [2, 0, 0, 0, 0] },
    relics: { [relic]: [1, 4, 0] }, killed_by: { [killer]: 1 },
    campfire: [1, 2], elites: [2, 1], shops: [2, 1], ...overrides,
  };
}

function round(id, number, { outcomes = ["losses"], ...manifest } = {}) {
  return {
    manifest: {
      id: `${id}:${number}`, series_id: id, round: number, ascension: 0, phase: "train",
      workload: "campaign_self_play", character: "ironclad", created_at: number,
      chunk_size: 1, chunk_count: outcomes.length, start_seed: 100, ...manifest,
    },
    training: { analytics_revision: `${id}:${number}` },
    results: outcomes.map((outcome, chunk_index) => ({ chunk_index, summary: { losses: Number(outcome === "losses") } })),
  };
}

const first = round("alpha", 1, { character: "all", outcomes: ["losses", "truncated"] });
const second = round("alpha", 2, { outcomes: ["wins"] });
const third = round("beta", 1, { created_at: 3, character: "silent" });
const higher = round("alpha", 3, { ascension: 4 });
const evalRound = round("alpha", 4, { phase: "eval" });
const untrained = { ...round("alpha", 5), training: null };
const rollup = (by_character) => ({ version: 1, by_character });
const rollups = new Map([
  ["alpha:1", rollup({
    ironclad: totals(),
    silent: totals({
      floors: 2, cards: { [card]: [2, 1, 0, 2, 0] },
      campfire: [0, 0], elites: [0, 0], shops: [0, 0], relics: {}, killed_by: {},
    }),
  })],
  ["alpha:2", rollup({
    ironclad: totals({
      wins: 1, floors: 8, cards: { [card]: [3, 2, 1, 16, 2], BGInflame: [1, 1, 0, 8, 1] },
      campfire: [2, 0], elites: [1, 1], shops: [1, 0], relics: { [relic]: [1, 8, 1] }, killed_by: {},
    }),
  })],
  ["alpha:3", rollup({ ironclad: totals({ floors: 100 }) })],
  ["beta:1", rollup({ silent: totals({ killed_by: { [secondKiller]: 1 } }) })],
]);
const experiments = [third, higher, second, first, evalRound, untrained];
const view = (overrides = {}) => aggregateTrends(experiments, rollups, { ascension: 0, ...overrides });

test("trends merges campaign rounds and character buckets within the selected Ascension", () => {
  assert.deepEqual(matchingRounds(experiments, { ascension: 0 }), [first, second, third]);
  assert.deepEqual(matchingRounds(experiments, { ascension: 0, series: "alpha", character: "silent" }), [first]);
  assert.deepEqual(matchingRounds(experiments, { ascension: 0, character: "defect" }), []);
  assert.deepEqual(matchingRounds(experiments, { ascension: 4, series: "beta" }), []);
  assert.equal(view({ ascension: 4 }).mix.meanFloors, 100);

  const { mix, relics, runEnders, roundsLoaded, roundsTotal } = view();
  assert.equal(roundsLoaded, 3);
  assert.equal(roundsTotal, 3);
  assert.equal(view().losses, 2);
  assert.deepEqual(mix, {
    runs: 4, winRate: 1 / 4, meanFloors: 4.5,
    restRate: 1 / 2, smithRate: 1 / 2, eliteWinRate: 3 / 5, buysPerRun: 5 / 4, removalsPerRun: 1 / 2,
  });
  assert.deepEqual(relics, [{ key: relic, name: "Burning Blood", acquired: 3, avgFloors: 16 / 3, winRate: 1 / 3 }]);
  assert.deepEqual(runEnders, [
    { key: secondKiller, name: "2 Louse", deaths: 1, lossShare: 1 / 2 },
    { key: killer, name: "Gremlin Nob", deaths: 1, lossShare: 1 / 2 },
  ]);

  const ironclad = view({ character: "ironclad" });
  assert.equal(ironclad.mix.runs, 2);
  assert.equal(ironclad.runEnders[0].lossShare, 1);
  const silent = view({ series: "alpha", character: "silent" });
  assert.equal(silent.mix.runs, 1);
  assert.equal(silent.mix.meanFloors, 2);
  assert.equal(silent.mix.restRate, null);
  assert.deepEqual(silent.runEnders, []);
});

test("card rates use total offers, chronological halves, and per-pick outcome totals", () => {
  const { cards } = view({ series: "alpha", character: "ironclad", sortBy: "offered" });
  assert.deepEqual(cards[0], {
    key: card, name: "Body Slam", offered: 7, picked: 3, upgraded: 2, pickRate: 3 / 7,
    avgFloors: 20 / 3, winRate: 2 / 3, pickRateDelta: 2 / 3 - 1 / 4,
  });
  assert.equal(cards[1].pickRate, 0);
  assert.equal(cards[1].pickRateDelta, null);
  assert.equal(cards[1].avgFloors, null);
  assert.equal(cards[2].pickRateDelta, null);
  assert.equal(view().cards.find(({ key }) => key === card).pickRateDelta, null);
  assert.equal(view().cards.find(({ key }) => key === "BGDropkick").pickRateDelta, null);
  const noOffers = round("beta", 2, { created_at: 4 });
  const sparse = aggregateTrends([first, second, third, noOffers], new Map([
    ...rollups, ["beta:2", rollup({ ironclad: totals({ cards: {} }) })],
  ]), { ascension: 0, character: "ironclad" });
  assert.equal(sparse.cards.find(({ key }) => key === card).pickRateDelta, null);
  assert.deepEqual(view({ minOffers: 5 }).cards.map(({ key }) => key), [card]);
  assert.deepEqual(view({ sortBy: "offered", direction: "asc" }).cards.map(({ key }) => key),
    ["BGInflame", "BGDropkick", card]);
  assert.equal(view({ series: "alpha", sortBy: "pickRateDelta", direction: "asc" }).cards[0].key, card);
});

test("invalid v1 rollups cannot add compact card tuples to card outcome rates", () => {
  const entries = [round("schema", 1), round("schema", 2), round("schema", 3)];
  const valid = totals({ cards: { [card]: [5, 3, 1, 10, 0] }, relics: {} });
  const compact = totals({ cards: { [card]: [100, 80, 60] }, relics: {} });
  const missingRelics = { ...totals({ cards: { [card]: [100, 80, 60, 40, 20] } }) };
  delete missingRelics.relics;
  const result = aggregateTrends(entries, new Map([
    ["schema:1", rollup({ ironclad: valid })],
    ["schema:2", rollup({ ironclad: compact })],
    ["schema:3", rollup({ ironclad: missingRelics })],
  ]), { ascension: 0, character: "ironclad" });
  assert.equal(result.roundsLoaded, 1);
  assert.deepEqual(result.cards.find(({ key }) => key === card), {
    key: card, name: "Body Slam", offered: 5, picked: 3, upgraded: 1, pickRate: 3 / 5,
    avgFloors: 10 / 3, winRate: 0, pickRateDelta: null,
  });
  assert.equal(JSON.stringify(result).includes("NaN"), false);
});

test("pending rollups and result sync are represented without inventing observations", () => {
  const partial = aggregateTrends([first, second], new Map([["alpha:1", rollups.get("alpha:1")]]), { ascension: 0 });
  assert.equal(partial.roundsLoaded, 1);
  assert.equal(partial.roundsTotal, 2);
  assert.equal(partial.cards.find(({ key }) => key === card).pickRateDelta, null);
  const syncing = aggregateTrends([{ ...first, results: [] }], rollups, { ascension: 0 });
  assert.equal(syncing.runEnders[0].lossShare, null);
  assert.equal(syncing.losses, null);
});

test("catalog names and exports use the filtered, sorted dashboard view", () => {
  const filtered = view({ series: "alpha", character: "ironclad", minOffers: 5 });
  const markdown = trendsMarkdown(filtered);
  assert.match(markdown, /- Ascension: 0\n- Series: alpha\n- Character: Ironclad\n- Min offers: 5/);
  assert.match(markdown, /\| Body Slam \| 42\.9% \| 3 \| 7 \| 2 \| 6\.7 \| 66\.7% \| \+41\.7 pp \|/);
  assert.match(markdown, /### Top Run-Enders[\s\S]+\| Gremlin Nob \| 1 \| 100\.0% \|/);
  assert.doesNotMatch(markdown, /Dropkick/);
  assert.deepEqual(JSON.parse(trendsJson(filtered)), filtered);
});

test("relics and run-enders can sort numerically and reverse by name", () => {
  const secondRelic = "BoardGame:Anchor";
  const data = new Map(rollups);
  data.set("beta:1", rollup({ silent: totals({
    relics: { [secondRelic]: [1, 9, 1] }, killed_by: { [secondKiller]: 1 },
  }) }));
  const { relics, runEnders } = aggregateTrends(experiments, data, {
    ascension: 0, relicSort: { key: "avgFloors", direction: "desc" },
    runEnderSort: { key: "name", direction: "desc" },
  });
  assert.deepEqual(relics.map(({ key }) => key), [secondRelic, relic]);
  assert.deepEqual(runEnders.map(({ key }) => key), [killer, secondKiller]);
});

test("loss coverage requires finite scoped losses and unambiguous character chunks", () => {
  const entry = round("scope", 1, { character: "ironclad", chunk_count: 1, outcomes: ["losses"] });
  const digest = entry.training.analytics_revision;
  const rollupsFor = (by_character) => new Map([[digest, rollup(by_character)]]);
  const counts = totals({ cards: {}, relics: {}, killed_by: {} });
  const options = { ascension: 0, character: "ironclad" };
  assert.equal(aggregateTrends([entry], rollupsFor({ ironclad: counts }), options).losses, 1);

  entry.results[0].summary.losses = Number.NaN;
  assert.equal(aggregateTrends([entry], rollupsFor({ ironclad: counts }), options).losses, null);
  entry.results[0].summary.losses = 0;
  entry.manifest.chunk_size = 2;
  assert.equal(aggregateTrends([entry], rollupsFor({ ironclad: counts }), options).losses, null);

  entry.manifest.chunk_size = 1;
  entry.manifest.character = "all";
  const absentBucket = aggregateTrends([entry], rollupsFor({ silent: counts }), options);
  assert.equal(absentBucket.roundsLoaded, 0);
  assert.equal(absentBucket.losses, null);
});

test("shared rollup accumulation keeps zero losses distinct from incomplete coverage", () => {
  const entries = [round("zero", 1), round("zero", 2)];
  entries[0].results[0].summary.losses = 0;
  entries[1].results[0].summary.losses = 0;
  const zeroRollup = rollup({ ironclad: totals({ killed_by: { [killer]: 1 } }) });
  const complete = aggregateTrends(entries, new Map(entries.map((entry) => [
    entry.training.analytics_revision, zeroRollup,
  ])), { ascension: 0 });
  assert.equal(complete.losses, 0);
  assert.equal(complete.runEnders[0].lossShare, null);

  entries[1].results[0].summary.losses = Number.NaN;
  const incomplete = aggregateTrends(entries, new Map(entries.map((entry) => [
    entry.training.analytics_revision, zeroRollup,
  ])), { ascension: 0 });
  assert.equal(incomplete.losses, null);
  assert.equal(incomplete.runEnders[0].lossShare, null);
});

test("card windows keep missing rollups in place and zero offers in loaded slots", () => {
  const entries = [1, 2, 3, 4].map((n) => round("slots", n));
  const zeroOffers = rollup({ ironclad: totals({ cards: {} }) });
  const offered = rollup({ ironclad: totals({ cards: { [card]: [2, 1, 0, 4, 0] } }) });
  const result = aggregateTrends(entries, new Map([
    [entries[1].training.analytics_revision, zeroOffers],
    [entries[2].training.analytics_revision, offered],
    [entries[3].training.analytics_revision, offered],
  ]), { ascension: 0, character: "ironclad" });
  assert.equal(result.cards.find(({ key }) => key === card).pickRateDelta, null);
});
