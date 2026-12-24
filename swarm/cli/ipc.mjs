import { chmod, mkdir, unlink } from "node:fs/promises";
import { createConnection, createServer } from "node:net";
import { dirname } from "node:path";
import {
  DAEMON_SCHEMA_VERSION,
  DEFAULT_IPC_TIMEOUT_MS,
  MAX_IPC_REQUEST_BYTES,
  MAX_IPC_RESPONSE_BYTES,
  SpireError,
} from "./config.mjs";
import { validateRequestId } from "./controller_store.mjs";
import { validateLaunchConfigObject } from "./launch_config.mjs";
import { buildErrorResponse } from "./status.mjs";
import {
  MAX_BEHAVIOR_ROUND_SPAN,
  MAX_BEHAVIOR_TABLE_LIMIT,
  MAX_BEHAVIOR_TIMEOUT_MS,
  VALID_BEHAVIOR_CHARACTERS,
} from "../ui/src/behavior_report.js";
import { MAX_COMPARE_INPUTS_LIMIT } from "../ui/src/observer_reports.js";
import {
  MAX_ANALYZE_EXAMPLE_LIMIT,
  MAX_ANALYZE_FINDING_LIMIT,
  MAX_ANALYZE_LIMIT,
  MAX_ANALYZE_OPPORTUNITY_LIMIT,
  MAX_ANALYZE_SEEDS,
  MAX_ANALYZE_TIMEOUT_MS,
  MAX_REPLAY_TIMEOUT_MS,
  MAX_REPLAY_WINDOW_SIZE,
  VALID_REPLAY_CHARACTERS,
  VALID_REPLAY_PHASES,
} from "../ui/src/replay_report.js";

import {
  MAX_EVENT_LIST_LIMIT,
  MAX_WATCH_LIST_LIMIT,
  MAX_WATCH_POLL_INTERVAL_MS,
  MAX_WATCH_TIMEOUT_MS,
  MIN_WATCH_POLL_INTERVAL_MS,
  MIN_WATCH_TIMEOUT_MS,
  VALID_DECISION_ACTIONS,
  VALID_EVENT_KINDS,
  VALID_EVENT_STATUSES,
  VALID_WATCH_MODES,
  VALID_WATCH_STATUSES,
  validateEventId,
  validateFollowUpBudget,
  validateWatchId,
} from "./watch_store.mjs";

export const ALLOWED_IPC_ACTIONS = new Set([
  "ping",
  "status",
  "reconnect",
  "stop",
  "experiments.list",
  "experiments.show",
  "experiments.behavior",
  "experiments.preview",
  "experiments.launch",
  "experiments.extend",
  "experiments.pause",
  "experiments.resume",
  "rounds.compare",
  "rounds.compare_inputs",
  "rounds.progress",
  "rounds.replay",
  "rounds.analyze",
  "watches.create",
  "watches.list",
  "watches.show",
  "watches.cancel",
  "events.list",
  "events.decide",
]);

const MAX_SERIES_ID_LENGTH = 128;

function assertAllowedKeys(obj, allowed, context) {
  const unknown = Object.keys(obj).filter((key) => !allowed.includes(key));
  if (unknown.length) {
    throw new SpireError("BAD_REQUEST", `${context} contains unsupported fields: ${unknown.sort().join(", ")}.`);
  }
}

function validateSeriesId(value) {
  if (typeof value !== "string" || !value.trim() || value.length > MAX_SERIES_ID_LENGTH) {
    throw new SpireError("BAD_REQUEST", "seriesId must be a non-empty string (at most 128 characters).");
  }
  return value.trim();
}

function validateIntRange(value, name, min, max) {
  if (!Number.isInteger(value) || value < min || (max !== undefined && value > max)) {
    const range = max !== undefined ? `between ${min} and ${max}` : `>= ${min}`;
    throw new SpireError("BAD_REQUEST", `${name} must be an integer ${range}.`);
  }
  return value;
}

