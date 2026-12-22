import { campaignCharacters } from "../../web/protocol.mjs";
import { campaignCharacter, formatCatalogKey } from "./entity_meta.js";
import { cardResearch, trainingBehavior, trainingMetrics } from "./training_behavior.js";
import { compareWindows } from "./trends.js";

export const MAX_BEHAVIOR_ROUND_SPAN = 50;
export const DEFAULT_BEHAVIOR_TABLE_LIMIT = 25;
export const MAX_BEHAVIOR_TABLE_LIMIT = 100;
export const DEFAULT_BEHAVIOR_MIN_OFFERS = 1;
export const MAX_BEHAVIOR_FETCH_CONCURRENCY = 4;
export const DEFAULT_BEHAVIOR_TIMEOUT_MS = 15_000;
export const MAX_BEHAVIOR_TIMEOUT_MS = 60_000;
export const VALID_BEHAVIOR_CHARACTERS = Object.freeze(["all", ...campaignCharacters]);

export const LOSS_ATTRIBUTION_CAVEAT =
  "Loss share divides attributed run-ending encounters or events by total losses across loaded rollups with complete result coverage (capped runs are excluded). Rollups do not retain encounter attempt counts, so loss share cannot establish the probability of losing an encounter.";

const hex64 = /^[0-9a-f]{64}$/;
const rollupOnlyMetrics = new Set([
  "floors",
  "wins",
  "upgrades",
  "campfire",
  "resting",
  "elites",
  "eliteWins",
  "buys",
  "removals",
]);
const resultOnlyMetrics = new Set([
  "actII",
  "actIII",
  "combatWins",
  "combatHp",
  "deckSize",
  "claims",
  "skips",
]);

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

function isNonNegativeSafeInt(value) {
  return Number.isSafeInteger(value) && value >= 0;
}

function isIntTuple(value, length) {
  return Array.isArray(value) && value.length === length && value.every(isNonNegativeSafeInt);
}

function ratio(numerator, denominator) {
  return denominator > 0 ? numerator / denominator : null;
}

function addArrays(a, b) {
  return a.map((val, i) => val + b[i]);
}

function addCountMap(map, key, counts) {
  const existing = map.get(key) ?? Array(counts.length).fill(0);
  for (let i = 0; i < counts.length; i++) existing[i] += counts[i];
  map.set(key, existing);
}

export function validateCampaignRollup(rollup) {
  if (!isPlainObject(rollup)) {
    return { valid: false, reason: "Rollup payload must be a JSON object." };
  }
  if (rollup.version !== 1) {
    return { valid: false, reason: `Unsupported rollup version: ${String(rollup.version)}.` };
  }
  if (!isPlainObject(rollup.by_character)) {
    return { valid: false, reason: "Rollup is missing a valid by_character map." };
  }
  for (const [charKey, row] of Object.entries(rollup.by_character)) {
    if (!campaignCharacters.includes(charKey)) {
      return { valid: false, reason: `Unknown character bucket '${charKey}' in rollup.` };
    }
    if (!isPlainObject(row)) {
      return { valid: false, reason: `Character bucket '${charKey}' must be an object.` };
    }
    if (!isNonNegativeSafeInt(row.runs) || !isNonNegativeSafeInt(row.wins) || !isNonNegativeSafeInt(row.floors)) {
      return { valid: false, reason: `Character bucket '${charKey}' has invalid run/win/floor counts.` };
    }
    if (!isIntTuple(row.campfire, 2) || !isIntTuple(row.elites, 2) || !isIntTuple(row.shops, 2)) {
      return { valid: false, reason: `Character bucket '${charKey}' has invalid campfire/elites/shops tuples.` };
    }
    if (!isPlainObject(row.cards)) {
      return { valid: false, reason: `Character bucket '${charKey}' has invalid cards map.` };
    }
    for (const [cardKey, tuple] of Object.entries(row.cards)) {
      if (!cardKey || !isIntTuple(tuple, 5)) {
        return { valid: false, reason: `Character bucket '${charKey}' has invalid card counts for '${cardKey}'.` };
      }
    }
    if (!isPlainObject(row.relics)) {
      return { valid: false, reason: `Character bucket '${charKey}' has invalid relics map.` };
    }
    for (const [relicKey, tuple] of Object.entries(row.relics)) {
      if (!relicKey || !isIntTuple(tuple, 3)) {
        return { valid: false, reason: `Character bucket '${charKey}' has invalid relic counts for '${relicKey}'.` };
      }
    }
    if (!isPlainObject(row.killed_by)) {
      return { valid: false, reason: `Character bucket '${charKey}' has invalid killed_by map.` };
    }
    for (const [encKey, count] of Object.entries(row.killed_by)) {
      if (!encKey || !isNonNegativeSafeInt(count)) {
        return { valid: false, reason: `Character bucket '${charKey}' has invalid killed_by count for '${encKey}'.` };
      }
    }
  }
  return { valid: true };
}

