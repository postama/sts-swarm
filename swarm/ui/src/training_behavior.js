import { compareWindows, matchingRounds } from "./trends.js";
import { deriveRoundMetrics, scopedResultSummary, scopedRollupCounts } from "./round_aggregation.js";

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

const rate = ([count, total]) => total ? count / total : null;
const known = (pair) => pair?.every(Number.isFinite);

export function trainingBehavior(experiments, rollups, filters) {
  return matchingRounds(experiments, filters).map((round) => {
    const t = scopedRollupCounts(rollups.get(round.training.analytics_revision), filters.character);
    const s = scopedResultSummary(round, filters.character);
    const data = deriveRoundMetrics(t, s);
    return {
      label: `R${round.manifest.round}`, series: round.manifest.series_id, id: round.manifest.id,
      cards: t?.cards, deaths: t?.deaths, losses: s.counts?.losses,
      metrics: data,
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

function cardWindows(rounds, key) {
  return compareWindows(rounds, (round) => cardCounts(round, key));
}