export function validateIpcParams(action, rawParams) {
  if (["ping", "status", "reconnect", "stop"].includes(action)) {
    if (rawParams !== undefined) {
      throw new SpireError("BAD_REQUEST", `Action '${action}' does not accept parameters.`);
    }
    return undefined;
  }

  if (action === "experiments.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.list params must be a JSON object.");
    }
    assertAllowedKeys(rawParams, ["limit"], "experiments.list params");
    const params = {};
    if (rawParams.limit !== undefined) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, 100);
    }
    return params;
  }

  if (action === "experiments.show") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.show requires a params object.");
    }
    assertAllowedKeys(rawParams, ["seriesId", "limit", "beforeRound"], "experiments.show params");
    const params = { seriesId: validateSeriesId(rawParams.seriesId) };
    if (rawParams.limit !== undefined) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, 50);
    }
    if (rawParams.beforeRound !== undefined && rawParams.beforeRound !== null) {
      params.beforeRound = validateIntRange(rawParams.beforeRound, "beforeRound", 1, Number.MAX_SAFE_INTEGER);
    }
    return params;
  }

  if (action === "experiments.behavior") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.behavior requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["seriesId", "fromRound", "toRound", "character", "minOffers", "tableLimit", "timeoutMs"],
      "experiments.behavior params",
    );
    const params = { seriesId: validateSeriesId(rawParams.seriesId) };
    if (rawParams.fromRound !== undefined && rawParams.fromRound !== null) {
      params.fromRound = validateIntRange(rawParams.fromRound, "fromRound", 1, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.toRound !== undefined && rawParams.toRound !== null) {
      params.toRound = validateIntRange(rawParams.toRound, "toRound", 1, Number.MAX_SAFE_INTEGER);
    }
    if (params.fromRound !== undefined && params.toRound !== undefined) {
      if (params.fromRound > params.toRound) {
        throw new SpireError("BAD_REQUEST", `fromRound (${params.fromRound}) cannot exceed toRound (${params.toRound}).`);
      }
      if (params.toRound - params.fromRound + 1 > MAX_BEHAVIOR_ROUND_SPAN) {
        throw new SpireError(
          "RANGE_TOO_LARGE",
          `Requested round range (${params.fromRound}..${params.toRound}) exceeds maximum span of ${MAX_BEHAVIOR_ROUND_SPAN} rounds.`,
        );
      }
    }
    if (rawParams.character !== undefined && rawParams.character !== null) {
      if (typeof rawParams.character !== "string" || !VALID_BEHAVIOR_CHARACTERS.includes(rawParams.character.trim())) {
        throw new SpireError("BAD_REQUEST", `character must be one of: ${VALID_BEHAVIOR_CHARACTERS.join(", ")}.`);
      }
      params.character = rawParams.character.trim();
    }
    if (rawParams.minOffers !== undefined && rawParams.minOffers !== null) {
      params.minOffers = validateIntRange(rawParams.minOffers, "minOffers", 0, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.tableLimit !== undefined && rawParams.tableLimit !== null) {
      params.tableLimit = validateIntRange(rawParams.tableLimit, "tableLimit", 1, MAX_BEHAVIOR_TABLE_LIMIT);
    }
    if (rawParams.timeoutMs !== undefined && rawParams.timeoutMs !== null) {
      params.timeoutMs = validateIntRange(rawParams.timeoutMs, "timeoutMs", 1, MAX_BEHAVIOR_TIMEOUT_MS);
    }
    return params;
  }

  if (action === "experiments.preview") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.preview requires a params object.");
    }
    assertAllowedKeys(rawParams, ["config", "scheduleLimit"], "experiments.preview params");
    const config = validateLaunchConfigObject(rawParams.config);
    const params = { config };
    if (rawParams.scheduleLimit !== undefined && rawParams.scheduleLimit !== null) {
      params.scheduleLimit = validateIntRange(rawParams.scheduleLimit, "scheduleLimit", 1, 50);
    }
    return params;
  }

  if (action === "experiments.launch") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.launch requires a params object.");
    }
    assertAllowedKeys(rawParams, ["config", "requestId"], "experiments.launch params");
    const requestId = validateRequestId(rawParams.requestId);
    const config = validateLaunchConfigObject(rawParams.config);
    return { config, requestId };
  }

  if (action === "experiments.extend") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "experiments.extend requires a params object.");
    }
    assertAllowedKeys(rawParams, ["seriesId", "rounds", "requestId"], "experiments.extend params");
    const seriesId = validateSeriesId(rawParams.seriesId);
    const rounds = validateIntRange(rawParams.rounds, "rounds", 1, 1000);
    const requestId = validateRequestId(rawParams.requestId);
    return { seriesId, rounds, requestId };
  }

  if (action === "experiments.pause" || action === "experiments.resume") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", `${action} requires a params object.`);
    }
    assertAllowedKeys(rawParams, ["seriesId", "requestId"], `${action} params`);
    const seriesId = validateSeriesId(rawParams.seriesId);
    const requestId = validateRequestId(rawParams.requestId);
    return { seriesId, requestId };
  }

  if (action === "rounds.compare") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "rounds.compare requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["seriesId", "baselineRound", "comparisonRound", "seed"],
      "rounds.compare params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      baselineRound: validateIntRange(rawParams.baselineRound, "baselineRound", 1, Number.MAX_SAFE_INTEGER),
      comparisonRound: validateIntRange(rawParams.comparisonRound, "comparisonRound", 1, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.seed !== undefined && rawParams.seed !== null) {
      if (!Number.isSafeInteger(rawParams.seed) || rawParams.seed < 0) {
        throw new SpireError("BAD_REQUEST", "seed must be a non-negative integer.");
      }
      params.seed = rawParams.seed;
    }
    return params;
  }

  if (action === "rounds.compare_inputs") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "rounds.compare_inputs requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["seriesId", "baselineRound", "comparisonRound", "offset", "limit"],
      "rounds.compare_inputs params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      baselineRound: validateIntRange(rawParams.baselineRound, "baselineRound", 1, Number.MAX_SAFE_INTEGER),
      comparisonRound: validateIntRange(rawParams.comparisonRound, "comparisonRound", 1, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.offset !== undefined && rawParams.offset !== null) {
      params.offset = validateIntRange(rawParams.offset, "offset", 0, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_COMPARE_INPUTS_LIMIT);
    }
    return params;
  }

  if (action === "rounds.progress") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "rounds.progress requires a params object.");
    }
    assertAllowedKeys(rawParams, ["seriesId", "round"], "rounds.progress params");
    return {
      seriesId: validateSeriesId(rawParams.seriesId),
      round: validateIntRange(rawParams.round, "round", 1, Number.MAX_SAFE_INTEGER),
    };
  }

  if (action === "rounds.replay") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "rounds.replay requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["seriesId", "round", "seed", "phase", "cursor", "windowSize", "timeoutMs"],
      "rounds.replay params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      round: validateIntRange(rawParams.round, "round", 1, Number.MAX_SAFE_INTEGER),
      seed: validateIntRange(rawParams.seed, "seed", 0, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.phase !== undefined && rawParams.phase !== null) {
      if (typeof rawParams.phase !== "string" || !VALID_REPLAY_PHASES.includes(rawParams.phase.trim())) {
        throw new SpireError("BAD_REQUEST", `phase must be one of: ${VALID_REPLAY_PHASES.join(", ")}.`);
      }
      params.phase = rawParams.phase.trim();
    }
    if (rawParams.cursor !== undefined && rawParams.cursor !== null) {
      params.cursor = validateIntRange(rawParams.cursor, "cursor", 0, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.windowSize !== undefined && rawParams.windowSize !== null) {
      params.windowSize = validateIntRange(rawParams.windowSize, "windowSize", 1, MAX_REPLAY_WINDOW_SIZE);
    }
    if (rawParams.timeoutMs !== undefined && rawParams.timeoutMs !== null) {
      params.timeoutMs = validateIntRange(rawParams.timeoutMs, "timeoutMs", 1, MAX_REPLAY_TIMEOUT_MS);
    }
    return params;
  }

  if (action === "rounds.analyze") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "rounds.analyze requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      [
        "seriesId",
        "baselineRound",
        "comparisonRound",
        "limit",
        "character",
        "seeds",
        "exampleLimit",
        "exampleOffset",
        "findingId",
        "findingLimit",
        "findingOffset",
        "opportunityLimit",
        "opportunityOffset",
        "timeoutMs",
      ],
      "rounds.analyze params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      baselineRound: validateIntRange(rawParams.baselineRound, "baselineRound", 1, Number.MAX_SAFE_INTEGER),
      comparisonRound: validateIntRange(rawParams.comparisonRound, "comparisonRound", 1, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_ANALYZE_LIMIT);
    }
    if (rawParams.character !== undefined && rawParams.character !== null) {
      if (typeof rawParams.character !== "string" || !VALID_REPLAY_CHARACTERS.includes(rawParams.character.trim())) {
        throw new SpireError("BAD_REQUEST", `character must be one of: ${VALID_REPLAY_CHARACTERS.join(", ")}.`);
      }
      params.character = rawParams.character.trim();
    }
    if (rawParams.seeds !== undefined && rawParams.seeds !== null) {
      if (!Array.isArray(rawParams.seeds) || rawParams.seeds.length === 0 || rawParams.seeds.length > MAX_ANALYZE_SEEDS) {
        throw new SpireError("BAD_REQUEST", `seeds must be a non-empty array of at most ${MAX_ANALYZE_SEEDS} integers.`);
      }
      params.seeds = rawParams.seeds.map((s) => validateIntRange(s, "seeds[]", 0, Number.MAX_SAFE_INTEGER));
    }
    if (rawParams.exampleLimit !== undefined && rawParams.exampleLimit !== null) {
      params.exampleLimit = validateIntRange(rawParams.exampleLimit, "exampleLimit", 1, MAX_ANALYZE_EXAMPLE_LIMIT);
    }
    if (rawParams.findingId !== undefined && rawParams.findingId !== null) {
      if (typeof rawParams.findingId !== "string" || !rawParams.findingId.trim()) {
        throw new SpireError("BAD_REQUEST", "findingId must be a non-empty string.");
      }
      params.findingId = rawParams.findingId;
    }
    if (rawParams.exampleOffset !== undefined && rawParams.exampleOffset !== null) {
      params.exampleOffset = validateIntRange(rawParams.exampleOffset, "exampleOffset", 0, Number.MAX_SAFE_INTEGER);
      if (params.exampleOffset > 0 && !params.findingId) {
        throw new SpireError("BAD_REQUEST", "exampleOffset requires findingId when nonzero.");
      }
    }
    if (rawParams.findingLimit !== undefined && rawParams.findingLimit !== null) {
      params.findingLimit = validateIntRange(rawParams.findingLimit, "findingLimit", 1, MAX_ANALYZE_FINDING_LIMIT);
    }
    if (rawParams.findingOffset !== undefined && rawParams.findingOffset !== null) {
      params.findingOffset = validateIntRange(rawParams.findingOffset, "findingOffset", 0, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.opportunityLimit !== undefined && rawParams.opportunityLimit !== null) {
      params.opportunityLimit = validateIntRange(rawParams.opportunityLimit, "opportunityLimit", 1, MAX_ANALYZE_OPPORTUNITY_LIMIT);
    }
    if (rawParams.opportunityOffset !== undefined && rawParams.opportunityOffset !== null) {
      params.opportunityOffset = validateIntRange(rawParams.opportunityOffset, "opportunityOffset", 0, Number.MAX_SAFE_INTEGER);
    }
    if (rawParams.timeoutMs !== undefined && rawParams.timeoutMs !== null) {
      params.timeoutMs = validateIntRange(rawParams.timeoutMs, "timeoutMs", 1, MAX_ANALYZE_TIMEOUT_MS);
    }
    return params;
  }

  if (action === "watches.create") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "watches.create requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      [
        "watchId",
        "seriesId",
        "round",
        "pollIntervalMs",
        "timeoutMs",
        "stallMs",
        "mode",
        "unattendedOptIn",
        "followUpBudget",
        "label",
      ],
      "watches.create params",
    );
    const params = {
      seriesId: validateSeriesId(rawParams.seriesId),
      round: validateIntRange(rawParams.round, "round", 1, Number.MAX_SAFE_INTEGER),
    };
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.pollIntervalMs !== undefined && rawParams.pollIntervalMs !== null) {
      params.pollIntervalMs = validateIntRange(
        rawParams.pollIntervalMs,
        "pollIntervalMs",
        MIN_WATCH_POLL_INTERVAL_MS,
        MAX_WATCH_POLL_INTERVAL_MS,
      );
    }
    if (rawParams.timeoutMs !== undefined && rawParams.timeoutMs !== null) {
      params.timeoutMs = validateIntRange(
        rawParams.timeoutMs,
        "timeoutMs",
        MIN_WATCH_TIMEOUT_MS,
        MAX_WATCH_TIMEOUT_MS,
      );
    }
    if (rawParams.stallMs !== undefined && rawParams.stallMs !== null) {
      params.stallMs = validateIntRange(rawParams.stallMs, "stallMs", 0, MAX_WATCH_TIMEOUT_MS);
    }
    if (rawParams.mode !== undefined && rawParams.mode !== null) {
      if (typeof rawParams.mode !== "string" || !VALID_WATCH_MODES.includes(rawParams.mode.trim())) {
        throw new SpireError("BAD_REQUEST", `mode must be one of: ${VALID_WATCH_MODES.join(", ")}.`);
      }
      params.mode = rawParams.mode.trim();
    }
    if (rawParams.unattendedOptIn !== undefined && rawParams.unattendedOptIn !== null) {
      if (typeof rawParams.unattendedOptIn !== "boolean") {
        throw new SpireError("BAD_REQUEST", "unattendedOptIn must be a boolean.");
      }
      params.unattendedOptIn = rawParams.unattendedOptIn;
    }
    if (rawParams.followUpBudget !== undefined && rawParams.followUpBudget !== null) {
      params.followUpBudget = validateFollowUpBudget(rawParams.followUpBudget);
    }
    if (rawParams.label !== undefined && rawParams.label !== null) {
      if (typeof rawParams.label !== "string" || rawParams.label.trim().length > 256) {
        throw new SpireError("BAD_REQUEST", "label must be a string of at most 256 characters.");
      }
      params.label = rawParams.label.trim();
    }
    if (params.mode === "unattended") {
      if (params.unattendedOptIn !== true) {
        throw new SpireError(
          "UNATTENDED_OPT_IN_REQUIRED",
          "Unattended watch mode requires explicit unattendedOptIn: true.",
        );
      }
      if (!params.followUpBudget) {
        throw new SpireError(
          "BAD_REQUEST",
          "Unattended watch mode requires an explicit bounded followUpBudget.",
        );
      }
    }
    return params;
  }

  if (action === "watches.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "watches.list params must be a JSON object.");
    }
    assertAllowedKeys(rawParams, ["status", "seriesId", "limit"], "watches.list params");
    const params = {};
    if (rawParams.status !== undefined && rawParams.status !== null) {
      if (typeof rawParams.status !== "string" || !VALID_WATCH_STATUSES.includes(rawParams.status.trim())) {
        throw new SpireError("BAD_REQUEST", `status must be one of: ${VALID_WATCH_STATUSES.join(", ")}.`);
      }
      params.status = rawParams.status.trim();
    }
    if (rawParams.seriesId !== undefined && rawParams.seriesId !== null) {
      params.seriesId = validateSeriesId(rawParams.seriesId);
    }
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_WATCH_LIST_LIMIT);
    }
    return params;
  }

  if (action === "watches.show" || action === "watches.cancel") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", `${action} requires a params object.`);
    }
    const allowed = action === "watches.cancel" ? ["watchId", "reason"] : ["watchId"];
    assertAllowedKeys(rawParams, allowed, `${action} params`);
    const params = { watchId: validateWatchId(rawParams.watchId) };
    if (action === "watches.cancel" && rawParams.reason !== undefined && rawParams.reason !== null) {
      if (typeof rawParams.reason !== "string" || rawParams.reason.trim().length > 512) {
        throw new SpireError("BAD_REQUEST", "reason must be a string of at most 512 characters.");
      }
      params.reason = rawParams.reason.trim();
    }
    return params;
  }

  if (action === "events.list") {
    if (rawParams === undefined) return {};
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "events.list params must be a JSON object.");
    }
    assertAllowedKeys(
      rawParams,
      ["watchId", "status", "kind", "actionableOnly", "pendingOnly", "limit"],
      "events.list params",
    );
    const params = {};
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.status !== undefined && rawParams.status !== null) {
      if (typeof rawParams.status !== "string" || !VALID_EVENT_STATUSES.includes(rawParams.status.trim())) {
        throw new SpireError("BAD_REQUEST", `status must be one of: ${VALID_EVENT_STATUSES.join(", ")}.`);
      }
      params.status = rawParams.status.trim();
    }
    if (rawParams.kind !== undefined && rawParams.kind !== null) {
      if (typeof rawParams.kind !== "string" || !VALID_EVENT_KINDS.includes(rawParams.kind.trim())) {
        throw new SpireError("BAD_REQUEST", `kind must be one of: ${VALID_EVENT_KINDS.join(", ")}.`);
      }
      params.kind = rawParams.kind.trim();
    }
    if (rawParams.actionableOnly !== undefined && rawParams.actionableOnly !== null) {
      if (typeof rawParams.actionableOnly !== "boolean") {
        throw new SpireError("BAD_REQUEST", "actionableOnly must be a boolean.");
      }
      params.actionableOnly = rawParams.actionableOnly;
    }
    if (rawParams.pendingOnly !== undefined && rawParams.pendingOnly !== null) {
      if (typeof rawParams.pendingOnly !== "boolean") {
        throw new SpireError("BAD_REQUEST", "pendingOnly must be a boolean.");
      }
      params.pendingOnly = rawParams.pendingOnly;
    }
    if (rawParams.limit !== undefined && rawParams.limit !== null) {
      params.limit = validateIntRange(rawParams.limit, "limit", 1, MAX_EVENT_LIST_LIMIT);
    }
    return params;
  }

  if (action === "events.decide") {
    if (!rawParams || typeof rawParams !== "object" || Array.isArray(rawParams)) {
      throw new SpireError("BAD_REQUEST", "events.decide requires a params object.");
    }
    assertAllowedKeys(
      rawParams,
      ["eventId", "watchId", "action", "summary", "recommendation", "launchConfig", "consumerId"],
      "events.decide params",
    );
    const eventId = validateEventId(rawParams.eventId);
    if (typeof rawParams.action !== "string" || !VALID_DECISION_ACTIONS.includes(rawParams.action.trim())) {
      throw new SpireError("BAD_REQUEST", `action must be one of: ${VALID_DECISION_ACTIONS.join(", ")}.`);
    }
    const actionName = rawParams.action.trim();
    const params = { eventId, action: actionName };
    if (rawParams.watchId !== undefined && rawParams.watchId !== null) {
      params.watchId = validateWatchId(rawParams.watchId);
    }
    if (rawParams.summary !== undefined && rawParams.summary !== null) {
      if (typeof rawParams.summary !== "string" || rawParams.summary.trim().length > 2048) {
        throw new SpireError("BAD_REQUEST", "summary must be a string of at most 2048 characters.");
      }
      params.summary = rawParams.summary.trim();
    }
    if (rawParams.recommendation !== undefined && rawParams.recommendation !== null) {
      if (typeof rawParams.recommendation !== "object" || Array.isArray(rawParams.recommendation)) {
        throw new SpireError("BAD_REQUEST", "recommendation must be a JSON object.");
      }
      params.recommendation = rawParams.recommendation;
    }
    if (rawParams.consumerId !== undefined && rawParams.consumerId !== null) {
      if (typeof rawParams.consumerId !== "string" || !rawParams.consumerId.trim() || rawParams.consumerId.trim().length > 128) {
        throw new SpireError("BAD_REQUEST", "consumerId must be a non-empty string (at most 128 characters).");
      }
      params.consumerId = rawParams.consumerId.trim();
    }
    if (rawParams.launchConfig !== undefined && rawParams.launchConfig !== null) {
      params.launchConfig = validateLaunchConfigObject(rawParams.launchConfig);
    }
    if (actionName === "launch" && !params.launchConfig) {
      throw new SpireError("BAD_REQUEST", "events.decide with action 'launch' requires launchConfig.");
    }
    return params;
  }

  throw new SpireError("BAD_REQUEST", "Unsupported daemon action.");
}