export function manifestCharacters(manifest) {
  if (!manifest) return [];
  if (manifest.character && manifest.character !== "all") {
    return campaignCharacters.includes(manifest.character) ? [manifest.character] : [];
  }
  const limit = Math.min(manifest.chunk_count ?? 0, campaignCharacters.length);
  const chars = new Set();
  for (let i = 0; i < limit; i++) {
    const c = campaignCharacter(manifest.character, (manifest.start_seed ?? 0) + i);
    if (campaignCharacters.includes(c)) chars.add(c);
  }
  return campaignCharacters.filter((c) => chars.has(c));
}

export function validateBehaviorParams(options = {}) {
  const seriesId = typeof options.seriesId === "string" ? options.seriesId.trim() : "";
  if (!seriesId || seriesId.length > 128) {
    return { ok: false, error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string (at most 128 characters)." } };
  }
  const character = options.character === undefined || options.character === null ? "all" : String(options.character).trim();
  if (!VALID_BEHAVIOR_CHARACTERS.includes(character)) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `character must be one of: ${VALID_BEHAVIOR_CHARACTERS.join(", ")}.`,
      },
    };
  }
  let fromRound = null;
  if (options.fromRound !== undefined && options.fromRound !== null) {
    if (!Number.isInteger(options.fromRound) || options.fromRound < 1) {
      return { ok: false, error: { code: "BAD_ARGS", message: "fromRound must be a positive integer." } };
    }
    fromRound = options.fromRound;
  }
  let toRound = null;
  if (options.toRound !== undefined && options.toRound !== null) {
    if (!Number.isInteger(options.toRound) || options.toRound < 1) {
      return { ok: false, error: { code: "BAD_ARGS", message: "toRound must be a positive integer." } };
    }
    toRound = options.toRound;
  }
  if (fromRound !== null && toRound !== null) {
    if (fromRound > toRound) {
      return { ok: false, error: { code: "BAD_ARGS", message: `fromRound (${fromRound}) cannot exceed toRound (${toRound}).` } };
    }
    const span = toRound - fromRound + 1;
    if (span > MAX_BEHAVIOR_ROUND_SPAN) {
      return {
        ok: false,
        error: {
          code: "RANGE_TOO_LARGE",
          message: `Requested round range (${fromRound}..${toRound}, ${span} rounds) exceeds maximum span of ${MAX_BEHAVIOR_ROUND_SPAN} rounds. Narrow --from-round/--to-round or paginate in chunks of at most ${MAX_BEHAVIOR_ROUND_SPAN} rounds.`,
          details: {
            requestedSpan: span,
            maxRoundSpan: MAX_BEHAVIOR_ROUND_SPAN,
            suggestedToRound: fromRound + MAX_BEHAVIOR_ROUND_SPAN - 1,
          },
        },
      };
    }
  }
  const minOffers = options.minOffers === undefined || options.minOffers === null
    ? DEFAULT_BEHAVIOR_MIN_OFFERS
    : options.minOffers;
  if (!Number.isInteger(minOffers) || minOffers < 0) {
    return { ok: false, error: { code: "BAD_ARGS", message: "minOffers must be a non-negative integer." } };
  }
  const tableLimit = options.tableLimit === undefined || options.tableLimit === null
    ? DEFAULT_BEHAVIOR_TABLE_LIMIT
    : options.tableLimit;
  if (!Number.isInteger(tableLimit) || tableLimit < 1 || tableLimit > MAX_BEHAVIOR_TABLE_LIMIT) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `tableLimit must be an integer between 1 and ${MAX_BEHAVIOR_TABLE_LIMIT}.`,
      },
    };
  }
  const timeoutMs = options.timeoutMs === undefined || options.timeoutMs === null
    ? DEFAULT_BEHAVIOR_TIMEOUT_MS
    : options.timeoutMs;
  if (!Number.isInteger(timeoutMs) || timeoutMs < 1 || timeoutMs > MAX_BEHAVIOR_TIMEOUT_MS) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `timeoutMs must be an integer between 1 and ${MAX_BEHAVIOR_TIMEOUT_MS}.`,
      },
    };
  }
  return {
    ok: true,
    params: { seriesId, character, fromRound, toRound, minOffers, tableLimit, timeoutMs },
  };
}

