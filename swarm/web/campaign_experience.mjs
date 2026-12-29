import { campaignCharacters } from "./protocol.mjs";

const encoder = new TextEncoder();
const decoder = new TextDecoder();
const maximumDecodedBytes = 64 * 1024 * 1024;

export function encodeCampaignExperience(manifest, index, episode) {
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

export function campaignPlaybackPayload(episode) {
  const strategic = episode.summary.truncated ? episode.strategic : episode.strategic.map((row) => row[1]);
  const combats = episode.tactical.map((combat) => combat.selected ?? combat.frames.map((row) => row[2]));
  return [strategic, combats, episode.summary, episode.diagnostics];
}

export async function readCampaignExperience(bytes, manifest, result) {
  const [version, id, revision, index, episode] = JSON.parse(decoder.decode(bytes));
  if (version !== 5 || id !== manifest.id || revision !== manifest.model_revision ||
      index !== result.chunk_index || manifest.chunk_size !== 1 || typeof episode !== "string") {
    throw new Error("Campaign experience does not match the completed chunk");
  }
  const raw = await inflate(episode);
  const record = JSON.parse(raw);
  if (!Array.isArray(record) || record.length !== 7) throw new Error("Invalid campaign episode");
  const [seed, summary, strategic, tactical, dictionary, analytics, diagnostics] = record;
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
  if (!validDiagnostics(diagnostics, summary, strategic, tactical)) {
    throw new Error("Invalid campaign rollout diagnostics");
  }
  return { raw, seed, summary, strategic, tactical, dictionary, analytics, diagnostics };
}


const object = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const count = (value) => Number.isSafeInteger(value) && value >= 0;
const counts = (values, size) => Array.isArray(values) && values.length === size && values.every(count);
const key = (value) => typeof value === "string" && value.length > 0;
const pairs = ["campfire", "elites", "shops"];
const runStatuses = new Set(["won", "lost", "decision_limit", "no_run_actions", "no_combat_actions", "combat_limit"]);
const runPhases = new Set([
  "entry", "encounter", "room", "travel", "boss_defeated", "combat", "lost", "won",
  "event_entry", "event", "event_combat", "opening_start", "opening_choice",
]);
const combatPhases = new Set([
  "setup", "start_turn", "draw", "roll", "die_modify", "die_lock", "intent_effects", "start_window",
  "facing", "choose_facing", "play", "discard", "enemy_reset", "enemy_next", "enemy_body",
  "enemy_after", "enemy_expiry", "combat_end", "won", "lost",
]);
const tacticalDiagnosticFields = [
  "search", "forced", "belief_fallback", "handoff",
  "trained_search", "trained_forced", "trained_belief_fallback",
  "unfinished_search", "unfinished_forced", "unfinished_belief_fallback",
  "repeated_states",
];
const strategicDiagnosticFields = ["policy", "trained", "forced", "combat_finishes"];

function hasExactCountFields(value, keys) {
  return object(value) && Object.keys(value).length === keys.length && keys.every((field) => count(value[field]));
}

function validDiagnostics(diagnostics, summary, strategic, tactical) {
  if (!object(diagnostics) || Object.keys(diagnostics).length !== 5) return false;
  const { status, run_phase, combat_phase, tactical: tc, strategic: sc } = diagnostics;
  if (!runStatuses.has(status) || !runPhases.has(run_phase)) return false;
  if (combat_phase !== null && !combatPhases.has(combat_phase)) return false;
  if (!hasExactCountFields(tc, tacticalDiagnosticFields) || !hasExactCountFields(sc, strategicDiagnosticFields)) {
    return false;
  }
  if (summary.wins === 1 && status !== "won") return false;
  if (summary.losses === 1 && status !== "lost") return false;
  if (summary.truncated === 1 && (status === "won" || status === "lost")) return false;
  if (tc.search !== tc.trained_search + tc.unfinished_search ||
      tc.forced !== tc.trained_forced + tc.unfinished_forced ||
      tc.belief_fallback !== tc.trained_belief_fallback + tc.unfinished_belief_fallback) {
    return false;
  }
  const trainedFrames = tactical.slice(0, summary.combats).reduce((sum, combat) => sum + combat.frames.length, 0);
  const unfinishedFrames = tactical.length > summary.combats ? tactical[summary.combats].selected.length : 0;
  if (tc.trained_search + tc.trained_forced + tc.trained_belief_fallback !== trainedFrames) return false;
  if (tc.unfinished_search + tc.unfinished_forced + tc.unfinished_belief_fallback !== unfinishedFrames) return false;
  if (sc.policy !== strategic.length) return false;
  if (sc.trained !== (summary.truncated ? 0 : sc.policy)) return false;
  if (sc.combat_finishes !== summary.combats) return false;
  if (count(summary.decisions)) {
    const total = tc.search + tc.forced + tc.belief_fallback + tc.handoff + sc.combat_finishes + sc.policy + sc.forced;
    if (total !== summary.decisions) return false;
  }
  return true;
}

function emptyDiagnosticsTotals() {
  return {
    by_status: Object.create(null),
    by_phase: Object.create(null),
    tactical: Object.fromEntries(tacticalDiagnosticFields.map((field) => [field, 0])),
    strategic: Object.fromEntries(strategicDiagnosticFields.map((field) => [field, 0])),
  };
}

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

export function addCampaignAnalytics(rollup, { summary, analytics, diagnostics }) {
  const { character, cards, relics, killed_by } = analytics;
  const { total_floors: floors, wins } = summary;
  const totals = rollup.by_character[character] ??= {
    runs: 0, wins: 0, floors: 0,
    cards: Object.create(null), relics: Object.create(null), killed_by: Object.create(null),
    campfire: [0, 0], elites: [0, 0], shops: [0, 0],
    diagnostics: emptyDiagnosticsTotals(),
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
  if (diagnostics) {
    const agg = totals.diagnostics ??= emptyDiagnosticsTotals();
    agg.by_status[diagnostics.status] = (agg.by_status[diagnostics.status] ?? 0) + 1;
    const phaseKey = diagnostics.combat_phase
      ? `${diagnostics.run_phase}:${diagnostics.combat_phase}`
      : diagnostics.run_phase;
    agg.by_phase[phaseKey] = (agg.by_phase[phaseKey] ?? 0) + 1;
    for (const field of tacticalDiagnosticFields) agg.tactical[field] += diagnostics.tactical[field];
    for (const field of strategicDiagnosticFields) agg.strategic[field] += diagnostics.strategic[field];
  }
}

function sortedJSON(value) {
  if (Array.isArray(value)) return `[${value.map(sortedJSON).join(",")}]`;
  if (!object(value)) return JSON.stringify(value);
  return `{${Object.keys(value).sort().map((key) => `${JSON.stringify(key)}:${sortedJSON(value[key])}`).join(",")}}`;
}

export function encodeCampaignRollup(rollup) {
  return encoder.encode(sortedJSON(rollup)).buffer;
}
