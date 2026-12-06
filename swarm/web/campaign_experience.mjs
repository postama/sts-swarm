import { campaignCharacters } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const maximumDecodedBytes = 64 * 1024 * 1024;

export function encodeCampaignExperience(manifest, index, episode) {
  // The simulator emits the compressed bytes so duplicate work has the same
  // content address even when browser gzip implementations differ.
  return encoder.encode(JSON.stringify([5, manifest.id, manifest.model_revision, index, episode]));
}

async function inflate(episode) {
  const stream = new Blob([Uint8Array.fromBase64(episode)]).stream().pipeThrough(new DecompressionStream("gzip"));
  const reader = stream.getReader();
  let size = 0;
  const parts = [];
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > maximumDecodedBytes) throw new Error("Campaign experience exceeds the decoded size limit");
      parts.push(value);
    }
  } finally {
    await reader.cancel();
  }
  return decoder.decode(await new Blob(parts).arrayBuffer());
}

const nonnegativeIndex = (selected) => Number.isInteger(selected) && selected >= 0;

export function validActionIndex(selected, frame) {
  return nonnegativeIndex(selected) && Array.isArray(frame?.[2]) && selected < frame[2].length;
}

export async function readCampaignExperience(bytes, manifest, result) {
  const [version, id, revision, index, episode] = JSON.parse(decoder.decode(bytes));
  if (version !== 5 || id !== manifest.id || revision !== manifest.model_revision ||
      index !== result.chunk_index || manifest.chunk_size !== 1 || typeof episode !== "string") {
    throw new Error("Campaign experience does not match the completed chunk");
  }
  const raw = await inflate(episode);
  const record = JSON.parse(raw);
  if (!Array.isArray(record) || record.length !== 6) throw new Error("Invalid campaign episode");
  const [seed, summary, strategic, tactical, dictionary, analytics] = record;
  if (!object(summary) || seed !== manifest.start_seed + index || !Array.isArray(strategic) || !Array.isArray(tactical) || !Array.isArray(dictionary) ||
      !Object.entries(result.summary).every(([key, value]) => summary[key] === value)) {
    throw new Error("Campaign episode does not match the reported seed or summary");
  }
  const character = manifest.character === "all" ? campaignCharacters[seed % campaignCharacters.length] : manifest.character;
  if (!validAnalytics(analytics, character, summary)) throw new Error("Invalid campaign analytics");
  const { combats, truncated } = summary;
  if (!nonnegativeIndex(combats) || tactical.length < combats || tactical.length > combats + truncated ||
      !strategic.every(truncated ? nonnegativeIndex : ([frame, selected]) => validActionIndex(selected, frame))) {
    throw new Error("Invalid campaign Strategic action indices or combat count");
  }
  for (const [index, combat] of tactical.entries()) {
    if (index === combats) {
      if (!Array.isArray(combat.selected) || !combat.selected.every(nonnegativeIndex)) {
        throw new Error("Invalid unfinished campaign combat action indices");
      }
    } else if (!Array.isArray(combat.frames) ||
               !combat.frames.every(([frame, , selected]) => validActionIndex(selected, frame))) {
      throw new Error("Invalid campaign Tactical action indices");
    }
  }
  return { raw, seed, summary, strategic, tactical, dictionary, analytics };
}


const object = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const count = (value) => Number.isSafeInteger(value) && value >= 0;
const counts = (values, size) => Array.isArray(values) && values.length === size && values.every(count);
const key = (value) => typeof value === "string" && value.length > 0;
const pairs = ["campfire", "elites", "shops"];

function validAnalytics(analytics, character, summary) {
  return object(analytics) && Object.keys(analytics).length === 7 &&
    campaignCharacters.includes(character) && analytics.character === character &&
    object(analytics.cards) && Object.entries(analytics.cards).every(([name, row]) => key(name) && counts(row, 3)) &&
    Array.isArray(analytics.relics) && analytics.relics.every((name, i, keys) => key(name) && (!i || keys[i - 1] < name)) &&
    pairs.every((field) => counts(analytics[field], 2)) && analytics.elites[1] <= analytics.elites[0] &&
    (analytics.killed_by === null || (summary.losses === 1 && key(analytics.killed_by)));
}

function addCounts(current, added) {
  return added.map((value, index) => value + (current?.[index] ?? 0));
}

export function addCampaignAnalytics(rollup, { summary, analytics }) {
  const { character, cards, relics, killed_by } = analytics;
  const { total_floors: floors, wins } = summary;
  const totals = rollup.by_character[character] ??= {
    runs: 0, wins: 0, floors: 0,
    cards: Object.create(null), relics: Object.create(null), killed_by: Object.create(null),
    campfire: [0, 0], elites: [0, 0], shops: [0, 0],
  };

  totals.runs++;
  totals.wins += wins;
  totals.floors += floors;
  for (const [key, [offered, picked, upgraded]] of Object.entries(cards)) {
    totals.cards[key] = addCounts(totals.cards[key], [offered, picked, upgraded, picked * floors, picked * wins]);
  }
  for (const key of relics) totals.relics[key] = addCounts(totals.relics[key], [1, floors, wins]);
  if (killed_by !== null) totals.killed_by[killed_by] = (totals.killed_by[killed_by] ?? 0) + 1;
  for (const field of pairs) totals[field] = addCounts(totals[field], analytics[field]);
}

function sortedJSON(value) {
  if (Array.isArray(value)) return `[${value.map(sortedJSON).join(",")}]`;
  if (!object(value)) return JSON.stringify(value);
  return `{${Object.keys(value).sort().map((key) => `${JSON.stringify(key)}:${sortedJSON(value[key])}`).join(",")}}`;
}

export function encodeCampaignRollup(rollup) {
  return encoder.encode(sortedJSON(rollup)).buffer;
}
