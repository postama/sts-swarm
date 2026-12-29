import { campaignCharacters } from "../../web/protocol.mjs";
import { campaignCharacter } from "./entity_meta.js";

const resultFields = ["count", "losses", "act_ii", "act_iii", "combat_wins", "combats", "combat_hp",
  "combat_deck_size", "card_claims", "card_skips"];

export function manifestCharacters(manifest) {
  if (!manifest) return [];
  if (manifest.character && manifest.character !== "all") {
    return campaignCharacters.includes(manifest.character) ? [manifest.character] : [];
  }
  const chars = new Set(Array.from({ length: Math.min(manifest.chunk_count ?? 0, campaignCharacters.length) },
    (_, index) => campaignCharacter(manifest.character, (manifest.start_seed ?? 0) + index)));
  return campaignCharacters.filter((character) => chars.has(character));
}

export function scopedResultSummary(round, character = "all") {
  const manifest = round?.manifest;
  if (!manifest || manifest.phase !== "train") {
    return { status: "missing", chunksObserved: 0, chunksExpected: null, chunkSize: null,
      completeForCharacter: false, counts: null };
  }
  const results = Array.isArray(round.results) ? round.results : [];
  const chunksObserved = results.length;
  const chunksExpected = Number.isInteger(manifest.chunk_count) ? manifest.chunk_count : 0;
  const chunkSize = Number.isInteger(manifest.chunk_size) ? manifest.chunk_size : 1;
  const coverage = (status, counts = null) => ({ status, chunksObserved, chunksExpected, chunkSize,
    completeForCharacter: status === "complete", counts });
  if (chunksObserved === 0) return coverage("missing");
  if (chunksObserved !== chunksExpected) return coverage("partial");
  if (character !== "all" && chunkSize !== 1) return coverage("unscoped_chunk_size");
  const scoped = results.filter(({ chunk_index }) => character === "all" ||
    campaignCharacter(manifest.character, manifest.start_seed + chunk_index) === character);
  if (!scoped.length) return coverage("missing");
  const counts = {};
  for (const field of resultFields) {
    if (scoped.every(({ summary }) => Number.isFinite(summary?.[field]))) {
      counts[field] = scoped.reduce((sum, { summary }) => sum + summary[field], 0);
    }
  }
  return coverage("complete", counts);
}

const isCountsMap = (value) => value && typeof value === "object" && !Array.isArray(value);
const isFiniteTuple = (value, length) => Array.isArray(value) && value.length === length && value.every(Number.isFinite);
const add = (a, b) => a.map((value, index) => value + b[index]);

export function scopedRollupCounts(rollup, character = "all") {
  if (rollup?.version !== 1 || !isCountsMap(rollup.by_character)) return null;
  const allRows = Object.entries(rollup.by_character);
  let cardTupleLength = null;
  for (const [, row] of allRows) {
    if (!isCountsMap(row?.cards)) return null;
    for (const counts of Object.values(row.cards)) {
      if (!(isFiniteTuple(counts, 3) || isFiniteTuple(counts, 5)) ||
        (cardTupleLength !== null && cardTupleLength !== counts.length)) return null;
      cardTupleLength = counts.length;
    }
  }
  const rows = allRows.filter(([id]) => character === "all" || id === character);
  if (character !== "all" && rows.length === 0) return null;
  if (rows.some(([, row]) => !row || !Number.isFinite(row.runs) || !Number.isFinite(row.wins) ||
    !Number.isFinite(row.floors) || !isFiniteTuple(row.campfire, 2) || !isFiniteTuple(row.elites, 2) ||
    !isFiniteTuple(row.shops, 2) || !isCountsMap(row.cards) || !isCountsMap(row.killed_by) ||
    (row.relics !== undefined && !isCountsMap(row.relics)))) return null;
  const totals = { runs: 0, wins: 0, floors: 0, campfire: [0, 0], elites: [0, 0], shops: [0, 0],
    cards: new Map(), relics: new Map(), deaths: new Map(), upgrades: 0 };
  for (const [, row] of rows) {
    for (const key of ["runs", "wins", "floors"]) totals[key] += row[key];
    for (const key of ["campfire", "elites", "shops"]) totals[key] = add(totals[key], row[key]);
    for (const [key, counts] of Object.entries(row.cards)) {
      if (!(isFiniteTuple(counts, 3) || isFiniteTuple(counts, 5))) return null;
      totals.cards.set(key, add(totals.cards.get(key) ?? Array(counts.length).fill(0), counts));
      totals.upgrades += counts[2];
    }
    for (const [key, count] of Object.entries(row.killed_by)) {
      if (!Number.isFinite(count)) return null;
      totals.deaths.set(key, (totals.deaths.get(key) ?? 0) + count);
    }
    for (const [key, counts] of Object.entries(row.relics ?? {})) {
      if (!isFiniteTuple(counts, 3)) return null;
      totals.relics.set(key, add(totals.relics.get(key) ?? [0, 0, 0], counts));
    }
  }
  return totals;
}

export function deriveRoundMetrics(rollupCounts, resultCoverage) {
  const result = resultCoverage?.completeForCharacter ? resultCoverage.counts : null;
  const pairs = {};
  if (rollupCounts) {
    const [rests, upgrades] = rollupCounts.campfire;
    Object.assign(pairs, {
      floors: [rollupCounts.floors, rollupCounts.runs], wins: [rollupCounts.wins, rollupCounts.runs],
      upgrades: [rollupCounts.upgrades, rollupCounts.runs], campfire: [upgrades, rests + upgrades],
      resting: [rests, rests + upgrades], elites: [rollupCounts.elites[0], rollupCounts.runs],
      eliteWins: [rollupCounts.elites[1], rollupCounts.elites[0]], buys: [rollupCounts.shops[0], rollupCounts.runs],
      removals: [rollupCounts.shops[1], rollupCounts.runs],
    });
    if (result && Number.isFinite(result.losses)) {
      pairs.deaths = [[...rollupCounts.deaths.values()].reduce((sum, value) => sum + value, 0), result.losses];
    }
  }
  if (result) {
    const choices = Number.isFinite(result.card_claims) && Number.isFinite(result.card_skips)
      ? result.card_claims + result.card_skips : null;
    Object.assign(pairs, {
      actII: [result.act_ii, result.count], actIII: [result.act_iii, result.count],
      combatWins: [result.combat_wins, result.combats], combatHp: [result.combat_hp, result.combats],
      deckSize: [result.combat_deck_size, result.combats], claims: [result.card_claims, choices],
      skips: [result.card_skips, choices],
    });
  }
  return Object.fromEntries(Object.entries(pairs).filter(([, pair]) => pair.every(Number.isFinite)));
}