export function planBehaviorScope(replica, rawOptions = {}) {
  const validated = validateBehaviorParams(rawOptions);
  if (!validated.ok) return validated;
  const params = validated.params;
  const experiments = Array.isArray(replica?.experiments) ? replica.experiments : [];
  const seriesEntries = experiments.filter((entry) => entry?.manifest?.series_id === params.seriesId);
  if (seriesEntries.length === 0) {
    return {
      ok: false,
      error: {
        code: "SERIES_NOT_FOUND",
        message: `Experiment series '${params.seriesId}' was not found in the observed replica.`,
      },
    };
  }

  const trainEntries = seriesEntries
    .filter((entry) => entry?.manifest?.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round || a.manifest.id.localeCompare(b.manifest.id));
  const trainByRound = new Map();
  for (const entry of trainEntries) {
    if (!trainByRound.has(entry.manifest.round)) {
      trainByRound.set(entry.manifest.round, entry);
    }
  }

  const representative = trainEntries.at(-1)?.manifest ?? seriesEntries[0].manifest;
  const plannedRounds = Number.isInteger(representative.rounds) && representative.rounds > 0
    ? representative.rounds
    : null;
  const observedTrainRounds = [...trainByRound.keys()].sort((a, b) => a - b);
  const maxObservedTrainRound = observedTrainRounds.at(-1) ?? 0;
  const maxKnownRound = Math.max(plannedRounds ?? 0, maxObservedTrainRound, 1);

  let fromRound = params.fromRound;
  let toRound = params.toRound;
  let autoClipped = false;
  if (fromRound === null && toRound === null) {
    toRound = maxObservedTrainRound > 0 ? maxObservedTrainRound : maxKnownRound;
    fromRound = Math.max(1, toRound - MAX_BEHAVIOR_ROUND_SPAN + 1);
    autoClipped = fromRound > 1;
  } else if (fromRound !== null && toRound === null) {
    const targetEnd = Math.max(fromRound, maxObservedTrainRound > 0 ? maxObservedTrainRound : maxKnownRound);
    toRound = Math.min(targetEnd, fromRound + MAX_BEHAVIOR_ROUND_SPAN - 1);
    autoClipped = toRound < targetEnd;
  } else if (fromRound === null && toRound !== null) {
    fromRound = Math.max(1, toRound - MAX_BEHAVIOR_ROUND_SPAN + 1);
    autoClipped = fromRound > 1;
  }

  const requestedRounds = [];
  const digestsToFetch = [];
  const seenDigests = new Set();

  for (let round = fromRound; round <= toRound; round++) {
    const entry = trainByRound.get(round) ?? null;
    const populations = entry ? manifestCharacters(entry.manifest) : [];
    const qualifiesCharacter = entry
      ? (params.character === "all" || populations.includes(params.character))
      : false;
    const rawDigest = entry?.training?.analytics_revision ?? null;
    const validDigest = typeof rawDigest === "string" && hex64.test(rawDigest) ? rawDigest : null;
    if (entry && qualifiesCharacter && validDigest && !seenDigests.has(validDigest)) {
      seenDigests.add(validDigest);
      digestsToFetch.push(validDigest);
    }
    requestedRounds.push({
      round,
      entry,
      populations,
      qualifiesCharacter,
      analyticsRevision: validDigest,
    });
  }

  return {
    ok: true,
    scope: {
      params: { ...params, fromRound, toRound },
      seriesId: params.seriesId,
      label: representative.label ?? null,
      ascension: Number.isInteger(representative.ascension) ? representative.ascension : null,
      seriesCharacter: representative.character ?? null,
      plannedRounds,
      observedTrainRounds,
      autoClipped,
      requestedRounds,
      digestsToFetch,
    },
  };
}

function computeResultCoverage(entry, character) {
  if (!entry?.manifest) {
    return {
      status: "missing",
      chunksObserved: 0,
      chunksExpected: null,
      chunkSize: null,
      completeForCharacter: false,
      counts: null,
    };
  }
  const { manifest, results = [] } = entry;
  const chunksObserved = Array.isArray(results) ? results.length : 0;
  const chunksExpected = Number.isInteger(manifest.chunk_count) ? manifest.chunk_count : 0;
  const chunkSize = Number.isInteger(manifest.chunk_size) ? manifest.chunk_size : 1;
  if (chunksObserved === 0) {
    return { status: "missing", chunksObserved, chunksExpected, chunkSize, completeForCharacter: false, counts: null };
  }
  if (chunksObserved !== chunksExpected) {
    return { status: "partial", chunksObserved, chunksExpected, chunkSize, completeForCharacter: false, counts: null };
  }
  if (character !== "all" && chunkSize !== 1) {
    return { status: "unscoped_chunk_size", chunksObserved, chunksExpected, chunkSize, completeForCharacter: false, counts: null };
  }
  const scoped = results.filter(({ chunk_index }) =>
    character === "all" || campaignCharacter(manifest.character, manifest.start_seed + chunk_index) === character);
  const fields = [
    "count", "losses", "act_ii", "act_iii", "combat_wins", "combats",
    "combat_hp", "combat_deck_size", "card_claims", "card_skips",
  ];
  const counts = {};
  for (const field of fields) {
    if (scoped.every(({ summary }) => Number.isFinite(summary?.[field]))) {
      counts[field] = scoped.reduce((sum, { summary }) => sum + summary[field], 0);
    }
  }
  return {
    status: "complete",
    chunksObserved,
    chunksExpected,
    chunkSize,
    completeForCharacter: true,
    counts,
  };
}