export function validateIpcRequest(line) {
  let parsed;
  try {
    parsed = JSON.parse(line);
  } catch {
    throw new SpireError("BAD_REQUEST", "IPC request must be valid JSON.");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new SpireError("BAD_REQUEST", "IPC request must be a JSON object.");
  }
  const keys = Object.keys(parsed);
  if (keys.some((key) => key !== "action" && key !== "version" && key !== "params")) {
    throw new SpireError("BAD_REQUEST", "IPC request contains unsupported fields.");
  }
  if (parsed.version !== undefined && parsed.version !== DAEMON_SCHEMA_VERSION) {
    throw new SpireError("BAD_REQUEST", `Unsupported IPC protocol version: ${parsed.version}.`);
  }
  if (typeof parsed.action !== "string" || !ALLOWED_IPC_ACTIONS.has(parsed.action)) {
    throw new SpireError("BAD_REQUEST", "Unsupported daemon action.");
  }
  const params = validateIpcParams(parsed.action, parsed.params);
  return {
    action: parsed.action,
    version: DAEMON_SCHEMA_VERSION,
    ...(params !== undefined ? { params } : {}),
  };
}

function serializeBoundedResponse(payload) {
  let text = `${JSON.stringify(payload)}\n`;
  if (Buffer.byteLength(text) > MAX_IPC_RESPONSE_BYTES) {
    text = `${JSON.stringify(buildErrorResponse("RESPONSE_TOO_LARGE", "Daemon response exceeded maximum allowed size."))}\n`;
  }
  return text;
}

