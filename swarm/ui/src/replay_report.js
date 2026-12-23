import { campaignCharacters } from "../../web/protocol.mjs";
import { behaviorPatterns, pairObservations } from "./behavior_patterns.js";
import { entityName } from "./entity_meta.js";
import { pairEvaluations } from "./evaluation_pairs.js";
import { runIdentity } from "./experiment_research.js";
import { groupSeries } from "./metrics.js";
import { buildRoundsCompareReport } from "./observer_reports.js";
import { alignReplays } from "./replay_alignment.js";
import { replaySteps } from "./replay_steps.js";
import {
  enemyNames,
  floorLocation,
  replayUnavailable,
  roomTitle,
  stepLabel,
  targetName,
} from "./replay_trace.js";

export const VALID_REPLAY_PHASES = Object.freeze(["eval", "train"]);
export const VALID_REPLAY_CHARACTERS = Object.freeze(["all", ...campaignCharacters]);

export const DEFAULT_REPLAY_WINDOW_SIZE = 25;
export const MAX_REPLAY_WINDOW_SIZE = 100;
export const DEFAULT_REPLAY_TIMEOUT_MS = 15_000;
export const MAX_REPLAY_TIMEOUT_MS = 60_000;
export const MAX_REPLAY_WINDOW_BYTES = 180_000;

export const DEFAULT_ANALYZE_LIMIT = 10;
export const MAX_ANALYZE_LIMIT = 50;
export const DEFAULT_ANALYZE_EXAMPLE_LIMIT = 5;
export const MAX_ANALYZE_EXAMPLE_LIMIT = 25;
export const DEFAULT_ANALYZE_FINDING_LIMIT = 20;
export const MAX_ANALYZE_FINDING_LIMIT = 50;
export const DEFAULT_ANALYZE_OPPORTUNITY_LIMIT = 25;
export const MAX_ANALYZE_OPPORTUNITY_LIMIT = 100;
export const DEFAULT_ANALYZE_TIMEOUT_MS = 30_000;
export const MAX_ANALYZE_TIMEOUT_MS = 120_000;
export const MAX_ANALYZE_SEEDS = 50;
export const MAX_REPLAY_REPORT_BYTES = 200_000;
const ANALYZE_BLOB_START_TIMEOUT_MS = 3_000;

const utf8Encoder = new TextEncoder();
function utf8ByteLength(value) {
  return utf8Encoder.encode(typeof value === "string" ? value : JSON.stringify(value)).byteLength;
}

export const REPLAY_RECORDING_SCOPE_CAVEAT =
  "Recorded decision windows contain reconstructed room routes, decisions, floor entry/exit HP and gold, combat opening hands, early-turn enemy snapshots, ordered actions, and enemy-phase HP/Block where recorded. Per-action board state, changing hands, historical inventories, and alternate map branches are not carried in recordings.";

export const PAIRED_DESCRIPTIVE_EVIDENCE_CAVEAT =
  "Paired replay findings are descriptive evidence over recorded trajectories and do not establish causation or playing strength, especially after paths, observations, or choices diverge. A ready peer link or offered digest establishes retention eligibility at most, not retrievability.";

function isPositiveInt(value) {
  return Number.isInteger(value) && value >= 1;
}

function isNonNegativeSafeInt(value) {
  return Number.isSafeInteger(value) && value >= 0;
}

function repeatedFloorVisits(floors) {
  const counts = new Map();
  return floors.map(({ act, floor }) => {
    const key = JSON.stringify([act ?? null, floor ?? null]);
    const count = (counts.get(key) ?? 0) + 1;
    counts.set(key, count);
    return count;
  });
}

export function classifyReplayFailure(error, { inWindow = true, timedOut = false, externalAborted = false } = {}) {
  if (externalAborted) {
    return { status: "unattempted", seedStatus: "unavailable", reason: "Session closed before replay completed." };
  }
  const message = error?.message ?? String(error ?? "Replay unavailable.");
  if (timedOut) {
    return { status: "timed_out", seedStatus: "timed_out", reason: message || "Replay request timed out." };
  }
  if (!inWindow || /outside the retained replay window/i.test(message)) {
    return {
      status: "outside_retention",
      seedStatus: "outside_retention",
      reason: "Recording digest is outside the browser's retained replay window.",
    };
  }
  if (error?.code === "PLAYBACK_ASSET_UNAVAILABLE" || /Pinned playback assets are unavailable/i.test(message)) {
    return {
      status: "asset_unavailable",
      seedStatus: "asset_unavailable",
      reason: message,
    };
  }
  if (/integrity verification failed|SHA-256 mismatch|invalid experience|invalid json|unexpected token/i.test(message) || error instanceof SyntaxError) {
    return {
      status: "invalid_or_failed",
      seedStatus: "invalid",
      reason: message,
    };
  }
  if (/Gameplay reconstruction failed/i.test(message)) {
    return {
      status: "invalid_or_failed",
      seedStatus: "failed_reconstruction",
      reason: message,
    };
  }
  if (replayUnavailable(message)) {
    return {
      status: "unavailable",
      seedStatus: "unavailable",
      reason: message,
    };
  }
  return {
    status: "invalid_or_failed",
    seedStatus: "failed_reconstruction",
    reason: message,
  };
}