function formatMetricCell(pair) {
  if (!pair || !Number.isFinite(pair[0]) || !Number.isFinite(pair[1])) {
    return { status: "missing", numerator: null, denominator: null, value: null };
  }
  const [numerator, denominator] = pair;
  if (denominator === 0) {
    return { status: "zero_denominator", numerator, denominator, value: null };
  }
  return { status: "ok", numerator, denominator, value: numerator / denominator };
}

function compareCardRows(a, b) {
  const left = a.pickRate;
  const right = b.pickRate;
  if (left == null && right != null) return 1;
  if (right == null && left != null) return -1;
  return ((right ?? 0) - (left ?? 0)) || a.name.localeCompare(b.name) || a.key.localeCompare(b.key);
}

export function buildExperimentBehaviorReport(
  planScope,
  {
    rollupOutcomes = new Map(),
    fetchMeta = {},
  } = {},
) {
  const {
    params,
    seriesId,
    label,
    ascension,
    seriesCharacter,
    plannedRounds,
    observedTrainRounds,
    autoClipped,
    requestedRounds,
    digestsToFetch,
  } = planScope;
  const { character, fromRound, toRound, minOffers, tableLimit, timeoutMs } = params;

  // Build validated rollup map for shared trainingBehavior() calculations.
  const validRollups = new Map();
  let digestsLoaded = 0;
  let digestsUnavailable = 0;
  let digestsInvalid = 0;
  let digestsTimedOut = 0;
  let digestsSkipped = 0;
  const digestStatuses = {};

  for (const digest of digestsToFetch) {
    const outcome = rollupOutcomes.get(digest);
    if (!outcome) {
      digestsUnavailable += 1;
      digestStatuses[digest] = { status: "unavailable", reason: "Rollup was not retrieved." };
      continue;
    }
    if (outcome.status === "loaded") {
      const check = validateCampaignRollup(outcome.rollup);
      if (check.valid) {
        validRollups.set(digest, outcome.rollup);
        digestsLoaded += 1;
        digestStatuses[digest] = { status: "loaded", reason: null };
      } else {
        digestsInvalid += 1;
        digestStatuses[digest] = { status: "invalid", reason: check.reason };
      }
    } else if (outcome.status === "invalid") {
      digestsInvalid += 1;
      digestStatuses[digest] = { status: "invalid", reason: outcome.reason ?? "Malformed campaign rollup." };
    } else if (outcome.status === "timeout") {
      digestsTimedOut += 1;
      digestsUnavailable += 1;
      digestStatuses[digest] = { status: "unavailable", timedOut: true, reason: outcome.reason ?? "Timed out fetching rollup." };
    } else if (outcome.status === "skipped_timeout") {
      digestsSkipped += 1;
      digestsUnavailable += 1;
      digestStatuses[digest] = { status: "unavailable", skipped: true, reason: outcome.reason ?? "Skipped after operation timeout." };
    } else {
      digestsUnavailable += 1;
      digestStatuses[digest] = { status: "unavailable", reason: outcome.reason ?? "Rollup unavailable." };
    }
  }

  // Run shared trainingBehavior() on entries with valid training reports so metric formulas stay identical to UI.
  const qualifiedTrainedEntries = requestedRounds
    .filter((slot) => slot.entry && slot.qualifiesCharacter && slot.entry.training?.analytics_revision)
    .map((slot) => slot.entry);
  const sharedBehaviorById = new Map(
    trainingBehavior(qualifiedTrainedEntries, validRollups, {
      ascension,
      series: seriesId,
      character,
    }).map((row) => [row.id, row]),
  );

  const missingManifestRounds = [];
  const characterExcludedRounds = [];
  const missingTrainingReportRounds = [];
  const partialResultRounds = [];
  const missingRollupDigestRounds = [];
  const unavailableRollupRounds = [];
  const invalidRollupRounds = [];
  const loadedRollupRounds = [];
  const qualifyingRounds = [];

  // Aggregators for tables & mix (across loaded rollups in requested range).
  const cardTotals = new Map();
  const cardContributingRounds = new Map();
  const relicTotals = new Map();
  const relicContributingRounds = new Map();
  const deathTotals = new Map();
  const deathContributingRounds = new Map();
  let totalRuns = 0;
  let totalWins = 0;
  let totalFloors = 0;
  let totalRests = 0;
  let totalSmiths = 0;
  let totalEliteEntries = 0;
  let totalEliteWins = 0;
  let totalBuys = 0;
  let totalRemovals = 0;
  let totalLosses = 0;
  let completeLossDenominator = true;
  let lossDenominatorRounds = 0;

  // Fixed requested-round slots for window comparisons (preserves gaps in original window!).
  const windowRoundSlots = [];
  const offerWindowSlots = [];
  const perRoundRows = [];

  for (const slot of requestedRounds) {
    const { round, entry, populations, qualifiesCharacter, analyticsRevision } = slot;
    const roundLabel = `R${round}`;
    const resultCov = computeResultCoverage(entry, character);

    let status;
    let rollupStatus = "not_applicable";
    let rollupReason = null;

    if (!entry) {
      status = "missing_manifest";
      missingManifestRounds.push(round);
    } else if (!qualifiesCharacter) {
      status = "character_excluded";
      characterExcludedRounds.push(round);
    } else {
      qualifyingRounds.push(round);
      if (resultCov.status === "partial" || resultCov.status === "missing" || resultCov.status === "unscoped_chunk_size") {
        partialResultRounds.push(round);
      }
      if (!entry.training) {
        status = "missing_training_report";
        missingTrainingReportRounds.push(round);
      } else {
        status = "trained";
        if (!analyticsRevision) {
          rollupStatus = "missing_digest";
          rollupReason = "Signed training report does not contain a valid 64-hex analytics_revision.";
          missingRollupDigestRounds.push(round);
        } else {
          const dState = digestStatuses[analyticsRevision];
          if (dState?.status === "loaded") {
            rollupStatus = "loaded";
            loadedRollupRounds.push(round);
          } else if (dState?.status === "invalid") {
            rollupStatus = "invalid";
            rollupReason = dState.reason;
            invalidRollupRounds.push(round);
          } else {
            rollupStatus = "unavailable";
            rollupReason = dState?.reason ?? "Rollup unavailable.";
            unavailableRollupRounds.push(round);
          }
        }
      }
    }

    // Derive raw [numerator, denominator] metric pairs for this round.
    // If entry has a training report with analytics_revision, reuse shared trainingBehavior();
    // otherwise (e.g., missing training report or missing digest), still compute result-summary metrics!
    let rawMetrics = {};
    let sharedRow = entry ? sharedBehaviorById.get(entry.manifest.id) : null;
    if (sharedRow) {
      rawMetrics = { ...sharedRow.metrics };
    } else if (entry && qualifiesCharacter && resultCov.completeForCharacter && resultCov.counts) {
      const s = resultCov.counts;
      const choices = (s.card_claims ?? 0) + (s.card_skips ?? 0);
      const candidates = {
        actII: [s.act_ii, s.count],
        actIII: [s.act_iii, s.count],
        combatWins: [s.combat_wins, s.combats],
        combatHp: [s.combat_hp, s.combats],
        deckSize: [s.combat_deck_size, s.combats],
        claims: [s.card_claims, choices],
        skips: [s.card_skips, choices],
      };
      for (const [k, pair] of Object.entries(candidates)) {
        if (pair.every(Number.isFinite)) rawMetrics[k] = pair;
      }
    }

    // Aggregate loaded rollup into mix + card/relic/runEnder tables.
    const offerSlot = { label: roundLabel, round, offers: null };
    if (rollupStatus === "loaded" && analyticsRevision) {
      const rollup = validRollups.get(analyticsRevision);
      if (resultCov.completeForCharacter && Number.isFinite(resultCov.counts?.losses)) {
        totalLosses += resultCov.counts.losses;
        lossDenominatorRounds += 1;
      } else {
        completeLossDenominator = false;
      }

      const roundOffers = new Map();
      const roundCardsSeen = new Set();
      const roundRelicsSeen = new Set();
      const roundDeathsSeen = new Set();
      for (const [charKey, totals] of Object.entries(rollup.by_character)) {
        if (character !== "all" && charKey !== character) continue;
        totalRuns += totals.runs;
        totalWins += totals.wins;
        totalFloors += totals.floors;
        totalRests += totals.campfire[0];
        totalSmiths += totals.campfire[1];
        totalEliteEntries += totals.elites[0];
        totalEliteWins += totals.elites[1];
        totalBuys += totals.shops[0];
        totalRemovals += totals.shops[1];
        for (const [cardKey, tuple] of Object.entries(totals.cards)) {
          addCountMap(cardTotals, cardKey, tuple);
          roundCardsSeen.add(cardKey);
          if (tuple[0] > 0) addCountMap(roundOffers, cardKey, tuple.slice(0, 2));
        }
        for (const [relicKey, tuple] of Object.entries(totals.relics)) {
          addCountMap(relicTotals, relicKey, tuple);
          roundRelicsSeen.add(relicKey);
        }
        for (const [encKey, count] of Object.entries(totals.killed_by)) {
          deathTotals.set(encKey, (deathTotals.get(encKey) ?? 0) + count);
          if (count > 0) roundDeathsSeen.add(encKey);
        }
      }
      for (const cardKey of roundCardsSeen) {
        cardContributingRounds.set(cardKey, (cardContributingRounds.get(cardKey) ?? 0) + 1);
      }
      for (const relicKey of roundRelicsSeen) {
        relicContributingRounds.set(relicKey, (relicContributingRounds.get(relicKey) ?? 0) + 1);
      }
      for (const encKey of roundDeathsSeen) {
        deathContributingRounds.set(encKey, (deathContributingRounds.get(encKey) ?? 0) + 1);
      }
      offerSlot.offers = roundOffers;
    }

    windowRoundSlots.push({
      label: roundLabel,
      round,
      metrics: rawMetrics,
      cards: sharedRow?.cards ?? null,
    });
    offerWindowSlots.push(offerSlot);

    const formattedMetrics = {};
    for (const metricKey of Object.keys(trainingMetrics)) {
      formattedMetrics[metricKey] = formatMetricCell(rawMetrics[metricKey]);
    }

    perRoundRows.push({
      round,
      label: roundLabel,
      status,
      beyondPlanned: plannedRounds !== null ? round > plannedRounds : false,
      qualifiesCharacter,
      characterPopulations: populations,
      manifestId: entry?.manifest?.id ?? null,
      inputModelRevision: entry?.manifest?.model_revision ?? null,
      trainedModelRevision: entry?.training?.model_revision ?? null,
      analyticsRevision,
      rollupStatus,
      ...(rollupReason ? { rollupReason } : {}),
      resultCoverage: {
        status: resultCov.status,
        chunksObserved: resultCov.chunksObserved,
        chunksExpected: resultCov.chunksExpected,
        chunkSize: resultCov.chunkSize,
        completeForCharacter: resultCov.completeForCharacter,
      },
      metrics: formattedMetrics,
    });
  }

  // Per-metric coverage (distinct from fetched blob count!) + weighted early-vs-late windows.
  const metricCoverage = {};
  const windowsByMetric = {};
  const windowRoundNumbers = windowRoundSlots.length >= 2
    ? [
      windowRoundSlots.slice(0, Math.ceil(windowRoundSlots.length / 2)).map((s) => s.round),
      windowRoundSlots.slice(Math.ceil(windowRoundSlots.length / 2)).map((s) => s.round),
    ]
    : [];

  for (const [metricKey, [metricLabel, denominatorDesc, isPercent]] of Object.entries(trainingMetrics)) {
    let contributingRounds = 0;
    let zeroDenominatorRounds = 0;
    let missingRounds = 0;
    for (const row of perRoundRows) {
      const cell = row.metrics[metricKey];
      if (cell.status === "ok") contributingRounds += 1;
      else if (cell.status === "zero_denominator") zeroDenominatorRounds += 1;
      else missingRounds += 1;
    }
    const source = rollupOnlyMetrics.has(metricKey)
      ? "rollup"
      : (resultOnlyMetrics.has(metricKey) ? "results" : "rollup_and_results");
    metricCoverage[metricKey] = {
      label: metricLabel,
      denominator: denominatorDesc,
      percent: isPercent,
      source,
      contributingRounds,
      zeroDenominatorRounds,
      missingRounds,
      totalRequestedRounds: perRoundRows.length,
    };

    const rawWindows = compareWindows(windowRoundSlots, (slot) => slot.metrics[metricKey]);
    if (rawWindows.length === 2) {
      const [early, late] = rawWindows.map((w, idx) => ({
        rounds: windowRoundNumbers[idx],
        labels: w.rounds,
        contributingRounds: w.loaded,
        numerator: w.counts ? w.counts[0] : null,
        denominator: w.counts ? w.counts[1] : null,
        value: w.value,
        status: !w.counts ? "missing" : (w.counts[1] === 0 ? "zero_denominator" : "ok"),
      }));
      windowsByMetric[metricKey] = {
        early,
        late,
        delta: early.value !== null && late.value !== null ? late.value - early.value : null,
      };
    } else {
      windowsByMetric[metricKey] = null;
    }
  }

  // Card pickRateDelta using fixed requested-round window membership!
  function cardPickRateDelta(cardKey) {
    const windows = compareWindows(offerWindowSlots, ({ offers }) => {
      if (!offers) return null;
      const [offered, picked] = offers.get(cardKey) ?? [0, 0];
      return [picked, offered];
    });
    return windows.length === 2 && windows.every(({ value }) => value != null)
      ? windows[1].value - windows[0].value
      : null;
  }

  const allCards = [...cardTotals]
    .filter(([, [offered]]) => offered >= minOffers)
    .map(([key, [offered, picked, upgraded, pickedFloors, pickedWins]]) => ({
      key,
      name: formatCatalogKey(key),
      offered,
      picked,
      upgraded,
      pickedFloors,
      pickedWins,
      contributingRounds: cardContributingRounds.get(key) ?? 0,
      pickRate: ratio(picked, offered),
      avgFloors: ratio(pickedFloors, picked),
      winRate: ratio(pickedWins, picked),
      pickRateDelta: cardPickRateDelta(key),
    }))
    .sort(compareCardRows);

  const discoveries = cardResearch(allCards, windowRoundSlots, minOffers).map(({ label: catLabel, card: c }) => ({
    label: catLabel,
    key: c.key,
    name: c.name,
    offered: c.offered,
    picked: c.picked,
    upgraded: c.upgraded,
    skipped: c.skipped,
    delta: c.delta,
  }));

  const allRelics = [...relicTotals]
    .map(([key, [acquired, floors, wins]]) => ({
      key,
      name: formatCatalogKey(key),
      acquired,
      floors,
      wins,
      contributingRounds: relicContributingRounds.get(key) ?? 0,
      avgFloors: ratio(floors, acquired),
      winRate: ratio(wins, acquired),
    }))
    .sort((a, b) => b.acquired - a.acquired || a.key.localeCompare(b.key));

  const validLossDenominator = completeLossDenominator && loadedRollupRounds.length > 0;
  const allRunEnders = [...deathTotals]
    .map(([key, deaths]) => ({
      key,
      name: formatCatalogKey(key),
      deaths,
      contributingRounds: deathContributingRounds.get(key) ?? 0,
      lossDenominator: validLossDenominator ? totalLosses : null,
      lossShare: validLossDenominator ? ratio(deaths, totalLosses) : null,
    }))
    .sort((a, b) => b.deaths - a.deaths || a.key.localeCompare(b.key));

  const campfires = totalRests + totalSmiths;
  const mix = {
    runs: totalRuns,
    wins: totalWins,
    floors: totalFloors,
    rests: totalRests,
    smiths: totalSmiths,
    campfires,
    eliteEntries: totalEliteEntries,
    eliteWins: totalEliteWins,
    buys: totalBuys,
    removals: totalRemovals,
    winRate: ratio(totalWins, totalRuns),
    meanFloors: ratio(totalFloors, totalRuns),
    restRate: ratio(totalRests, campfires),
    smithRate: ratio(totalSmiths, campfires),
    eliteWinRate: ratio(totalEliteWins, totalEliteEntries),
    buysPerRun: ratio(totalBuys, totalRuns),
    removalsPerRun: ratio(totalRemovals, totalRuns),
  };

  const selectedObservedRounds = perRoundRows
    .filter((r) => r.manifestId !== null)
    .map((r) => r.round);
  const maxAvailableRound = Math.max(plannedRounds ?? 0, observedTrainRounds.at(-1) ?? 0);

  return {
    ok: true,
    report: {
      seriesId,
      label,
      ascension,
      seriesCharacter,
      character,
      filters: {
        fromRound,
        toRound,
        character,
        minOffers,
        tableLimit,
        timeoutMs,
      },
      bounds: {
        maxRoundSpan: MAX_BEHAVIOR_ROUND_SPAN,
        maxFetchConcurrency: MAX_BEHAVIOR_FETCH_CONCURRENCY,
        maxTableLimit: MAX_BEHAVIOR_TABLE_LIMIT,
        maxTimeoutMs: MAX_BEHAVIOR_TIMEOUT_MS,
        tableLimit,
        timeoutMs,
      },
      range: {
        requestedFromRound: fromRound,
        requestedToRound: toRound,
        requestedCount: perRoundRows.length,
        selectedObservedRounds,
        autoClipped,
        hasEarlierRounds: fromRound > 1,
        hasLaterRounds: maxAvailableRound > toRound,
        earlierPage: fromRound > 1
          ? {
            fromRound: Math.max(1, fromRound - MAX_BEHAVIOR_ROUND_SPAN),
            toRound: fromRound - 1,
          }
          : null,
        laterPage: maxAvailableRound > toRound
          ? {
            fromRound: toRound + 1,
            toRound: Math.min(maxAvailableRound, toRound + MAX_BEHAVIOR_ROUND_SPAN),
          }
          : null,
      },
      behaviorCoverage: {
        plannedRounds,
        observedTrainRoundsCount: observedTrainRounds.length,
        requestedRoundCount: perRoundRows.length,
        qualifyingRoundCount: qualifyingRounds.length,
        qualifyingRounds,
        loadedRollupRoundCount: loadedRollupRounds.length,
        loadedRollupRounds,
        missingManifestRounds,
        characterExcludedRounds,
        missingTrainingReportRounds,
        partialResultRounds,
        missingRollupDigestRounds,
        unavailableRollupRounds,
        invalidRollupRounds,
        lossDenominator: {
          complete: validLossDenominator,
          losses: validLossDenominator ? totalLosses : null,
          contributingRounds: lossDenominatorRounds,
          loadedRollupRounds: loadedRollupRounds.length,
        },
        rollupFetch: {
          uniqueDigestsRequested: digestsToFetch.length,
          digestsLoaded,
          digestsUnavailable,
          digestsInvalid,
          digestsTimedOut,
          digestsSkippedOnTimeout: digestsSkipped,
          timedOut: Boolean(fetchMeta.timedOut),
          concurrencyLimit: fetchMeta.concurrencyLimit ?? MAX_BEHAVIOR_FETCH_CONCURRENCY,
          elapsedMs: Number.isFinite(fetchMeta.elapsedMs) ? fetchMeta.elapsedMs : null,
          retriable: digestsUnavailable > 0,
        },
        perMetric: metricCoverage,
      },
      windowSplit: windowRoundNumbers.length === 2
        ? {
          earlyRounds: windowRoundNumbers[0],
          lateRounds: windowRoundNumbers[1],
          fixedMembership: true,
        }
        : null,
      windows: windowsByMetric,
      mix,
      rounds: perRoundRows,
      tables: {
        cards: {
          totalRows: allCards.length,
          returned: Math.min(allCards.length, tableLimit),
          truncated: allCards.length > tableLimit,
          minOffers,
          rows: allCards.slice(0, tableLimit),
        },
        relics: {
          totalRows: allRelics.length,
          returned: Math.min(allRelics.length, tableLimit),
          truncated: allRelics.length > tableLimit,
          rows: allRelics.slice(0, tableLimit),
        },
        runEnders: {
          totalRows: allRunEnders.length,
          returned: Math.min(allRunEnders.length, tableLimit),
          truncated: allRunEnders.length > tableLimit,
          losses: validLossDenominator ? totalLosses : null,
          lossDenominatorComplete: validLossDenominator,
          caveat: LOSS_ATTRIBUTION_CAVEAT,
          rows: allRunEnders.slice(0, tableLimit),
        },
      },
      cardResearch: discoveries,
      caveats: {
        trainingSelfPlayOnly: "Training behavior summarizes exploratory self-play rollups and result summaries; use `rounds compare` for held-out evaluation.",
        lossAttribution: LOSS_ATTRIBUTION_CAVEAT,
      },
    },
  };
}

