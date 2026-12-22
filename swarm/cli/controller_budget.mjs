import { evalId } from "../web/protocol.mjs";

export const BUDGET_CAVEATS = Object.freeze({
  plannedSlotsExcludeRetries:
    "Planned seed slots bound scheduled training and evaluation runs only; they do not count actual executions repeated by lease expiration or recovery.",
  elapsedTimeEstimateOnly:
    "Elapsed time is an estimate only; the bounded controller provides no wall-clock kill promise.",
});

export function hasPendingReissues(entry) {
  const chunks = entry?.lifecycle?.reissue_chunks;
  return Array.isArray(chunks) && chunks.length > 0;
}

export function isManifestCompleteInReplica(entry) {
  if (!entry?.manifest) return false;
  if (hasPendingReissues(entry)) return false;
  const expected = entry.manifest.chunk_count;
  const count = Array.isArray(entry.results) ? entry.results.length : 0;
  return Number.isSafeInteger(expected) && expected > 0 && count >= expected;
}

export function isSeriesCompleteInReplica(seriesId, replicaExperiments = []) {
  if (!Array.isArray(replicaExperiments)) return false;
  const entries = replicaExperiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  if (entries.length === 0) return false;
  if (entries.every((entry) => entry?.lifecycle?.status === "canceled")) return true;
  if (entries.some((entry) => entry?.lifecycle?.status !== "canceled" && hasPendingReissues(entry))) {
    return false;
  }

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
    if (!isManifestCompleteInReplica(entry)) return false;
    if (!entry.training) return false;
    if (m.eval_runs > 0) {
      const evalEntry = byId.get(evalId(seriesId, m.round));
      if (!evalEntry) return false;
      if (evalEntry.lifecycle?.status === "canceled") continue;
      if (!isManifestCompleteInReplica(evalEntry)) return false;
    }
  }
  return true;
}