export function validateRoundReplayParams(options = {}) {
  const seriesId = typeof options.seriesId === "string" ? options.seriesId.trim() : "";
  if (!seriesId || seriesId.length > 128) {
    return { ok: false, error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string (at most 128 characters)." } };
  }
  if (!isPositiveInt(options.round)) {
    return { ok: false, error: { code: "BAD_ARGS", message: "round must be a positive integer." } };
  }
  if (!isNonNegativeSafeInt(options.seed)) {
    return { ok: false, error: { code: "BAD_ARGS", message: "seed must be a non-negative integer." } };
  }
  const phase = options.phase === undefined || options.phase === null ? "eval" : String(options.phase).trim();
  if (!VALID_REPLAY_PHASES.includes(phase)) {
    return { ok: false, error: { code: "BAD_ARGS", message: `phase must be one of: ${VALID_REPLAY_PHASES.join(", ")}.` } };
  }
  const cursor = options.cursor === undefined || options.cursor === null ? 0 : options.cursor;
  if (!Number.isInteger(cursor) || cursor < 0) {
    return { ok: false, error: { code: "BAD_ARGS", message: "cursor must be a non-negative integer." } };
  }
  const windowSize = options.windowSize === undefined || options.windowSize === null
    ? DEFAULT_REPLAY_WINDOW_SIZE
    : options.windowSize;
  if (!Number.isInteger(windowSize) || windowSize < 1 || windowSize > MAX_REPLAY_WINDOW_SIZE) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `windowSize must be an integer between 1 and ${MAX_REPLAY_WINDOW_SIZE}.` },
    };
  }
  const timeoutMs = options.timeoutMs === undefined || options.timeoutMs === null
    ? DEFAULT_REPLAY_TIMEOUT_MS
    : options.timeoutMs;
  if (!Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > MAX_REPLAY_TIMEOUT_MS) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `timeoutMs must be an integer between 1 and ${MAX_REPLAY_TIMEOUT_MS}.` },
    };
  }
  return {
    ok: true,
    params: { seriesId, round: options.round, seed: options.seed, phase, cursor, windowSize, timeoutMs },
  };
}

function buildSeedSummary(manifest, result, seed) {
  const run = runIdentity(manifest, result);
  const stats = result.summary ?? {};
  return {
    manifestId: manifest.id,
    seriesId: manifest.series_id,
    round: manifest.round,
    phase: manifest.phase,
    chunkIndex: result.chunk_index,
    seed,
    digest: result.digest,
    character: run.character,
    ascension: Number.isInteger(manifest.ascension) ? manifest.ascension : 0,
    engineVersion: manifest.engine_version ?? null,
    modelRevision: manifest.model_revision ?? null,
    outcome: run.outcome,
    floors: run.floors,
    capped: Boolean(stats.truncated),
    resultSummary: {
      count: Number.isFinite(stats.count) ? stats.count : null,
      wins: Number.isFinite(stats.wins) ? stats.wins : null,
      losses: Number.isFinite(stats.losses) ? stats.losses : null,
      truncated: Number.isFinite(stats.truncated) ? stats.truncated : null,
      hp: Number.isFinite(stats.hp) ? stats.hp : null,
      decisions: Number.isFinite(stats.decisions) ? stats.decisions : null,
      totalFloors: Number.isFinite(stats.total_floors) ? stats.total_floors : null,
      combats: Number.isFinite(stats.combats) ? stats.combats : null,
      combatWins: Number.isFinite(stats.combat_wins) ? stats.combat_wins : null,
    },
  };
}

