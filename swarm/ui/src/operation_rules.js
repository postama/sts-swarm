import { campaignCharacters } from "../../web/protocol.mjs";

export const MAX_SERIES_ID_LENGTH = 128;
export const MAX_EXTEND_ROUNDS = 1000;
export const MAX_LIST_LIMIT = 100;
export const MAX_SHOW_ROUND_LIMIT = 50;
const DEFAULT_LIST_LIMIT = 20;
const DEFAULT_SHOW_ROUND_LIMIT = 20;
export const MAX_BEHAVIOR_ROUND_SPAN = 50;
const DEFAULT_BEHAVIOR_TABLE_LIMIT = 25;
export const MAX_BEHAVIOR_TABLE_LIMIT = 100;
export const DEFAULT_BEHAVIOR_TIMEOUT_MS = 15_000;
export const MAX_BEHAVIOR_TIMEOUT_MS = 60_000;
export const VALID_BEHAVIOR_CHARACTERS = Object.freeze(["all", ...campaignCharacters]);
export const VALID_REPLAY_PHASES = Object.freeze(["eval", "train"]);
const DEFAULT_REPLAY_WINDOW_SIZE = 25;
export const DEFAULT_REPLAY_TIMEOUT_MS = 15_000;
export const MAX_REPLAY_TIMEOUT_MS = 60_000;
export const MAX_REPLAY_WINDOW_SIZE = 100;
const DEFAULT_ANALYZE_LIMIT = 10;
export const MAX_ANALYZE_LIMIT = 50;
const DEFAULT_ANALYZE_EXAMPLE_LIMIT = 5;
export const MAX_ANALYZE_EXAMPLE_LIMIT = 25;
const DEFAULT_ANALYZE_FINDING_LIMIT = 20;
export const MAX_ANALYZE_FINDING_LIMIT = 50;
const DEFAULT_ANALYZE_OPPORTUNITY_LIMIT = 25;
export const MAX_ANALYZE_OPPORTUNITY_LIMIT = 100;
export const DEFAULT_ANALYZE_TIMEOUT_MS = 30_000;
export const MAX_ANALYZE_TIMEOUT_MS = 120_000;
export const MAX_ANALYZE_SEEDS = 50;
const DEFAULT_COMPARE_INPUTS_LIMIT = 100;
export const MAX_COMPARE_INPUTS_LIMIT = 100;
export const MAX_SCHEDULE_LIMIT = 50;
export const MAX_ROUND_WAIT_MS = 86_400_000;
export const DEFAULT_STALL_WINDOW_MS = 30_000;

const fail = (code, message, details) => ({ ok: false, error: { code, message, ...(details ? { details } : {}) } });
const isObject = (value) => value !== null && typeof value === "object" && !Array.isArray(value);
const int = (value, name, min, max, code) => Number.isSafeInteger(value) && value >= min && value <= max
  ? null
  : { code, message: `${name} must be an integer between ${min} and ${max}.` };
function seriesId(value, code, max = MAX_SERIES_ID_LENGTH) {
  const id = typeof value === "string" ? value.trim() : "";
  return id && id.length <= max ? [id, null] : [null, { code, message: `seriesId must be a non-empty string (at most ${max} characters).` }];
}
function enumValue(value, name, allowed, code) {
  const normalized = typeof value === "string" ? value.trim() : "";
  return allowed.includes(normalized) ? [normalized, null] : [null, { code, message: `${name} must be one of: ${allowed.join(", ")}.` }];
}
function setInt(params, input, field, min, max, code, optional = true) {
  if (input[field] == null && optional) return null;
  const error = int(input[field], field, min, max, code);
  if (!error) params[field] = input[field];
  return error;
}
function sameRounds(params, code) {
  return params.baselineRound === params.comparisonRound
    ? { code: "INVALID_COMPARISON", message: `Baseline round (${params.baselineRound}) and comparison round (${params.comparisonRound}) must be different.` }
    : null;
}
function behaviorRange(params, code) {
  if (params.fromRound == null || params.toRound == null) return null;
  if (params.fromRound > params.toRound) return { code, message: `fromRound (${params.fromRound}) cannot exceed toRound (${params.toRound}).` };
  const requestedSpan = params.toRound - params.fromRound + 1;
  return requestedSpan > MAX_BEHAVIOR_ROUND_SPAN
    ? { code: "RANGE_TOO_LARGE", message: `Requested round range (${params.fromRound}..${params.toRound}, ${requestedSpan} rounds) exceeds maximum span of ${MAX_BEHAVIOR_ROUND_SPAN} rounds. Narrow --from-round/--to-round or paginate in chunks of at most ${MAX_BEHAVIOR_ROUND_SPAN} rounds.`, details: { requestedSpan, maxRoundSpan: MAX_BEHAVIOR_ROUND_SPAN, suggestedToRound: params.fromRound + MAX_BEHAVIOR_ROUND_SPAN - 1 } }
    : null;
}
function finish(params, error) { return error ? { ok: false, error } : { ok: true, params }; }

