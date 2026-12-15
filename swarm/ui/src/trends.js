import { campaignCharacters } from "../../web/protocol.mjs";
import { escapeMarkdown } from "./experiment_export.js";
import { campaignCharacter, characterBadges, formatCatalogKey } from "./entity_meta.js";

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

export function campaignRounds(experiments) {
  return experiments.filter(({ manifest, training }) =>
    manifest.phase === "train" && training?.analytics_revision);
}

export function matchingRounds(experiments, { ascension, series = "all", character = "all" }) {
  return campaignRounds(experiments).filter(({ manifest }) =>
    manifest.ascension === ascension && (series === "all" || manifest.series_id === series) &&
    (character === "all" || Array.from({ length: Math.min(manifest.chunk_count, campaignCharacters.length) },
      (_, index) => campaignCharacter(manifest.character, manifest.start_seed + index)).includes(character)))
    .sort((a, b) => a.manifest.created_at - b.manifest.created_at ||
      a.manifest.round - b.manifest.round || a.manifest.id.localeCompare(b.manifest.id));
}

function addCounts(map, key, counts) {
  const total = map.get(key) ?? Array(counts.length).fill(0);
  counts.forEach((count, index) => { total[index] += count; });
  map.set(key, total);
}

function compareRows(a, b, sortBy, direction) {
  const left = a[sortBy];
  const right = b[sortBy];
  if (left == null && right != null) return 1;
  if (right == null && left != null) return -1;
  const order = sortBy === "name" ? left.localeCompare(right) : (left ?? 0) - (right ?? 0);
  return (direction === "desc" ? -order : order) || a.name.localeCompare(b.name) || a.key.localeCompare(b.key);
}

function roundLosses({ manifest, results }, character) {
  return results.reduce((total, { chunk_index, summary }) =>
    total + (character === "all" || campaignCharacter(manifest.character, manifest.start_seed + chunk_index) === character ? summary.losses : 0), 0);
}

export function compareWindows(rounds, cells) {
  if (rounds.length < 2) return [];
  const midpoint = Math.ceil(rounds.length / 2);
  return [rounds.slice(0, midpoint), rounds.slice(midpoint)].map((window) => {
    const data = window.map(cells).filter((counts) => counts?.every(Number.isFinite));
    const counts = data.length ? data.reduce(([a, b], [value, total]) => [a + value, b + total], [0, 0]) : null;
    return { rounds: window.map(({ label }) => label), loaded: data.length, counts,
      value: counts ? ratio(...counts) : null };
  });
}

function pickRateDelta(rounds, card) {
  const windows = compareWindows(rounds, ({ offers }) => {
    if (!offers) return null;
    const [offered, picked] = offers.get(card) ?? [0, 0];
    return [picked, offered];
  });
  return windows.length === 2 && windows.every(({ value }) => value != null)
    ? windows[1].value - windows[0].value : null;
}

export function aggregateTrends(experiments, rollups, {
  ascension, series = "all", character = "all", minOffers = 1, sortBy = "pickRate", direction = "desc",
  relicSort, runEnderSort,
}) {
  const filters = { ascension, series, character, minOffers, sortBy, direction };
  const rounds = matchingRounds(experiments, filters);
  const cards = new Map();
  const relics = new Map();
  const deaths = new Map();
  const offerRounds = [];
  const singleSeries = new Set(rounds.map(({ manifest }) => manifest.series_id)).size === 1;
  let roundsLoaded = 0;
  let losses = 0;
  let completeLosses = true;
  let runs = 0, wins = 0, floors = 0, rests = 0, smiths = 0;
  let eliteEntries = 0, eliteWins = 0, buys = 0, removals = 0;

  for (const round of rounds) {
    const rollup = rollups.get(round.training.analytics_revision);
    const offerRound = { label: `R${round.manifest.round}` };
    offerRounds.push(offerRound);
    if (rollup?.version !== 1) continue;
    roundsLoaded++;
    if (round.results.length === round.manifest.chunk_count) losses += roundLosses(round, character);
    else completeLosses = false;

    const roundOffers = new Map();
    for (const [key, totals] of Object.entries(rollup.by_character)) {
      if (character !== "all" && key !== character) continue;
      runs += totals.runs;
      wins += totals.wins;
      floors += totals.floors;
      rests += totals.campfire[0];
      smiths += totals.campfire[1];
      eliteEntries += totals.elites[0];
      eliteWins += totals.elites[1];
      buys += totals.shops[0];
      removals += totals.shops[1];
      for (const [card, counts] of Object.entries(totals.cards)) {
        addCounts(cards, card, counts);
        if (counts[0]) addCounts(roundOffers, card, counts.slice(0, 2));
      }
      for (const [relic, counts] of Object.entries(totals.relics)) addCounts(relics, relic, counts);
      for (const [encounter, count] of Object.entries(totals.killed_by)) {
        deaths.set(encounter, (deaths.get(encounter) ?? 0) + count);
      }
    }
    offerRound.offers = roundOffers;
  }

  const campfires = rests + smiths;
  return {
    filters, roundsLoaded, roundsTotal: rounds.length, losses: completeLosses && roundsLoaded ? losses : null,
    mix: {
      runs, winRate: ratio(wins, runs), meanFloors: ratio(floors, runs),
      restRate: ratio(rests, campfires), smithRate: ratio(smiths, campfires),
      eliteWinRate: ratio(eliteWins, eliteEntries), buysPerRun: ratio(buys, runs), removalsPerRun: ratio(removals, runs),
    },
    cards: [...cards].filter(([, [offered]]) => offered >= minOffers)
      .map(([key, [offered, picked, upgraded, pickedFloors, pickedWins]]) => ({
        key, name: formatCatalogKey(key), offered, picked, upgraded, pickRate: ratio(picked, offered),
        avgFloors: ratio(pickedFloors, picked), winRate: ratio(pickedWins, picked),
        pickRateDelta: singleSeries ? pickRateDelta(offerRounds, key) : null,
      })).sort((a, b) => compareRows(a, b, sortBy, direction)),
    relics: [...relics].map(([key, [acquired, floors, wins]]) => ({
      key, name: formatCatalogKey(key), acquired, avgFloors: ratio(floors, acquired), winRate: ratio(wins, acquired),
    })).sort((a, b) => relicSort ? compareRows(a, b, relicSort.key, relicSort.direction) :
      b.acquired - a.acquired || a.key.localeCompare(b.key)),
    runEnders: [...deaths].map(([key, deaths]) => ({
      key, name: formatCatalogKey(key), deaths, lossShare: completeLosses ? ratio(deaths, losses) : null,
    })).sort((a, b) => runEnderSort ? compareRows(a, b, runEnderSort.key, runEnderSort.direction) :
      b.deaths - a.deaths || a.key.localeCompare(b.key)),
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