function projectReplayWindow(trace, { cursor, windowSize, summary }) {
  const floors = Array.isArray(trace?.floors) ? trace.floors : [];
  const steps = replaySteps(floors);
  const visits = repeatedFloorVisits(floors);

  if (steps.length > 0 && cursor >= steps.length) {
    return {
      ok: false,
      error: {
        code: "INVALID_CURSOR",
        message: `Requested cursor ${cursor} is out of range (totalSteps=${steps.length}, valid range 0..${steps.length - 1}).`,
        details: {
          cursor,
          totalSteps: steps.length,
          maxCursor: steps.length - 1,
        },
      },
    };
  }
  if (steps.length === 0 && cursor > 0) {
    return {
      ok: false,
      error: {
        code: "INVALID_CURSOR",
        message: `Requested cursor ${cursor} is out of range for an empty recording (totalSteps=0).`,
        details: { cursor, totalSteps: 0, maxCursor: 0 },
      },
    };
  }

  // Track first/last step index per floor so floor entry/exit resources attach cleanly.
  const floorBounds = new Map();
  steps.forEach((step, idx) => {
    const existing = floorBounds.get(step.floor);
    if (!existing) floorBounds.set(step.floor, { first: idx, last: idx });
    else existing.last = idx;
  });

  const slice = steps.slice(cursor, cursor + windowSize);
  const enemyNamesByFloor = new Map();
  const items = [];
  let usedBytes = 2; // "[]"
  let truncatedByByteBudget = false;
  for (let offset = 0; offset < slice.length; offset += 1) {
    const step = slice[offset];
    const stepCursor = cursor + offset;
    const floor = floors[step.floor] ?? {};
    const bounds = floorBounds.get(step.floor);
    const turnSnapshot = step.turn != null ? floor.combat?.turns?.[step.turn] : null;
    if (floor.combat && !enemyNamesByFloor.has(step.floor)) {
      enemyNamesByFloor.set(step.floor, enemyNames(floor.combat));
    }
    const names = enemyNamesByFloor.get(step.floor);
    const action = step.action ?? null;
    const recordedData = {};
    if (bounds?.first === stepCursor && floor.before) {
      recordedData.floorBefore = {
        hp: floor.before.hp ?? null,
        gold: floor.before.gold ?? null,
      };
    }
    if (bounds?.last === stepCursor) {
      if (floor.after) {
        recordedData.floorAfter = {
          hp: floor.after.hp ?? null,
          gold: floor.after.gold ?? null,
        };
      }
      if (floor.cleared !== undefined) recordedData.cleared = Boolean(floor.cleared);
      if (floor.combat?.outcome) recordedData.combatOutcome = floor.combat.outcome;
    }
    if (step.phase === "combat" && turnSnapshot && (step.actionIndex === 0 || step.actionIndex == null)) {
      if (turnSnapshot.die != null) recordedData.die = turnSnapshot.die;
      if (Array.isArray(turnSnapshot.hand)) {
        recordedData.openingHand = turnSnapshot.hand.map(entityName);
      }
      if (Array.isArray(turnSnapshot.enemies)) {
        recordedData.enemies = turnSnapshot.enemies.map((enemy) => ({
          name: names?.get(enemy.id) ?? entityName(enemy),
          hp: enemy.hp ?? null,
          maxHp: enemy.max_hp ?? null,
          block: enemy.block ?? null,
        }));
      }
    }
    if (step.phase === "enemy" && turnSnapshot) {
      if (turnSnapshot.enemy_before) {
        recordedData.enemyBefore = {
          hp: turnSnapshot.enemy_before.hp ?? null,
          block: turnSnapshot.enemy_before.block ?? null,
        };
      }
      if (turnSnapshot.enemy_after) {
        recordedData.enemyAfter = {
          hp: turnSnapshot.enemy_after.hp ?? null,
          block: turnSnapshot.enemy_after.block ?? null,
        };
      }
    }
    if (action?.card) recordedData.card = entityName(action.card);
    if (action?.item) recordedData.item = entityName(action.item);
    if (action?.price != null) recordedData.price = action.price;
    if (action?.kind === "reward" && Array.isArray(action.offered)) {
      recordedData.reward = {
        type: action.reward ?? null,
        action: action.action ?? null,
        revealed: Boolean(action.revealed),
        offered: action.offered.map(entityName),
        selected: Array.isArray(action.selected) ? action.selected.map(entityName) : [],
      };
    }

    const item = {
      cursor: stepCursor,
      floorIndex: step.floor,
      act: floor.act ?? null,
      floor: floor.floor ?? null,
      repeatVisit: visits[step.floor] ?? 1,
      location: floorLocation(floor),
      room: floor.room ?? null,
      roomKind: floor.kind ?? null,
      roomTitle: roomTitle(floor),
      phase: step.phase,
      turn: step.turn != null ? (turnSnapshot?.number ?? step.turn + 1) : null,
      turnIndex: step.turn ?? null,
      actionIndex: step.actionIndex ?? null,
      actionKind: action?.kind ?? (step.phase === "enemy" ? "enemy_phase" : null),
      label: step.phase === "enemy" ? "Enemy phase" : stepLabel(action, floor),
      target: targetName(action, names) ?? null,
      recordedData,
    };
    const itemBytes = utf8ByteLength(item) + (items.length > 0 ? 1 : 0);
    if (items.length > 0 && usedBytes + itemBytes > MAX_REPLAY_WINDOW_BYTES) {
      truncatedByByteBudget = true;
      break;
    }
    items.push(item);
    usedBytes += itemBytes;
  }

  const hasPrevious = cursor > 0;
  const previousCursor = hasPrevious ? Math.max(0, cursor - windowSize) : null;
  const hasNext = cursor + items.length < steps.length;
  const nextCursor = hasNext ? cursor + items.length : null;

  return {
    ok: true,
    window: {
      totalSteps: steps.length,
      totalFloors: floors.length,
      cursor,
      windowSize,
      returned: items.length,
      truncatedByByteBudget,
      maxWindowBytes: MAX_REPLAY_WINDOW_BYTES,
      hasPrevious,
      previousCursor,
      hasNext,
      nextCursor,
      navigation: {
        previousRequest: hasPrevious
          ? {
            seriesId: summary.seriesId,
            round: summary.round,
            phase: summary.phase,
            seed: summary.seed,
            cursor: previousCursor,
            windowSize,
          }
          : null,
        nextRequest: hasNext
          ? {
            seriesId: summary.seriesId,
            round: summary.round,
            phase: summary.phase,
            seed: summary.seed,
            cursor: nextCursor,
            windowSize,
          }
          : null,
      },
      recordedFields: [
        "route",
        "room_decisions",
        "floor_before_after_hp_gold",
        "combat_opening_hand",
        "early_turn_enemy_snapshots",
        "ordered_actions_and_targets",
        "enemy_phase_hp_block",
        "revealed_reward_offers_and_selections",
      ],
      items,
    },
  };
}