// Validates operation fields shared by browser reports and host transports. `defaults`
// is for browser report callers; IPC passes false to preserve omitted wire fields.
export function validateOperationParams(action, input = {}, { errorCode = "BAD_ARGS", defaults = false } = {}) {
  if (!isObject(input)) return fail(errorCode, `${action} params must be a JSON object.`);
  const params = {};
  let error;
  if (["experiments.list", "experiments.show"].includes(action)) {
    if (Object.hasOwn(input, "limit") && input.limit === null) return fail(errorCode, "limit must be an integer when provided.");
    if (action === "experiments.show") {
      const [id, idError] = seriesId(input.seriesId, errorCode);
      if (idError) return fail(idError.code, idError.message);
      params.seriesId = id;
      error = setInt(params, input, "limit", 1, MAX_SHOW_ROUND_LIMIT, errorCode);
      if (error) return finish(params, error);
      error = setInt(params, input, "beforeRound", 1, Number.MAX_SAFE_INTEGER, errorCode);
      if (error) return finish(params, error);
      if (defaults) { params.limit ??= DEFAULT_SHOW_ROUND_LIMIT; params.beforeRound ??= null; }
    } else {
      error = setInt(params, input, "limit", 1, MAX_LIST_LIMIT, errorCode);
      if (error) return finish(params, error);
      if (defaults) params.limit ??= DEFAULT_LIST_LIMIT;
    }
    return finish(params);
  }
  if (action === "experiments.behavior") {
    const [id, idError] = seriesId(input.seriesId, errorCode);
    if (idError) return fail(idError.code, idError.message);
    params.seriesId = id;
    let char;
    [char, error] = input.character == null && defaults ? ["all", null] : enumValue(input.character, "character", VALID_BEHAVIOR_CHARACTERS, errorCode);
    if (error && input.character != null) return finish(params, error);
    if (char != null) params.character = char;
    for (const field of ["fromRound", "toRound"]) { error = setInt(params, input, field, 1, Number.MAX_SAFE_INTEGER, errorCode); if (error) return finish(params, error); }
    error = behaviorRange(params, errorCode); if (error) return finish(params, error);
    error = setInt(params, input, "minOffers", 0, Number.MAX_SAFE_INTEGER, errorCode); if (error) return finish(params, error);
    error = setInt(params, input, "tableLimit", 1, MAX_BEHAVIOR_TABLE_LIMIT, errorCode); if (error) return finish(params, error);
    error = setInt(params, input, "timeoutMs", 1, MAX_BEHAVIOR_TIMEOUT_MS, errorCode); if (error) return finish(params, error);
    if (defaults) { params.fromRound ??= null; params.toRound ??= null; params.minOffers ??= 1; params.tableLimit ??= DEFAULT_BEHAVIOR_TABLE_LIMIT; params.timeoutMs ??= DEFAULT_BEHAVIOR_TIMEOUT_MS; }
    return finish(params);
  }
  if (action === "experiments.preview") {
    error = setInt(params, input, "scheduleLimit", 1, MAX_SCHEDULE_LIMIT, errorCode);
    return finish(params, error);
  }
  if (["rounds.compare", "rounds.compare_inputs", "rounds.analyze"].includes(action)) {
    const [id, idError] = seriesId(input.seriesId, errorCode);
    if (idError) return fail(idError.code, idError.message);
    params.seriesId = id;
    for (const field of ["baselineRound", "comparisonRound"]) { error = setInt(params, input, field, 1, Number.MAX_SAFE_INTEGER, errorCode, false); if (error) return finish(params, { ...error, message: `${field} must be a positive integer.` }); }
    error = sameRounds(params, errorCode); if (error) return finish(params, error);
    if (action === "rounds.compare") {
      if (input.seed != null) { error = setInt(params, input, "seed", 0, Number.MAX_SAFE_INTEGER, errorCode, false); if (error) return finish(params, { ...error, message: "seed must be a non-negative integer." }); }
    } else if (action === "rounds.compare_inputs") {
      if (defaults && ((Object.hasOwn(input, "offset") && input.offset === null) || (Object.hasOwn(input, "limit") && input.limit === null))) return fail(errorCode, "offset and limit must be integers when provided.");
      error = setInt(params, input, "offset", 0, Number.MAX_SAFE_INTEGER, errorCode); if (error) return finish(params, error);
      error = setInt(params, input, "limit", 1, MAX_COMPARE_INPUTS_LIMIT, errorCode); if (error) return finish(params, error);
      if (defaults) { params.offset ??= 0; params.limit ??= DEFAULT_COMPARE_INPUTS_LIMIT; }
    } else {
      if (input.character == null) {
        if (defaults) params.character = "all";
      } else {
        let character;
        [character, error] = enumValue(input.character, "character", VALID_BEHAVIOR_CHARACTERS, errorCode);
        if (error) return finish(params, error);
        params.character = character;
      }
      for (const [field, min, max] of [["limit", 1, MAX_ANALYZE_LIMIT], ["exampleLimit", 1, MAX_ANALYZE_EXAMPLE_LIMIT], ["exampleOffset", 0, Number.MAX_SAFE_INTEGER], ["findingLimit", 1, MAX_ANALYZE_FINDING_LIMIT], ["findingOffset", 0, Number.MAX_SAFE_INTEGER], ["opportunityLimit", 1, MAX_ANALYZE_OPPORTUNITY_LIMIT], ["opportunityOffset", 0, Number.MAX_SAFE_INTEGER], ["timeoutMs", 1, MAX_ANALYZE_TIMEOUT_MS]]) { error = setInt(params, input, field, min, max, errorCode); if (error) return finish(params, error); }
      const hasExplicitLimit = input.limit != null;
      if (input.seeds != null) {
        if (!Array.isArray(input.seeds) || input.seeds.length < 1 || input.seeds.length > MAX_ANALYZE_SEEDS || !input.seeds.every((seed) => Number.isSafeInteger(seed) && seed >= 0)) return finish(params, { code: errorCode, message: `seeds must be a non-empty array of at most ${MAX_ANALYZE_SEEDS} non-negative integers.` });
        params.seeds = defaults ? [...new Set(input.seeds)] : input.seeds;
      }
      if (input.findingId != null) {
        if (typeof input.findingId !== "string" || !input.findingId.trim()) return finish(params, { code: errorCode, message: "findingId must be a non-empty string." });
        params.findingId = input.findingId.trim();
      }
      if ((params.exampleOffset ?? 0) > 0 && !params.findingId) return finish(params, { code: errorCode, message: "exampleOffset requires findingId when nonzero." });
      if (defaults) { params.limit ??= DEFAULT_ANALYZE_LIMIT; params.hasExplicitLimit = hasExplicitLimit; params.seeds ??= null; params.exampleLimit ??= DEFAULT_ANALYZE_EXAMPLE_LIMIT; params.exampleOffset ??= 0; params.findingId ??= null; params.findingLimit ??= DEFAULT_ANALYZE_FINDING_LIMIT; params.findingOffset ??= 0; params.opportunityLimit ??= DEFAULT_ANALYZE_OPPORTUNITY_LIMIT; params.opportunityOffset ??= 0; params.timeoutMs ??= DEFAULT_ANALYZE_TIMEOUT_MS; }
    }
    return finish(params);
  }
  if (action === "rounds.replay") {
    const [id, idError] = seriesId(input.seriesId, errorCode);
    if (idError) return fail(idError.code, idError.message);
    params.seriesId = id;
    error = setInt(params, input, "round", 1, Number.MAX_SAFE_INTEGER, errorCode, false); if (error) return finish(params, { ...error, message: "round must be a positive integer." });
    error = setInt(params, input, "seed", 0, Number.MAX_SAFE_INTEGER, errorCode, false); if (error) return finish(params, { ...error, message: "seed must be a non-negative integer." });
    const [phase, phaseError] = input.phase == null && defaults ? ["eval", null] : enumValue(input.phase, "phase", VALID_REPLAY_PHASES, errorCode);
    if (phaseError && input.phase != null) return finish(params, phaseError);
    if (phase != null) params.phase = phase;
    error = setInt(params, input, "cursor", 0, Number.MAX_SAFE_INTEGER, errorCode); if (error) return finish(params, error);
    error = setInt(params, input, "windowSize", 1, MAX_REPLAY_WINDOW_SIZE, errorCode); if (error) return finish(params, error);
    error = setInt(params, input, "timeoutMs", 1, MAX_REPLAY_TIMEOUT_MS, errorCode); if (error) return finish(params, error);
    if (defaults) { params.cursor ??= 0; params.windowSize ??= DEFAULT_REPLAY_WINDOW_SIZE; params.timeoutMs ??= DEFAULT_REPLAY_TIMEOUT_MS; }
    return finish(params);
  }
  if (action === "rounds.progress") {
    const [id, idError] = seriesId(input.seriesId, errorCode);
    if (idError) return fail(idError.code, idError.message);
    params.seriesId = id;
    error = setInt(params, input, "round", 1, Number.MAX_SAFE_INTEGER, errorCode, false);
    return finish(params, error && { ...error, message: "round must be a positive integer." });
  }
  if (action === "rounds.wait") {
    const [id, idError] = seriesId(input.seriesId, errorCode);
    if (idError) return fail(idError.code, idError.message);
    params.seriesId = id;
    error = setInt(params, input, "round", 1, Number.MAX_SAFE_INTEGER, errorCode, false);
    if (error) return finish(params, { ...error, message: "round must be a positive integer." });
    error = setInt(params, input, "timeoutMs", 1, MAX_ROUND_WAIT_MS, errorCode, false);
    if (error) return finish(params, { ...error, message: `timeoutMs must be an integer between 1 and ${MAX_ROUND_WAIT_MS}.` });
    error = setInt(params, input, "stallMs", 0, MAX_ROUND_WAIT_MS, errorCode);
    if (error) return finish(params, { ...error, message: `stallMs must be an integer between 0 and ${MAX_ROUND_WAIT_MS}.` });
    if (defaults) params.stallMs ??= DEFAULT_STALL_WINDOW_MS;
    return finish(params);
  }
  return fail(errorCode, `Unsupported operation '${action}'.`);
}