export async function createIpcServer(socketPath, onAction, { readTimeoutMs = 5_000 } = {}) {
  await mkdir(dirname(socketPath), { recursive: true, mode: 0o700 });
  const activeSockets = new Set();

  const server = createServer((socket) => {
    activeSockets.add(socket);
    let buffer = Buffer.alloc(0);
    let handled = false;

    const finish = (response) => {
      if (handled) return;
      handled = true;
      clearTimeout(timer);
      if (!socket.destroyed && socket.writable) {
        socket.end(serializeBoundedResponse(response));
      }
    };

    const timer = setTimeout(() => {
      finish(buildErrorResponse("REQUEST_TIMEOUT", "IPC request timed out."));
    }, readTimeoutMs);

    socket.on("error", () => {
      // Client disconnects must never crash or stop the daemon.
      clearTimeout(timer);
    });

    socket.on("close", () => {
      clearTimeout(timer);
      activeSockets.delete(socket);
    });

    socket.on("data", (chunk) => {
      if (handled) return;
      if (buffer.length + chunk.length > MAX_IPC_REQUEST_BYTES) {
        finish(buildErrorResponse("PAYLOAD_TOO_LARGE", `IPC request exceeds ${MAX_IPC_REQUEST_BYTES} bytes.`));
        return;
      }
      buffer = buffer.length ? Buffer.concat([buffer, chunk]) : Buffer.from(chunk);
      const newline = buffer.indexOf(0x0a);
      if (newline === -1) return;

      const line = buffer.subarray(0, newline).toString("utf8").trim();
      handled = true;
      clearTimeout(timer);

      let request;
      try {
        request = validateIpcRequest(line);
      } catch (error) {
        if (!socket.destroyed && socket.writable) {
          socket.end(serializeBoundedResponse(buildErrorResponse(error.code ?? "BAD_REQUEST", error.message, {}, error.details)));
        }
        return;
      }

      Promise.resolve()
        .then(() => onAction(request))
        .then((result) => {
          if (!socket.destroyed && socket.writable) {
            socket.end(serializeBoundedResponse(result));
          }
        })
        .catch((error) => {
          const code = error instanceof SpireError ? error.code : "INTERNAL_ERROR";
          const message = error?.message ?? "Daemon request failed.";
          if (!socket.destroyed && socket.writable) {
            socket.end(serializeBoundedResponse(buildErrorResponse(code, message)));
          }
        });
    });
  });

  await new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(socketPath, () => {
      server.removeListener("error", reject);
      resolve();
    });
  });

  await chmod(socketPath, 0o600).catch(() => {});

  return {
    server,
    close: async () => {
      for (const socket of activeSockets) {
        try { socket.destroy(); } catch {}
      }
      activeSockets.clear();
      await new Promise((resolve) => server.close(() => resolve()));
      await unlink(socketPath).catch(() => {});
    },
  };
}