export async function executeRoundReplay({
  replica,
  options = {},
  replayAvailability,
  inspect,
  signal = null,
  now = () => Date.now(),
}) {
  const validated = validateRoundReplayParams(options);
  if (!validated.ok) return validated;
  const { seriesId, round, seed, phase, cursor, windowSize, timeoutMs } = validated.params;

  const experiments = Array.isArray(replica?.experiments) ? replica.experiments : [];
  const devEntries = experiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (devEntries.length === 0) {
    return {
      ok: false,
      error: {
        code: "SERIES_NOT_FOUND",
        message: `Experiment series '${seriesId}' was not found in the observed replica.`,
      },
    };
  }

  const entry = devEntries.find(
    (candidate) => candidate.manifest.phase === phase && candidate.manifest.round === round,
  ) ?? null;
  if (!entry) {
    return {
      ok: false,
      error: {
        code: "ROUND_NOT_FOUND",
        message: `Development ${phase} round ${round} was not found in series '${seriesId}'.`,
        details: { seriesId, round, phase },
      },
    };
  }

  const { manifest, results = [] } = entry;
  const result = results.find((r) => manifest.start_seed + r.chunk_index === seed) ?? null;
  if (!result) {
    return {
      ok: false,
      error: {
        code: "SEED_NOT_FOUND",
        message: `Seed ${seed} was not found in ${phase} round ${round} of series '${seriesId}'.`,
        details: {
          seriesId,
          round,
          phase,
          seed,
          startSeed: manifest.start_seed ?? null,
          chunkCount: manifest.chunk_count ?? null,
          observedResults: results.length,
        },
      },
    };
  }

  const summary = buildSeedSummary(manifest, result, seed);
  const inWindow = Boolean(replayAvailability?.(result.digest));
  const startedAt = now();
  const offlineFromPeers = (replica?.connected ?? 0) === 0;

  if (!inWindow) {
    return {
      ok: true,
      report: {
        ...summary,
        inRetentionWindow: false,
        evidenceStatus: "outside_retention",
        evidenceReason: "Recording digest is outside the browser's retained replay window. Run summary remains available.",
        offlinePlayback: {
          offlineFromPeers,
          usableOfflineWithPinnedAssets: false,
          reason: "Recording is outside the retained replay window.",
        },
        elapsedMs: Math.max(0, now() - startedAt),
        window: null,
        caveats: {
          recordingScope: REPLAY_RECORDING_SCOPE_CAVEAT,
        },
      },
    };
  }

  const opController = new AbortController();
  let timedOut = false;
  const onExternalAbort = () => {
    opController.abort(signal?.reason ?? new Error("Session closed."));
  };
  if (signal?.aborted) {
    onExternalAbort();
  } else {
    signal?.addEventListener("abort", onExternalAbort, { once: true });
  }
  const timer = setTimeout(() => {
    timedOut = true;
    opController.abort(new Error(`Seed replay timed out after ${timeoutMs}ms.`));
  }, timeoutMs);
  timer.unref?.();

  let trace = null;
  let failure = null;
  try {
    trace = await inspect(manifest.id, result.chunk_index, seed, {
      mode: "playback",
      kind: "replay",
      signal: opController.signal,
      startTimeoutMs: timeoutMs,
    });
  } catch (error) {
    if (signal?.aborted) throw error;
    failure = classifyReplayFailure(error, {
      inWindow: Boolean(replayAvailability?.(result.digest)),
      timedOut: timedOut || opController.signal.aborted,
      externalAborted: Boolean(signal?.aborted),
    });
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener("abort", onExternalAbort);
  }

  const elapsedMs = Math.max(0, now() - startedAt);
  if (failure) {
    return {
      ok: true,
      report: {
        ...summary,
        inRetentionWindow: failure.seedStatus !== "outside_retention",
        evidenceStatus: failure.seedStatus,
        evidenceReason: failure.reason,
        offlinePlayback: {
          offlineFromPeers,
          usableOfflineWithPinnedAssets: false,
          reason: failure.seedStatus === "asset_unavailable"
            ? failure.reason
            : (offlineFromPeers
              ? "Recording could not be loaded from local cache while offline."
              : failure.reason),
        },
        elapsedMs,
        window: null,
        caveats: {
          recordingScope: REPLAY_RECORDING_SCOPE_CAVEAT,
        },
      },
    };
  }

  const projected = projectReplayWindow(trace, { cursor, windowSize, summary });
  trace = null;
  if (!projected.ok) return projected;

  return {
    ok: true,
    report: {
      ...summary,
      inRetentionWindow: true,
      evidenceStatus: "available",
      evidenceReason: null,
      offlinePlayback: {
        offlineFromPeers,
        usableOfflineWithPinnedAssets: true,
        reason: offlineFromPeers
          ? "Reconstructed from retained local cache with pinned playback assets while offline from peers."
          : "Reconstructed with pinned playback assets.",
      },
      elapsedMs,
      window: projected.window,
      caveats: {
        recordingScope: REPLAY_RECORDING_SCOPE_CAVEAT,
      },
    },
  };
}

