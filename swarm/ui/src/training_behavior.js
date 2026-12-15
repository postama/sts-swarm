import { campaignCharacter } from "./entity_meta.js";
import { compareWindows, matchingRounds } from "./trends.js";

export const trainingMetrics = {
  floors: ["Mean floors cleared", "floors cleared / runs", false],
  wins: ["Run win rate", "wins / runs", true],
  actII: ["Act II reach", "runs reaching Act II / runs", true],
  actIII: ["Act III reach", "runs reaching Act III / runs", true],
  combatWins: ["Combat survival", "combat wins / completed combats", true],
  combatHp: ["Mean combat exit HP", "exit HP / completed combats", false],
  deckSize: ["Mean combat deck size", "starting deck size / completed combats", false],
  claims: ["Card reward acceptance", "claims / recorded claims and skips", true],
  skips: ["Card reward skipping", "skips / recorded claims and skips", true],
  upgrades: ["Card upgrades per run", "card upgrades / runs", false],
  campfire: ["Upgrade at campfires", "upgrades / recorded rests and upgrades", true],
  resting: ["Rest at campfires", "rests / recorded rests and upgrades", true],
  elites: ["Elite entries per run", "elite entries / runs", false],
  eliteWins: ["Elite win rate", "elite wins / elite entries", true],
  buys: ["Merchant purchases per run", "merchant purchases / runs", false],
  removals: ["Merchant removals per run", "merchant removals / runs", false],
  deaths: ["Recorded run endings", "attributed endings / losses", true],
};

const add = (a, b) => a.map((value, i) => value + b[i]);
const rate = ([count, total]) => total ? count / total : null;
const known = (pair) => pair?.every(Number.isFinite);

function resultCounts(round, character) {
  const { manifest, results } = round;
  if (results.length !== manifest.chunk_count || (character !== "all" && manifest.chunk_size !== 1)) return null;
  const totals = {};
  const scoped = results.filter(({ chunk_index }) => character === "all" ||
    campaignCharacter(manifest.character, manifest.start_seed + chunk_index) === character);
  const fields = ["count", "losses", "act_ii", "act_iii", "combat_wins", "combats", "combat_hp",
    "combat_deck_size", "card_claims", "card_skips"];
  for (const field of fields) {
    if (scoped.every(({ summary }) => Number.isFinite(summary[field]))) {
      totals[field] = scoped.reduce((sum, { summary }) => sum + summary[field], 0);
    }
  }
  return totals;
}

function rollupCounts(rollup, character) {
  if (rollup?.version !== 1) return null;
  const totals = { runs: 0, wins: 0, floors: 0, campfire: [0, 0], elites: [0, 0], shops: [0, 0],
    cards: new Map(), deaths: new Map(), upgrades: 0 };
  for (const [id, row] of Object.entries(rollup.by_character)) {
    if (character !== "all" && id !== character) continue;
    for (const key of ["runs", "wins", "floors"]) totals[key] += row[key];
    for (const key of ["campfire", "elites", "shops"]) totals[key] = add(totals[key], row[key]);
    for (const [key, [offered, picked, upgraded]] of Object.entries(row.cards)) {
      totals.cards.set(key, add(totals.cards.get(key) ?? [0, 0, 0], [offered, picked, upgraded]));
      totals.upgrades += upgraded;
    }
    for (const [key, deaths] of Object.entries(row.killed_by)) {
      totals.deaths.set(key, (totals.deaths.get(key) ?? 0) + deaths);
    }
  }
  return totals;
}

export function trainingBehavior(experiments, rollups, filters) {
  return matchingRounds(experiments, filters).map((round) => {
    const t = rollupCounts(rollups.get(round.training.analytics_revision), filters.character);
    const s = resultCounts(round, filters.character);
    const data = {};
    if (t) {
      const [rests, upgrades] = t.campfire;
      Object.assign(data, {
        floors: [t.floors, t.runs], wins: [t.wins, t.runs], upgrades: [t.upgrades, t.runs],
        campfire: [upgrades, rests + upgrades], resting: [rests, rests + upgrades],
        elites: [t.elites[0], t.runs], eliteWins: [t.elites[1], t.elites[0]],
        buys: [t.shops[0], t.runs], removals: [t.shops[1], t.runs],
        deaths: [[...t.deaths.values()].reduce((sum, value) => sum + value, 0), s?.losses],
      });
    }
    if (s) {
      const choices = s.card_claims + s.card_skips;
      Object.assign(data, {
        actII: [s.act_ii, s.count], actIII: [s.act_iii, s.count], combatWins: [s.combat_wins, s.combats],
        combatHp: [s.combat_hp, s.combats], deckSize: [s.combat_deck_size, s.combats],
        claims: [s.card_claims, choices], skips: [s.card_skips, choices],
      });
    }
    return {
      label: `R${round.manifest.round}`, series: round.manifest.series_id, id: round.manifest.id,
      cards: t?.cards, deaths: t?.deaths, losses: s?.losses,
      metrics: Object.fromEntries(Object.entries(data).filter(([, counts]) => known(counts))),
    };
  });
}

export function metricPoints(rounds, cells) {
  return rounds.map((round) => {
    const counts = cells(round);
    return { label: round.label, counts: known(counts) ? counts : null, value: known(counts) ? rate(counts) : null };
  });
}

export function cardResearch(cards, rounds, minOffers) {
  const sample = Math.max(3, minOffers);
  const ranked = cards.filter(({ offered }) => offered >= sample).map((card) => {
    const windows = cardWindows(rounds, card.key);
    const delta = windows.length === 2 && windows.every(({ counts }) => (counts?.[1] ?? 0) >= sample)
      ? windows[1].value - windows[0].value : null;
    return { ...card, skipped: card.offered - card.picked, delta };
  });
  const categories = [
    ["Most selected", "picked", 1], ["Most unselected offers", "skipped", 1], ["Most upgraded", "upgraded", 1],
    ["Selection rose", "delta", 1], ["Selection fell", "delta", -1],
  ];
  return categories.flatMap(([label, key, sign]) => {
    const lead = ranked.filter((card) => card[key] * sign > 0)
      .sort((a, b) => sign * (b[key] - a[key]) || b.offered - a.offered || a.key.localeCompare(b.key))[0];
    return lead ? [{ label, card: lead }] : [];
  });
}

export function cardCounts(round, key) {
  if (!round.cards) return null;
  const [offers, picks] = round.cards.get(key) ?? [0, 0];
  return [picks, offers];
}

export function cardWindows(rounds, key) {
  return compareWindows(rounds, (round) => cardCounts(round, key));
}