export async function fetchBehaviorRollups({
  digests = [],
  loadAnalytics,
  concurrency = MAX_BEHAVIOR_FETCH_CONCURRENCY,
  timeoutMs = DEFAULT_BEHAVIOR_TIMEOUT_MS,
  signal = null,
  now = () => Date.now(),
}) {
  const startedAt = now();
  const deadline = startedAt + timeoutMs;
  const uniqueDigests = [...new Set(digests)];
  const outcomes = new Map();
  let timedOut = false;

  if (uniqueDigests.length === 0) {
    return {
      rollupOutcomes: outcomes,
      fetchMeta: { timedOut: false, concurrencyLimit: concurrency, elapsedMs: 0 },
    };
  }

  const opController = new AbortController();
  const onExternalAbort = () => {
    opController.abort(signal?.reason ?? new Error("Operation canceled."));
  };
  if (signal?.aborted) {
    onExternalAbort();
  } else {
    signal?.addEventListener("abort", onExternalAbort, { once: true });
  }

  const timer = setTimeout(() => {
    timedOut = true;
    opController.abort(new Error(`Behavior rollup fetch timed out after ${timeoutMs}ms.`));
  }, timeoutMs);
  timer.unref?.();

  let cursor = 0;
  const workerCount = Math.max(1, Math.min(concurrency, uniqueDigests.length));

  async function worker() {
    while (true) {
      if (opController.signal.aborted || now() >= deadline) {
        if (!signal?.aborted) timedOut = true;
        return;
      }
      const index = cursor++;
      if (index >= uniqueDigests.length) return;
      const digest = uniqueDigests[index];
      const remaining = Math.max(1, deadline - now());
      try {
        const rollup = await loadAnalytics(digest, {
          signal: opController.signal,
          startTimeoutMs: remaining,
        });
        if (opController.signal.aborted) {
          outcomes.set(digest, {
            status: timedOut ? "timeout" : "unavailable",
            reason: timedOut ? `Timed out after ${timeoutMs}ms while fetching rollup.` : "Observer session closed.",
          });
          return;
        }
        const check = validateCampaignRollup(rollup);
        if (check.valid) {
          outcomes.set(digest, { status: "loaded", rollup });
        } else {
          outcomes.set(digest, { status: "invalid", reason: check.reason });
        }
      } catch (error) {
        const message = error?.message ?? "Rollup unavailable.";
        if (error instanceof SyntaxError || /invalid.*json|unexpected token|invalid campaign rollup/i.test(message)) {
          outcomes.set(digest, { status: "invalid", reason: message });
        } else if (timedOut || (opController.signal.aborted && !signal?.aborted)) {
          timedOut = true;
          outcomes.set(digest, { status: "timeout", reason: `Timed out after ${timeoutMs}ms while fetching rollup.` });
          return;
        } else {
          outcomes.set(digest, { status: "unavailable", reason: message });
        }
      }
    }
  }

  try {
    await Promise.all(Array.from({ length: workerCount }, () => worker()));
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener("abort", onExternalAbort);
  }

  for (const digest of uniqueDigests) {
    if (!outcomes.has(digest)) {
      outcomes.set(digest, {
        status: timedOut ? "skipped_timeout" : "unavailable",
        reason: timedOut ? "Skipped after behavior operation timeout." : "Fetch canceled.",
      });
    }
  }

  return {
    rollupOutcomes: outcomes,
    fetchMeta: {
      timedOut,
      concurrencyLimit: concurrency,
      elapsedMs: Math.max(0, now() - startedAt),
    },
  };
}