export function validateRoundsAnalyzeParams(options = {}) {
  const seriesId = typeof options.seriesId === "string" ? options.seriesId.trim() : "";
  if (!seriesId || seriesId.length > 128) {
    return { ok: false, error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string (at most 128 characters)." } };
  }
  if (!isPositiveInt(options.baselineRound) || !isPositiveInt(options.comparisonRound)) {
    return { ok: false, error: { code: "BAD_ARGS", message: "baselineRound and comparisonRound must be positive integers." } };
  }
  if (options.baselineRound === options.comparisonRound) {
    return {
      ok: false,
      error: {
        code: "INVALID_COMPARISON",
        message: `Baseline round (${options.baselineRound}) and comparison round (${options.comparisonRound}) must be different.`,
      },
    };
  }
  const character = options.character === undefined || options.character === null
    ? "all"
    : String(options.character).trim();
  if (!VALID_REPLAY_CHARACTERS.includes(character)) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `character must be one of: ${VALID_REPLAY_CHARACTERS.join(", ")}.` },
    };
  }
  const hasExplicitLimit = options.limit !== undefined && options.limit !== null;
  const limit = hasExplicitLimit ? options.limit : DEFAULT_ANALYZE_LIMIT;
  if (!Number.isInteger(limit) || limit < 1 || limit > MAX_ANALYZE_LIMIT) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `limit must be an integer between 1 and ${MAX_ANALYZE_LIMIT}.` },
    };
  }
  let seeds = null;
  if (options.seeds !== undefined && options.seeds !== null) {
    if (!Array.isArray(options.seeds) || options.seeds.length === 0) {
      return { ok: false, error: { code: "BAD_ARGS", message: "seeds must be a non-empty array of non-negative integers." } };
    }
    if (options.seeds.length > MAX_ANALYZE_SEEDS) {
      return {
        ok: false,
        error: { code: "BAD_ARGS", message: `At most ${MAX_ANALYZE_SEEDS} exact seeds may be requested at once.` },
      };
    }
    const deduped = [];
    const seen = new Set();
    for (const s of options.seeds) {
      if (!isNonNegativeSafeInt(s)) {
        return { ok: false, error: { code: "BAD_ARGS", message: "Every seed in seeds must be a non-negative integer." } };
      }
      if (!seen.has(s)) {
        seen.add(s);
        deduped.push(s);
      }
    }
    seeds = deduped;
  }
  const exampleLimit = options.exampleLimit === undefined || options.exampleLimit === null
    ? DEFAULT_ANALYZE_EXAMPLE_LIMIT
    : options.exampleLimit;
  if (!Number.isInteger(exampleLimit) || exampleLimit < 1 || exampleLimit > MAX_ANALYZE_EXAMPLE_LIMIT) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `exampleLimit must be an integer between 1 and ${MAX_ANALYZE_EXAMPLE_LIMIT}.` },
    };
  }
  const findingLimit = options.findingLimit === undefined || options.findingLimit === null
    ? DEFAULT_ANALYZE_FINDING_LIMIT
    : options.findingLimit;
  if (!Number.isInteger(findingLimit) || findingLimit < 1 || findingLimit > MAX_ANALYZE_FINDING_LIMIT) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `findingLimit must be an integer between 1 and ${MAX_ANALYZE_FINDING_LIMIT}.` },
    };
  }
  const findingOffset = options.findingOffset === undefined || options.findingOffset === null
    ? 0
    : options.findingOffset;
  if (!Number.isInteger(findingOffset) || findingOffset < 0) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "findingOffset must be a non-negative integer." },
    };
  }
  const opportunityLimit = options.opportunityLimit === undefined || options.opportunityLimit === null
    ? DEFAULT_ANALYZE_OPPORTUNITY_LIMIT
    : options.opportunityLimit;
  if (!Number.isInteger(opportunityLimit) || opportunityLimit < 1 || opportunityLimit > MAX_ANALYZE_OPPORTUNITY_LIMIT) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `opportunityLimit must be an integer between 1 and ${MAX_ANALYZE_OPPORTUNITY_LIMIT}.`,
      },
    };
  }
  const opportunityOffset = options.opportunityOffset === undefined || options.opportunityOffset === null
    ? 0
    : options.opportunityOffset;
  if (!Number.isInteger(opportunityOffset) || opportunityOffset < 0) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "opportunityOffset must be a non-negative integer." },
    };
  }
  const timeoutMs = options.timeoutMs === undefined || options.timeoutMs === null
    ? DEFAULT_ANALYZE_TIMEOUT_MS
    : options.timeoutMs;
  if (!Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > MAX_ANALYZE_TIMEOUT_MS) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `timeoutMs must be an integer between 1 and ${MAX_ANALYZE_TIMEOUT_MS}.` },
    };
  }
  return {
    ok: true,
    params: {
      seriesId,
      baselineRound: options.baselineRound,
      comparisonRound: options.comparisonRound,
      character,
      limit,
      hasExplicitLimit,
      seeds,
      exampleLimit,
      findingLimit,
      findingOffset,
      opportunityLimit,
      opportunityOffset,
      timeoutMs,
    },
  };
}

