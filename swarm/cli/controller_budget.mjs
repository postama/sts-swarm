import { evalId } from "../web/protocol.mjs";

export const BUDGET_CAVEATS = Object.freeze({
  plannedSlotsExcludeRetries:
    "Planned seed slots bound scheduled training and evaluation runs only; they do not count actual executions repeated by lease expiration or recovery.",
  elapsedTimeEstimateOnly:
    "Elapsed time is an estimate only; the bounded controller provides no wall-clock kill promise.",
});

export function isSeriesCompleteInReplica(seriesId, replicaExperiments = []) {
  const entries = replicaExperiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (entries.length === 0) return false;
  if (entries.every((entry) => entry?.lifecycle?.status === "canceled")) return true;

  const byId = new Map(entries.map((entry) => [entry.manifest.id, entry]));
  const trainEntries = entries
    .filter((entry) => entry.manifest.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round);
  const last = trainEntries.at(-1);
  if (!last) return false;

  const plannedRounds = last.manifest.rounds;
  if (!Number.isSafeInteger(plannedRounds) || plannedRounds < 1 || trainEntries.length !== plannedRounds) {
    return false;
  }

  for (let i = 0; i < plannedRounds; i++) {
    const entry = trainEntries[i];
    const m = entry.manifest;
    if (m.round !== i + 1) return false;
    if (entry.lifecycle?.status === "canceled") return false;
    const trainCount = Array.isArray(entry.results) ? entry.results.length : 0;
    if (trainCount < m.chunk_count) return false;
    if (!entry.training) return false;
    if (m.eval_runs > 0) {
      const evalEntry = byId.get(evalId(seriesId, m.round));
      if (!evalEntry) return false;
      if (evalEntry.lifecycle?.status === "canceled") continue;
      const evalCount = Array.isArray(evalEntry.results) ? evalEntry.results.length : 0;
      if (evalCount < evalEntry.manifest.chunk_count) return false;
    }
  }
  return true;
}

export function computeConcurrencyOccupancy({
  authorizedSeries = [],
  replicaExperiments = [],
  pendingReservations = [],
}) {
  const publishedIncomplete = [];
  const pendingOnly = [];
  const occupiedSet = new Set();

  for (const seriesId of authorizedSeries) {
    const hasManifest = replicaExperiments.some(
      (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
    );
    if (hasManifest && !isSeriesCompleteInReplica(seriesId, replicaExperiments)) {
      occupiedSet.add(seriesId);
      publishedIncomplete.push(seriesId);
    }
  }

  for (const req of pendingReservations) {
    const seriesId = req?.seriesId;
    if (!seriesId || occupiedSet.has(seriesId)) continue;
    if (!isSeriesCompleteInReplica(seriesId, replicaExperiments)) {
      occupiedSet.add(seriesId);
      pendingOnly.push(seriesId);
    }
  }

  return {
    occupiedCount: occupiedSet.size,
    occupiedSeries: [...occupiedSet].sort(),
    publishedIncomplete: publishedIncomplete.sort(),
    pendingReservations: pendingOnly.sort(),
  };
}

export function evaluateLaunchBudget({
  config,
  limits,
  authorizedSeries = [],
  replicaExperiments = [],
  pendingReservations = [],
}) {
  const rounds = config.rounds;
  const runsPerRound = config.runsPerRound;
  const evalRuns = config.evalRuns ?? 0;
  const simulations = config.simulations;
  const plannedRunsPerRound = runsPerRound + evalRuns;
  const plannedTotalRuns = rounds * plannedRunsPerRound;

  if (!Number.isSafeInteger(plannedRunsPerRound) || !Number.isSafeInteger(plannedTotalRuns)) {
    return {
      allowed: false,
      violation: {
        limit: "maxTotalRuns",
        requested: plannedTotalRuns,
        allowed: limits.maxTotalRuns,
        message: "Planned workload exceeds safe integer bounds.",
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  const reservation = {
    rounds,
    runsPerRound,
    evalRuns,
    plannedRunsPerRound,
    totalRuns: plannedTotalRuns,
    simulations,
  };

  if (rounds > limits.maxRounds) {
    return {
      allowed: false,
      reservation,
      violation: {
        limit: "maxRounds",
        requested: rounds,
        allowed: limits.maxRounds,
        message: `Requested rounds (${rounds}) exceeds controller limit maxRounds (${limits.maxRounds}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (plannedRunsPerRound > limits.maxRunsPerRound) {
    return {
      allowed: false,
      reservation,
      violation: {
        limit: "maxRunsPerRound",
        requested: plannedRunsPerRound,
        allowed: limits.maxRunsPerRound,
        breakdown: { trainingRunsPerRound: runsPerRound, evalRunsPerRound: evalRuns },
        message: `Requested runs per round (${runsPerRound} train + ${evalRuns} eval = ${plannedRunsPerRound}) exceeds controller limit maxRunsPerRound (${limits.maxRunsPerRound}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (plannedTotalRuns > limits.maxTotalRuns) {
    return {
      allowed: false,
      reservation,
      violation: {
        limit: "maxTotalRuns",
        requested: plannedTotalRuns,
        allowed: limits.maxTotalRuns,
        breakdown: {
          rounds,
          trainingRuns: rounds * runsPerRound,
          evalRuns: rounds * evalRuns,
        },
        message: `Requested total planned runs (${rounds} rounds x (${runsPerRound} train + ${evalRuns} eval) = ${plannedTotalRuns}) exceeds controller limit maxTotalRuns (${limits.maxTotalRuns}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (simulations > limits.maxSimulations) {
    return {
      allowed: false,
      reservation,
      violation: {
        limit: "maxSimulations",
        requested: simulations,
        allowed: limits.maxSimulations,
        message: `Requested simulations per decision (${simulations}) exceeds controller limit maxSimulations (${limits.maxSimulations}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  const occupancy = computeConcurrencyOccupancy({
    authorizedSeries,
    replicaExperiments,
    pendingReservations,
  });

  if (occupancy.occupiedCount + 1 > limits.maxConcurrentSeries) {
    return {
      allowed: false,
      reservation,
      occupancy,
      violation: {
        limit: "maxConcurrentSeries",
        requested: occupancy.occupiedCount + 1,
        allowed: limits.maxConcurrentSeries,
        activeSeries: occupancy.publishedIncomplete,
        pendingReservations: occupancy.pendingReservations,
        message: `Launching another series would exceed controller limit maxConcurrentSeries (${limits.maxConcurrentSeries}); ${occupancy.occupiedCount} authorized series/reservations are currently incomplete.`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  return {
    allowed: true,
    reservation,
    occupancy,
    caveats: BUDGET_CAVEATS,
  };
}