export function computeConcurrencyOccupancy({
  authorizedSeries = [],
  replicaExperiments = [],
  pendingReservations = [],
  replicaFresh = true,
}) {
  const publishedIncomplete = [];
  const unobservedAuthorized = [];
  const pendingOnly = [];
  const occupiedSet = new Set();

  for (const seriesId of authorizedSeries) {
    if (typeof seriesId !== "string" || !seriesId) continue;
    const hasManifest = Array.isArray(replicaExperiments) && replicaExperiments.some(
      (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
    );
    const positivelyComplete = replicaFresh && hasManifest && isSeriesCompleteInReplica(seriesId, replicaExperiments);
    if (!positivelyComplete) {
      occupiedSet.add(seriesId);
      publishedIncomplete.push(seriesId);
      if (!hasManifest) unobservedAuthorized.push(seriesId);
    }
  }

  for (const req of pendingReservations) {
    const seriesId = req?.seriesId;
    if (!seriesId || occupiedSet.has(seriesId)) continue;
    const reactivating = req?.kind === "extend";
    const positivelyComplete = !reactivating && replicaFresh && isSeriesCompleteInReplica(seriesId, replicaExperiments);
    if (!positivelyComplete) {
      occupiedSet.add(seriesId);
      pendingOnly.push(seriesId);
    }
  }

  return {
    occupiedCount: occupiedSet.size,
    occupiedSeries: [...occupiedSet].sort(),
    publishedIncomplete: publishedIncomplete.sort(),
    unobservedAuthorized: unobservedAuthorized.sort(),
    pendingReservations: pendingOnly.sort(),
    replicaFresh: Boolean(replicaFresh),
  };
}

export function evaluateLaunchBudget({
  config,
  limits,
  authorizedSeries = [],
  replicaExperiments = [],
  pendingReservations = [],
  replicaFresh = true,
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
    replicaFresh,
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
        unobservedAuthorized: occupancy.unobservedAuthorized,
        pendingReservations: occupancy.pendingReservations,
        message: `Launching another series would exceed controller limit maxConcurrentSeries (${limits.maxConcurrentSeries}); ${occupancy.occupiedCount} authorized series/reservations are currently incomplete or unobserved.`,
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

export function evaluateExtensionBudget({
  seriesId,
  currentRounds,
  extraRounds,
  runsPerRound,
  evalRuns = 0,
  simulations,
  limits,
  authorizedSeries = [],
  replicaExperiments = [],
  pendingReservations = [],
  replicaFresh = true,
}) {
  const newTotalRounds = currentRounds + extraRounds;
  const plannedRunsPerRound = runsPerRound + evalRuns;
  const addedTrainingRuns = extraRounds * runsPerRound;
  const addedEvalRuns = extraRounds * evalRuns;
  const addedTotalRuns = extraRounds * plannedRunsPerRound;
  const totalTrainingRuns = newTotalRounds * runsPerRound;
  const totalEvalRuns = newTotalRounds * evalRuns;
  const totalRuns = newTotalRounds * plannedRunsPerRound;

  if (
    !Number.isSafeInteger(newTotalRounds) ||
    !Number.isSafeInteger(plannedRunsPerRound) ||
    !Number.isSafeInteger(addedTotalRuns) ||
    !Number.isSafeInteger(totalRuns)
  ) {
    return {
      allowed: false,
      violation: {
        limit: "maxTotalRuns",
        requested: totalRuns,
        allowed: limits.maxTotalRuns,
        message: "Extended cumulative workload exceeds safe integer bounds.",
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  const addedWorkload = {
    rounds: extraRounds,
    runsPerRound,
    evalRuns,
    plannedRunsPerRound,
    trainingRuns: addedTrainingRuns,
    heldOutRuns: addedEvalRuns,
    totalRuns: addedTotalRuns,
    simulations,
  };
  const totalWorkload = {
    rounds: newTotalRounds,
    runsPerRound,
    evalRuns,
    plannedRunsPerRound,
    trainingRuns: totalTrainingRuns,
    heldOutRuns: totalEvalRuns,
    totalRuns,
    simulations,
  };
  const reservation = { ...totalWorkload, addedRounds: extraRounds, addedTotalRuns };

  if (newTotalRounds > limits.maxRounds) {
    return {
      allowed: false,
      reservation,
      addedWorkload,
      totalWorkload,
      violation: {
        limit: "maxRounds",
        requested: newTotalRounds,
        allowed: limits.maxRounds,
        currentRounds,
        extraRounds,
        message: `Extended total rounds (${currentRounds} + ${extraRounds} = ${newTotalRounds}) exceeds controller limit maxRounds (${limits.maxRounds}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (plannedRunsPerRound > limits.maxRunsPerRound) {
    return {
      allowed: false,
      reservation,
      addedWorkload,
      totalWorkload,
      violation: {
        limit: "maxRunsPerRound",
        requested: plannedRunsPerRound,
        allowed: limits.maxRunsPerRound,
        breakdown: { trainingRunsPerRound: runsPerRound, evalRunsPerRound: evalRuns },
        message: `Extended runs per round (${runsPerRound} train + ${evalRuns} eval = ${plannedRunsPerRound}) exceeds controller limit maxRunsPerRound (${limits.maxRunsPerRound}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (totalRuns > limits.maxTotalRuns) {
    return {
      allowed: false,
      reservation,
      addedWorkload,
      totalWorkload,
      violation: {
        limit: "maxTotalRuns",
        requested: totalRuns,
        allowed: limits.maxTotalRuns,
        breakdown: {
          currentRounds,
          extraRounds,
          rounds: newTotalRounds,
          trainingRuns: totalTrainingRuns,
          evalRuns: totalEvalRuns,
          addedTotalRuns,
        },
        message: `Extended cumulative planned runs (${newTotalRounds} rounds x (${runsPerRound} train + ${evalRuns} eval) = ${totalRuns}) exceeds controller limit maxTotalRuns (${limits.maxTotalRuns}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  if (simulations > limits.maxSimulations) {
    return {
      allowed: false,
      reservation,
      addedWorkload,
      totalWorkload,
      violation: {
        limit: "maxSimulations",
        requested: simulations,
        allowed: limits.maxSimulations,
        message: `Series simulations per decision (${simulations}) exceeds controller limit maxSimulations (${limits.maxSimulations}).`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  const occupancy = computeConcurrencyOccupancy({
    authorizedSeries,
    replicaExperiments,
    pendingReservations,
    replicaFresh,
  });
  const additionalSlot = occupancy.occupiedSeries.includes(seriesId) ? 0 : 1;
  if (occupancy.occupiedCount + additionalSlot > limits.maxConcurrentSeries) {
    return {
      allowed: false,
      reservation,
      addedWorkload,
      totalWorkload,
      occupancy,
      violation: {
        limit: "maxConcurrentSeries",
        requested: occupancy.occupiedCount + additionalSlot,
        allowed: limits.maxConcurrentSeries,
        activeSeries: occupancy.publishedIncomplete,
        unobservedAuthorized: occupancy.unobservedAuthorized,
        pendingReservations: occupancy.pendingReservations,
        message: `Extending series '${seriesId}' would exceed controller limit maxConcurrentSeries (${limits.maxConcurrentSeries}); ${occupancy.occupiedCount} authorized series/reservations are currently incomplete or unobserved.`,
      },
      caveats: BUDGET_CAVEATS,
    };
  }

  return {
    allowed: true,
    reservation,
    addedWorkload,
    totalWorkload,
    occupancy,
    caveats: BUDGET_CAVEATS,
  };
}