export function sendIpcRequest(socketPath, action, { params, timeoutMs = DEFAULT_IPC_TIMEOUT_MS, signal } = {}) {
  return new Promise((resolve, reject) => {
    if (signal?.aborted) {
      reject(new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
      return;
    }
    const socket = createConnection({ path: socketPath });
    let buffer = Buffer.alloc(0);
    let settled = false;

    const onAbort = () => {
      done(reject, new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
    };

    const done = (fn, value) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      signal?.removeEventListener("abort", onAbort);
      socket.destroy();
      fn(value);
    };

    signal?.addEventListener("abort", onAbort, { once: true });

    const timer = setTimeout(() => {
      done(reject, new SpireError("REQUEST_TIMEOUT", `Timed out waiting for daemon response (${action}).`));
    }, timeoutMs);

    socket.once("error", (error) => {
      if (error.code === "ENOENT" || error.code === "ECONNREFUSED") {
        done(reject, new SpireError("DAEMON_NOT_RUNNING", "Observer daemon is not running."));
        return;
      }
      done(reject, new SpireError("IPC_ERROR", `Daemon socket error (${error.code ?? error.message}).`));
    });

    socket.once("connect", () => {
      const request = params !== undefined
        ? { version: DAEMON_SCHEMA_VERSION, action, params }
        : { version: DAEMON_SCHEMA_VERSION, action };
      socket.write(`${JSON.stringify(request)}\n`);
    });

    socket.on("data", (chunk) => {
      if (buffer.length + chunk.length > MAX_IPC_RESPONSE_BYTES) {
        done(reject, new SpireError("RESPONSE_TOO_LARGE", "Daemon response exceeded size limit."));
        return;
      }
      buffer = buffer.length ? Buffer.concat([buffer, chunk]) : Buffer.from(chunk);
      const newline = buffer.indexOf(0x0a);
      if (newline === -1) return;
      const line = buffer.subarray(0, newline).toString("utf8");
      try {
        done(resolve, JSON.parse(line));
      } catch {
        done(reject, new SpireError("IPC_ERROR", "Daemon returned invalid JSON."));
      }
    });

    socket.once("end", () => {
      if (settled) return;
      const line = buffer.toString("utf8").trim();
      if (!line) {
        done(reject, new SpireError("IPC_ERROR", "Daemon closed connection without a response."));
        return;
      }
      try {
        done(resolve, JSON.parse(line));
      } catch {
        done(reject, new SpireError("IPC_ERROR", "Daemon returned invalid JSON."));
      }
    });
  });
}

export async function probeDaemonSocket(socketPath, { timeoutMs = 1_000 } = {}) {
  try {
    const reply = await sendIpcRequest(socketPath, "ping", { timeoutMs });
    return Boolean(reply?.ok && Number.isInteger(reply.pid));
  } catch {
    return false;
  }
}