export async function executeRoundsAnalyze({
  replica,
  options = {},
  replayAvailability,
  inspect,
  signal = null,
  now = () => Date.now(),
}) {
  const validated = validateRoundsAnalyzeParams(options);
  if (!validated.ok) return validated;
  const {
    seriesId,
    baselineRound,
    comparisonRound,
    character,
    limit,
    hasExplicitLimit,
    seeds,
    exampleLimit,
    findingLimit,
    findingOffset,
    opportunityLimit,
    opportunityOffset,
    timeoutMs,
  } = validated.params;

  // Reuse buildRoundsCompareReport to enforce compatibility and preserve the exact full aggregate comparison.
  const compareResult = buildRoundsCompareReport(replica, { seriesId, baselineRound, comparisonRound });
  if (!compareResult.ok) return compareResult;

  const experiments = Array.isArray(replica?.experiments) ? replica.experiments : [];
  const group = groupSeries(experiments).find((entry) => entry.id === seriesId);
  const baseEval = group.rounds.find((r) => r.round === baselineRound).evaluation;
  const compEval = group.rounds.find((r) => r.round === comparisonRound).evaluation;
  const allPairs = pairEvaluations(baseEval, compEval);

  const characterCandidates = character === "all"
    ? allPairs
    : allPairs.filter((pair) => pair.character === character);

  let selectedPairs;
  let selectionMode;
  if (seeds !== null) {
    selectionMode = "exact_seeds";
    const bySeed = new Map(characterCandidates.map((pair) => [pair.seed, pair]));
    const missingSeeds = seeds.filter((s) => !bySeed.has(s));
    if (missingSeeds.length > 0) {
      return {
        ok: false,
        error: {
          code: "SEED_NOT_FOUND",
          message: `Requested seed(s) ${missingSeeds.join(", ")} are not in the candidate population (character='${character}') for series '${seriesId}' R${baselineRound} vs R${comparisonRound}.`,
          details: { seriesId, baselineRound, comparisonRound, character, missingSeeds },
        },
      };
    }
    const matched = seeds.map((s) => bySeed.get(s));
    selectedPairs = hasExplicitLimit ? matched.slice(0, limit) : matched;
  } else {
    selectionMode = "largest_abs_floor_delta";
    selectedPairs = [...characterCandidates]
      .sort((a, b) => Math.abs(b.delta) - Math.abs(a.delta) || a.seed - b.seed)
      .slice(0, limit);
  }

  const startedAt = now();
  const deadline = startedAt + timeoutMs;
  const opController = new AbortController();
  let timedOut = false;
  const onExternalAbort = () => {
    opController.abort(signal?.reason ?? new Error("Session closed."));
  };
  if (signal?.aborted) {
    onExternalAbort();
  } else {
    signal?.addEventListener("abort", onExternalAbort, { once: true });
  }
  const timer = setTimeout(() => {
    timedOut = true;
    opController.abort(new Error(`Paired replay analysis timed out after ${timeoutMs}ms.`));
  }, timeoutMs);
  timer.unref?.();

  const collector = behaviorPatterns();
  const opportunityGroups = new Map();
  const selectedSeedReports = [];

  let inWindowEligiblePairs = 0;
  let verifiedRecordings = 0;
  let verifiedRecordingPairs = 0;
  let analyzedPairs = 0;
  const outsideRetentionSeeds = [];
  const unavailableSeeds = [];
  const invalidOrFailedSeeds = [];
  const assetUnavailableSeeds = [];
  const timedOutSeeds = [];
  const unattemptedSeeds = [];
  let assetUnavailableReason = null;

  const isCapped = (run) => Boolean(run.result?.summary?.truncated);

  try {
    for (let i = 0; i < selectedPairs.length; i++) {
      const pair = selectedPairs[i];
      const baseEligible = Boolean(replayAvailability?.(pair.baseline.result.digest));
      const compEligible = Boolean(replayAvailability?.(pair.comparison.result.digest));
      const pairEligible = baseEligible && compEligible;
      if (pairEligible) inWindowEligiblePairs += 1;

      const baseRow = {
        seed: pair.seed,
        character: pair.character,
        baselineFloors: pair.baseline.floors,
        comparisonFloors: pair.comparison.floors,
        delta: pair.delta,
        baselineCapped: isCapped(pair.baseline),
        comparisonCapped: isCapped(pair.comparison),
        baselineDigest: pair.baseline.result.digest,
        comparisonDigest: pair.comparison.result.digest,
        baselineEligible: baseEligible,
        comparisonEligible: compEligible,
      };

      if (opController.signal.aborted || now() >= deadline) {
        if (!signal?.aborted) timedOut = true;
        unattemptedSeeds.push(pair.seed);
        selectedSeedReports.push({
          ...baseRow,
          status: "unattempted",
          reason: signal?.aborted ? "Session closed." : "Skipped after analysis deadline.",
        });
        continue;
      }

      if (!pairEligible) {
        outsideRetentionSeeds.push(pair.seed);
        selectedSeedReports.push({
          ...baseRow,
          status: "outside_retention",
          reason: "One or both recordings are outside the browser's retained replay window.",
        });
        continue;
      }

      let traces = [];
      let pairFailure = null;
      for (const sideRun of [pair.baseline, pair.comparison]) {
        const remaining = deadline - now();
        if (opController.signal.aborted || remaining <= 0) {
          if (!signal?.aborted) timedOut = true;
          pairFailure = {
            status: signal?.aborted ? "unattempted" : "timed_out",
            reason: signal?.aborted ? "Session closed." : `Analysis timed out after ${timeoutMs}ms.`,
          };
          break;
        }
        try {
          const trace = await inspect(sideRun.manifest.id, sideRun.result.chunk_index, sideRun.seed, {
            mode: "playback",
            kind: "analysis",
            signal: opController.signal,
            startTimeoutMs: Math.max(1, Math.min(remaining, ANALYZE_BLOB_START_TIMEOUT_MS)),
          });
          verifiedRecordings += 1;
          traces.push(trace);
        } catch (error) {
          if (signal?.aborted) {
            pairFailure = { status: "unattempted", reason: "Session closed." };
            break;
          }
          const stillInWindow = Boolean(replayAvailability?.(pair.baseline.result.digest)) &&
            Boolean(replayAvailability?.(pair.comparison.result.digest));
          pairFailure = classifyReplayFailure(error, {
            inWindow: stillInWindow,
            timedOut: timedOut || opController.signal.aborted,
            externalAborted: Boolean(signal?.aborted),
          });
          break;
        }
      }

      if (signal?.aborted) {
        throw new Error("Session closed.");
      }

      if (pairFailure) {
        if (pairFailure.status === "outside_retention") outsideRetentionSeeds.push(pair.seed);
        else if (pairFailure.status === "unavailable") unavailableSeeds.push(pair.seed);
        else if (pairFailure.status === "asset_unavailable") {
          assetUnavailableSeeds.push(pair.seed);
          assetUnavailableReason ??= pairFailure.reason;
        } else if (pairFailure.status === "timed_out") {
          timedOut = true;
          timedOutSeeds.push(pair.seed);
        } else if (pairFailure.status === "unattempted") {
          unattemptedSeeds.push(pair.seed);
        } else {
          invalidOrFailedSeeds.push(pair.seed);
        }
        selectedSeedReports.push({
          ...baseRow,
          status: pairFailure.status,
          reason: pairFailure.reason,
        });
        traces = [];
        continue;
      }

      verifiedRecordingPairs += 1;
      // Extract observations and per-run cursors, then discard full traces immediately.
      const playbacks = traces.map(({ floors }) => ({ floors, steps: replaySteps(floors) }));
      const { timeline } = alignReplays(...playbacks);
      const rawObservations = pairObservations(pair, traces);
      const enrichedObservations = rawObservations.map((obs) => {
        const beat = timeline[obs.position];
        const baselineCursor = beat?.steps?.[0] ?? beat?.positions?.[0] ?? 0;
        const comparisonCursor = beat?.steps?.[1] ?? beat?.positions?.[1] ?? 0;
        return { ...obs, baselineCursor, comparisonCursor };
      });
      traces = [];

      collector.add(enrichedObservations);
      for (const obs of enrichedObservations) {
        const key = JSON.stringify([obs.category, obs.context, obs.opportunity]);
        let groupEntry = opportunityGroups.get(key);
        if (!groupEntry) {
          groupEntry = {
            category: obs.category,
            context: obs.context,
            opportunity: obs.opportunity,
            eligible: 0,
            changed: 0,
            unchanged: 0,
            affectedSeeds: new Set(),
          };
          opportunityGroups.set(key, groupEntry);
        }
        groupEntry.eligible += 1;
        if (obs.pattern) {
          groupEntry.changed += 1;
          groupEntry.affectedSeeds.add(obs.seed);
        } else {
          groupEntry.unchanged += 1;
        }
      }

      analyzedPairs += 1;
      selectedSeedReports.push({
        ...baseRow,
        status: "analyzed",
        reason: null,
        observationsCount: enrichedObservations.length,
        changedObservationsCount: enrichedObservations.filter((obs) => Boolean(obs.pattern)).length,
      });

      // Yield between pairs so timeout/close signals can interrupt promptly.
      if (i + 1 < selectedPairs.length && !opController.signal.aborted) {
        await new Promise((resolve) => setTimeout(resolve, 0));
      }
    }
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener("abort", onExternalAbort);
  }

  const allFindings = collector.findings().map((finding) => {
    const capped = finding.examples.slice(0, exampleLimit).map((ex) => ({
      seed: ex.seed,
      character: ex.character,
      act: ex.act,
      floor: ex.floor,
      visits: ex.visits,
      values: ex.values,
      pairedPosition: ex.position,
      baselineCursor: ex.baselineCursor,
      comparisonCursor: ex.comparisonCursor,
      replayRefs: {
        baseline: {
          seriesId,
          round: baselineRound,
          phase: "eval",
          seed: ex.seed,
          cursor: ex.baselineCursor,
        },
        comparison: {
          seriesId,
          round: comparisonRound,
          phase: "eval",
          seed: ex.seed,
          cursor: ex.comparisonCursor,
        },
      },
    }));
    return {
      id: finding.id,
      category: finding.category,
      context: finding.context,
      opportunity: finding.opportunity,
      pattern: finding.pattern,
      occurrences: finding.examples.length,
      affectedSeeds: finding.affected,
      eligibleOpportunities: finding.eligible,
      examplesReturned: capped.length,
      examplesTruncated: finding.examples.length > capped.length,
      examplesTruncatedByByteBudget: false,
      examples: capped,
    };
  });

  const allOpportunities = [...opportunityGroups.values()]
    .map(({ affectedSeeds: seedSet, ...rest }) => ({
      ...rest,
      affectedSeeds: seedSet.size,
    }))
    .sort((a, b) =>
      b.changed - a.changed ||
      b.eligible - a.eligible ||
      a.category.localeCompare(b.category) ||
      a.context.localeCompare(b.context) ||
      a.opportunity.localeCompare(b.opportunity));

  const offlineFromPeers = (replica?.connected ?? 0) === 0;
  const elapsedMs = Math.max(0, now() - startedAt);

  const baseReport = {
    // Preserve the full existing aggregate comparison from rounds compare untouched.
    ...compareResult.report,
    selection: {
      mode: selectionMode,
      candidatePopulationCount: allPairs.length,
      characterFilter: character,
      characterCandidateCount: characterCandidates.length,
      requestedSeeds: seeds,
      limit,
      exampleLimit,
      findingLimit,
      findingOffset,
      opportunityLimit,
      opportunityOffset,
      timeoutMs,
      selectedCount: selectedPairs.length,
      selectedSeeds: selectedPairs.map((pair) => pair.seed),
      filtersApplyOnlyToReplayAnalysis: true,
      noSilentSeedSubstitution: true,
    },
    replayCoverage: {
      requestedPairs: selectedPairs.length,
      inWindowEligiblePairs,
      verifiedRecordings,
      verifiedRecordingPairs,
      analyzedPairs,
      outsideRetention: {
        count: outsideRetentionSeeds.length,
        seeds: outsideRetentionSeeds,
      },
      unavailable: {
        count: unavailableSeeds.length,
        seeds: unavailableSeeds,
      },
      invalidOrFailedReconstruction: {
        count: invalidOrFailedSeeds.length,
        seeds: invalidOrFailedSeeds,
      },
      assetUnavailable: {
        count: assetUnavailableSeeds.length,
        seeds: assetUnavailableSeeds,
      },
      timedOut: {
        count: timedOutSeeds.length,
        seeds: timedOutSeeds,
      },
      unattempted: {
        count: unattemptedSeeds.length,
        seeds: unattemptedSeeds,
      },
      deadlineExceeded: timedOut,
      elapsedMs,
      retriable: unavailableSeeds.length > 0 || timedOutSeeds.length > 0 || unattemptedSeeds.length > 0,
    },
    offlinePlayback: {
      offlineFromPeers,
      usableOfflineWithPinnedAssets: assetUnavailableSeeds.length === 0 && (analyzedPairs > 0 || !offlineFromPeers),
      reason: assetUnavailableReason
        ?? (offlineFromPeers
          ? (analyzedPairs > 0
            ? "Retained cached recordings reconstructed offline with pinned playback assets."
            : "No peers connected; only locally cached recordings with pinned playback assets can be analyzed offline.")
          : "Pinned playback assets available."),
    },
    selectedPairDetails: selectedSeedReports,
    opportunities: [],
    findings: [],
    opportunitiesPagination: {
      total: allOpportunities.length,
      offset: opportunityOffset,
      limit: opportunityLimit,
      returned: 0,
      truncated: false,
      truncatedByByteBudget: false,
      hasMore: false,
      nextOffset: null,
    },
    findingsPagination: {
      total: allFindings.length,
      offset: findingOffset,
      limit: findingLimit,
      returned: 0,
      truncated: false,
      truncatedByByteBudget: false,
      hasMore: false,
      nextOffset: null,
      totalExamplesReturned: 0,
    },
    responseBounds: {
      maxReportBytes: MAX_REPLAY_REPORT_BYTES,
      findingsTotal: allFindings.length,
      findingsReturned: 0,
      opportunitiesTotal: allOpportunities.length,
      opportunitiesReturned: 0,
      truncatedByByteBudget: false,
    },
    caveats: {
      descriptiveEvidence: PAIRED_DESCRIPTIVE_EVIDENCE_CAVEAT,
      recordingScope: REPLAY_RECORDING_SCOPE_CAVEAT,
    },
  };

  // Enforce deterministic byte budget across opportunities, findings, and examples
  // while keeping the aggregate comparison, selected seeds, and coverage intact.
  const baseBytes = utf8ByteLength(baseReport);
  const availableBytes = Math.max(0, MAX_REPLAY_REPORT_BYTES - baseBytes - 1024);
  const oppSlice = allOpportunities.slice(opportunityOffset, opportunityOffset + opportunityLimit);
  const oppBudget = Math.floor(availableBytes * 0.35);
  const boundedOpportunities = [];
  let oppUsedBytes = 0;
  let opportunitiesTruncatedByByteBudget = false;
  for (const opp of oppSlice) {
    const rowBytes = utf8ByteLength(opp) + (boundedOpportunities.length > 0 ? 1 : 0);
    if (oppUsedBytes + rowBytes > oppBudget) {
      opportunitiesTruncatedByByteBudget = true;
      break;
    }
    boundedOpportunities.push(opp);
    oppUsedBytes += rowBytes;
  }

  const findingSlice = allFindings.slice(findingOffset, findingOffset + findingLimit);
  const findingsBudget = Math.max(0, availableBytes - oppUsedBytes);
  const boundedFindings = [];
  let findingsUsedBytes = 0;
  let findingsTruncatedByByteBudget = false;
  let anyExamplesTruncatedByByteBudget = false;
  let totalExamplesReturned = 0;

  for (const finding of findingSlice) {
    const sep = boundedFindings.length > 0 ? 1 : 0;
    const fullBytes = utf8ByteLength(finding) + sep;
    if (findingsUsedBytes + fullBytes <= findingsBudget) {
      boundedFindings.push(finding);
      findingsUsedBytes += fullBytes;
      totalExamplesReturned += finding.examples.length;
      continue;
    }
    // Try fitting this finding with fewer examples (down to 0) while preserving exact counts/denominators.
    const emptyFinding = {
      ...finding,
      examplesReturned: 0,
      examplesTruncated: finding.occurrences > 0,
      examplesTruncatedByByteBudget: finding.examples.length > 0,
      examples: [],
    };
    const emptyBytes = utf8ByteLength(emptyFinding) + sep;
    if (findingsUsedBytes + emptyBytes > findingsBudget) {
      findingsTruncatedByByteBudget = true;
      break;
    }
    const keptExamples = [];
    let currentBytes = emptyBytes;
    for (const ex of finding.examples) {
      const exBytes = utf8ByteLength(ex) + (keptExamples.length > 0 ? 1 : 0);
      if (findingsUsedBytes + currentBytes + exBytes > findingsBudget) break;
      keptExamples.push(ex);
      currentBytes += exBytes;
    }
    const trimmedFinding = {
      ...finding,
      examplesReturned: keptExamples.length,
      examplesTruncated: finding.occurrences > keptExamples.length,
      examplesTruncatedByByteBudget: keptExamples.length < finding.examples.length,
      examples: keptExamples,
    };
    const trimmedBytes = utf8ByteLength(trimmedFinding) + sep;
    if (findingsUsedBytes + trimmedBytes > findingsBudget) {
      findingsTruncatedByByteBudget = true;
      break;
    }
    if (trimmedFinding.examplesTruncatedByByteBudget) {
      anyExamplesTruncatedByByteBudget = true;
    }
    boundedFindings.push(trimmedFinding);
    findingsUsedBytes += trimmedBytes;
    totalExamplesReturned += keptExamples.length;
    if (trimmedFinding.examplesTruncatedByByteBudget) {
      // Budget is exhausted; stop before later findings.
      if (boundedFindings.length < findingSlice.length) {
        findingsTruncatedByByteBudget = true;
      }
      break;
    }
  }

  const oppHasMore = opportunityOffset + boundedOpportunities.length < allOpportunities.length;
  const findingsHasMore = findingOffset + boundedFindings.length < allFindings.length;
  const truncatedByByteBudget =
    opportunitiesTruncatedByByteBudget || findingsTruncatedByByteBudget || anyExamplesTruncatedByByteBudget;

  baseReport.opportunities = boundedOpportunities;
  baseReport.findings = boundedFindings;
  baseReport.opportunitiesPagination = {
    total: allOpportunities.length,
    offset: opportunityOffset,
    limit: opportunityLimit,
    returned: boundedOpportunities.length,
    truncated: oppHasMore || opportunityOffset > 0,
    truncatedByByteBudget: opportunitiesTruncatedByByteBudget,
    hasMore: oppHasMore,
    nextOffset: oppHasMore ? opportunityOffset + boundedOpportunities.length : null,
  };
  baseReport.findingsPagination = {
    total: allFindings.length,
    offset: findingOffset,
    limit: findingLimit,
    returned: boundedFindings.length,
    truncated: findingsHasMore || findingOffset > 0 || anyExamplesTruncatedByByteBudget,
    truncatedByByteBudget: findingsTruncatedByByteBudget || anyExamplesTruncatedByByteBudget,
    hasMore: findingsHasMore,
    nextOffset: findingsHasMore ? findingOffset + boundedFindings.length : null,
    totalExamplesReturned,
  };
  baseReport.responseBounds = {
    maxReportBytes: MAX_REPLAY_REPORT_BYTES,
    findingsTotal: allFindings.length,
    findingsReturned: boundedFindings.length,
    opportunitiesTotal: allOpportunities.length,
    opportunitiesReturned: boundedOpportunities.length,
    truncatedByByteBudget,
  };

  return {
    ok: true,
    report: baseReport,
  };
}
