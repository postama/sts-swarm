import { escapeMarkdown } from "./experiment_export.js";
import { characterBadges, formatCatalogKey } from "./entity_meta.js";
import { accumulateRollups, cardPickRateDelta, matchingRounds, rollupMix, scopedResultSummary, scopedRollupCounts } from "./round_aggregation.js";
export { campaignRounds, matchingRounds, compareWindows } from "./round_aggregation.js";

const ratio = (part, total) => total ? part / total : null;
const integer = (value) => String(value);
const decimal = (value) => value?.toFixed(1) ?? "—";
const percent = (value) => value == null ? "—" : `${decimal(value * 100)}%`;
const delta = (value) => value == null ? "—" : `${value > 0 ? "+" : ""}${decimal(value * 100)} pp`;

export const mixMetrics = [
  ["runs", "Total Runs", integer], ["winRate", "Win %", percent], ["meanFloors", "Mean Floors", decimal],
  ["restRate", "Rest %", percent], ["smithRate", "Smith %", percent], ["eliteWinRate", "Elite Win %", percent],
  ["buysPerRun", "Shop Buys / Run", decimal], ["removalsPerRun", "Shop Removals / Run", decimal],
];

export const cardColumns = [
  ["name", "Card"], ["pickRate", "Pick Rate", percent], ["picked", "Picked", integer],
  ["offered", "Offered", integer], ["upgraded", "Upgraded", integer],
  ["avgFloors", "Avg Floors when picked", decimal], ["winRate", "Win % when picked", percent],
  ["pickRateDelta", "Early → Late Δ", delta],
];

export const relicColumns = [
  ["name", "Relic"], ["acquired", "Acquired", integer], ["avgFloors", "Avg Floors", decimal], ["winRate", "Win %", percent],
];

export const runEnderColumns = [
  ["name", "Encounter"], ["deaths", "Deaths", integer], ["lossShare", "% of losses", percent],
];

function compareRows(a, b, sortBy, direction) {
  const left = a[sortBy];
  const right = b[sortBy];
  if (left == null && right != null) return 1;
  if (right == null && left != null) return -1;
  const order = sortBy === "name" ? left.localeCompare(right) : (left ?? 0) - (right ?? 0);
  return (direction === "desc" ? -order : order) || a.name.localeCompare(b.name) || a.key.localeCompare(b.key);
}

export function aggregateTrends(experiments, rollups, {
  ascension, series = "all", character = "all", minOffers = 1, sortBy = "pickRate", direction = "desc",
  relicSort, runEnderSort,
}) {
  const filters = { ascension, series, character, minOffers, sortBy, direction };
  const rounds = matchingRounds(experiments, filters);
  const slots = [];
  const totals = accumulateRollups(rounds.map((round) => {
    const rollup = rollups.get(round.training.analytics_revision);
    const counts = scopedRollupCounts(rollup, character);
    slots.push({ label: `R${round.manifest.round}`, cards: counts?.cards ?? null });
    return { counts, loaded: rollup?.version === 1,
      resultCoverage: scopedResultSummary(round, character) };
  }));
  const singleSeries = new Set(rounds.map(({ manifest }) => manifest.series_id)).size === 1;
  const { cards, relics, deaths } = totals;
  const mixTotals = rollupMix(totals);
  return {
    filters, roundsLoaded: totals.roundsLoaded, roundsTotal: rounds.length, losses: totals.losses,
    mix: { runs: mixTotals.runs, winRate: mixTotals.winRate, meanFloors: mixTotals.meanFloors,
      restRate: mixTotals.restRate, smithRate: mixTotals.smithRate, eliteWinRate: mixTotals.eliteWinRate,
      buysPerRun: mixTotals.buysPerRun, removalsPerRun: mixTotals.removalsPerRun },
    cards: [...cards].filter(([, [offered]]) => offered >= minOffers).map(([key, [offered, picked, upgraded, pickedFloors, pickedWins]]) => ({
      key, name: formatCatalogKey(key), offered, picked, upgraded, pickRate: ratio(picked, offered),
      avgFloors: ratio(pickedFloors, picked), winRate: ratio(pickedWins, picked),
      pickRateDelta: cardPickRateDelta(slots, key, singleSeries),
    })).sort((a, b) => compareRows(a, b, sortBy, direction)),
    relics: [...relics].map(([key, [acquired, floors, wins]]) => ({
      key, name: formatCatalogKey(key), acquired, avgFloors: ratio(floors, acquired), winRate: ratio(wins, acquired),
    })).sort((a, b) => relicSort ? compareRows(a, b, relicSort.key, relicSort.direction) : b.acquired - a.acquired || a.key.localeCompare(b.key)),
    runEnders: [...deaths].map(([key, count]) => ({ key, name: formatCatalogKey(key), deaths: count,
      lossShare: totals.losses == null ? null : ratio(count, totals.losses) }))
      .sort((a, b) => runEnderSort ? compareRows(a, b, runEnderSort.key, runEnderSort.direction) : b.deaths - a.deaths || a.key.localeCompare(b.key)),
  };
}

export function trendsMarkdown(view) {
  const { filters, roundsLoaded, roundsTotal, mix, cards, relics, runEnders } = view;
  const row = (cells) => `| ${cells.map(escapeMarkdown).join(" | ")} |`;
  const table = (title, columns, rows) => [
    "", `### ${title}`, "",
    row(columns.map(([, label]) => label)), row(columns.map(() => "---")),
    ...rows.map((entry) => row(columns.map(([key, , format = String]) => format(entry[key])))),
  ];

  return [
    "## Campaign Trends", "",
    `- Ascension: ${filters.ascension}`,
    `- Series: ${filters.series === "all" ? "All series" : escapeMarkdown(filters.series)}`,
    `- Character: ${characterBadges[filters.character].name}`,
    `- Min offers: ${filters.minOffers}`,
    `- Rounds loaded: ${roundsLoaded}/${roundsTotal}`,
    "", "### Decision & Pathing Mix", "",
    ...mixMetrics.map(([key, label, format]) => `- ${label}: ${format(mix[key])}`),
    ...table("Cards", cardColumns, cards),
    ...table("Relics", relicColumns, relics),
    ...table("Top Run-Enders", runEnderColumns, runEnders),
    "",
  ].join("\n");
}

export function trendsJson(view) {
  return JSON.stringify(view, null, 2) + "\n";
}
