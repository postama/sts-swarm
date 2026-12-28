import { sha256 } from "../../web/blobs.mjs";
import {
  completedEvaluation,
  compatibleEvaluations,
  defaultEvaluationPair,
  evaluationRounds,
  pairedEvaluationReport,
} from "./evaluation_pairs.js";
import { buildProvenance } from "./experiment_export.js";
import {
  groupSeries,
  runStatus,
  summary,
  trainingLosses,
} from "./metrics.js";

export const DEFAULT_LIST_LIMIT = 20;
export const MAX_LIST_LIMIT = 100;
export const DEFAULT_SHOW_ROUND_LIMIT = 20;
export const MAX_SHOW_ROUND_LIMIT = 50;
export const DEFAULT_COMPARE_INPUTS_LIMIT = 100;
export const MAX_COMPARE_INPUTS_LIMIT = 100;
const MAX_MISSING_ROUNDS_LIST = 100;

const percent = (part, total) => (total ? (100 * part) / total : null);

function isPositiveInt(value) {
  return Number.isInteger(value) && value >= 1;
}

function isNonNegativeSafeInt(value) {
  return Number.isSafeInteger(value) && value >= 0;
}

function toTimestamp(value) {
  return Number.isFinite(value) && value > 0 ? value : null;
}

function maxTimestamp(values) {
  let best = null;
  for (const value of values) {
    const ts = toTimestamp(value);
    if (ts !== null && (best === null || ts > best)) best = ts;
  }
  return best;
}

function minTimestamp(values) {
  let best = null;
  for (const value of values) {
    const ts = toTimestamp(value);
    if (ts !== null && (best === null || ts < best)) best = ts;
  }
  return best;
}

function summarizeResults(results = []) {
  const total = summary(results);
  return {
    count: total.count,
    wins: total.wins,
    losses: total.losses,
    truncated: total.truncated,
    meanFloors: total.meanFloors,
    winPercent: total.win,
    actIIPercent: percent(total.act_ii, total.count),
    actIIIPercent: percent(total.act_iii, total.count),
    combatWinPercent: percent(total.combat_wins, total.combats),
    meanCombatHp: total.meanCombatHp,
    meanDeckSize: total.meanDeckSize,
    meanHp: total.meanHp,
    cardClaimRate: total.cardClaimRate,
    combats: total.combats,
    decisions: total.decisions,
  };
}

function formatTrainingReport(training) {
  if (!training) return null;
  const [strategicLoss = null, tacticalLoss = null] = trainingLosses(training).map(([, loss]) => loss);
  return {
    completedAt: toTimestamp(training.completed_at),
    modelRevision: training.model_revision ?? null,
    strategicLoss,
    tacticalLoss,
    initialLoss: training.initial_loss ?? null,
    strategicInitialLoss: training.strategic_initial_loss ?? null,
    examples: training.examples ?? null,
    optimizerSteps: training.optimizer_steps ?? null,
    strategicExamples: training.strategic_examples ?? null,
    strategicOptimizerSteps: training.strategic_optimizer_steps ?? null,
    analyticsRevision: training.analytics_revision ?? null,
  };
}

function seriesTimestamps(group, finalPanelRecord) {
  const createdTimes = [];
  const activityTimes = [];
  let round1TrainCreatedAt = null;

  for (const round of group.rounds) {
    for (const entry of [round.run, round.evaluation]) {
      if (!entry) continue;
      const created = toTimestamp(entry.manifest?.created_at);
      if (created !== null) {
        createdTimes.push(created);
        activityTimes.push(created);
      }
      if (entry === round.run && round.round === 1 && created !== null) {
        round1TrainCreatedAt = created;
      }
      const completed = toTimestamp(entry.training?.completed_at);
      if (completed !== null) {
        activityTimes.push(completed);
      }
    }
  }

  for (const finalEntry of [group.finalEvaluations?.baseline, group.finalEvaluations?.candidate]) {
    if (!finalEntry) continue;
    const created = toTimestamp(finalEntry.manifest?.created_at);
    if (created !== null) {
      createdTimes.push(created);
      activityTimes.push(created);
    }
  }

  // Note: finalPanelRecord reservations are kept separate; manifest created_at and training completed_at
  // define durable series activity. Include final panel manifest timestamps above.
  void finalPanelRecord;

  return {
    launchedAt: round1TrainCreatedAt ?? minTimestamp(createdTimes),
    latestActivityAt: maxTimestamp(activityTimes),
  };
}

function seriesConfig(manifest) {
  return {
    character: manifest.character ?? null,
    ascension: Number.isInteger(manifest.ascension) ? manifest.ascension : null,
    width: manifest.width ?? null,
    layers: manifest.layers ?? null,
    heads: manifest.heads ?? null,
    learningRate: manifest.learning_rate ?? null,
    simulations: manifest.simulations ?? null,
    chunkCount: manifest.chunk_count ?? null,
    chunkSize: manifest.chunk_size ?? null,
    roundsPlanned: manifest.rounds ?? null,
    evalRuns: manifest.eval_runs ?? 0,
    evalStartSeed: manifest.eval_runs ? (manifest.eval_start_seed ?? null) : null,
    strategicReplayRounds: manifest.strategic_replay_rounds ?? null,
    tacticalReplayRounds: manifest.tactical_replay_rounds ?? null,
  };
}

function deriveSeriesStatus(group, peers = []) {
  const latest = group.rounds.at(-1);
  if (!latest) return "Empty";
  const trained = group.rounds.findLast(({ run }) => run?.training);
  const evalRound = group.manifest.eval_runs ? trained : undefined;
  const roundsCompleted = group.rounds.filter(({ run }) => run?.training).length;
  const roundsTotal = group.manifest.rounds;

  if (!latest.run) {
    return latest.evaluation?.trainingError ? "Training error" : runStatus(latest.evaluation, peers);
  }
  const run = latest.run;
  if (run.trainingError) return "Training error";
  if (run.lifecycle?.status === "canceled") return "Canceled";
  const runComplete = run.results.length === run.manifest.chunk_count;
  if (!runComplete || run.lifecycle?.status === "paused") {
    return run.lifecycle?.status === "paused" ? "Paused" : runStatus(run, peers);
  }
  if (!run.training) return "Training";
  if (run.manifest.eval_runs && !evalRound?.evaluation) return "Awaiting eval";
  if (evalRound?.evaluation?.lifecycle?.status === "canceled") return "Eval canceled";
  if (evalRound?.evaluation && evalRound.evaluation.results.length !== evalRound.evaluation.manifest.chunk_count) {
    return `Eval ${runStatus(evalRound.evaluation, peers).toLowerCase()}`;
  }
  return roundsCompleted === roundsTotal ? "Complete" : "Queued";
}

function compareDescNullable(a, b) {
  if (a === b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return b - a;
}

function summarizeEvalEntry(entry, peers = []) {
  if (!entry) return null;
  const { manifest, lifecycle, results = [] } = entry;
  const chunksObserved = results.length;
  const chunksExpected = manifest.chunk_count;
  const complete = chunksExpected > 0 && chunksObserved === chunksExpected;
  const metrics = summarizeResults(results);
  const runsExpected = chunksExpected * (manifest.chunk_size ?? 1);
  return {
    present: true,
    scheduled: true,
    panel: manifest.eval_panel === "final" ? "final" : "development",
    evalRole: manifest.eval_panel === "final" ? (manifest.eval_role ?? null) : null,
    status: complete ? "completed" : (lifecycle?.status === "canceled" ? "canceled" : (lifecycle?.status === "paused" ? "paused" : "in_progress")),
    runStatus: runStatus(entry, peers),
    manifestId: manifest.id,
    createdAt: toTimestamp(manifest.created_at),
    lifecycle: lifecycle ?? { status: "active", revision: 0 },
    modelRevision: manifest.model_revision ?? null,
    startSeed: manifest.start_seed ?? null,
    evalRuns: manifest.eval_runs ?? null,
    chunksObserved,
    chunksExpected,
    runsObserved: metrics.count,
    runsExpected,
    complete,
    completedForPairing: completedEvaluation(entry),
    summary: metrics,
  };
}

function summarizeTrainEntry(entry, peers = []) {
  if (!entry) return null;
  const { manifest, lifecycle, results = [], training = null } = entry;
  const chunksObserved = results.length;
  const chunksExpected = manifest.chunk_count;
  const complete = chunksExpected > 0 && chunksObserved === chunksExpected;
  const metrics = summarizeResults(results);
  const runsExpected = chunksExpected * (manifest.chunk_size ?? 1);
  const trainingSummary = formatTrainingReport(training);
  return {
    present: true,
    status: complete
      ? (trainingSummary ? "trained" : "awaiting_training_report")
      : (lifecycle?.status === "canceled" ? "canceled" : (lifecycle?.status === "paused" ? "paused" : "in_progress")),
    runStatus: runStatus(entry, peers),
    manifestId: manifest.id,
    createdAt: toTimestamp(manifest.created_at),
    lifecycle: lifecycle ?? { status: "active", revision: 0 },
    startSeed: manifest.start_seed ?? null,
    chunksObserved,
    chunksExpected,
    runsObserved: metrics.count,
    runsExpected,
    complete,
    inputModelRevision: manifest.model_revision ?? null,
    trainedModelRevision: trainingSummary?.modelRevision ?? null,
    trainingReportPresent: Boolean(trainingSummary),
    training: trainingSummary,
    summary: metrics,
  };
}

export function buildExperimentsListReport(
  replica,
  { limit = DEFAULT_LIST_LIMIT, peers = [] } = {},
) {
  if (!isPositiveInt(limit) || limit > MAX_LIST_LIMIT) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `limit must be an integer between 1 and ${MAX_LIST_LIMIT}.`,
      },
    };
  }

  const experiments = replica?.experiments ?? [];
  const finalPanels = replica?.finalPanels ?? {};
  const groups = groupSeries(experiments);

  const enriched = groups.map((group) => {
    const { launchedAt, latestActivityAt } = seriesTimestamps(group, finalPanels[group.id]);
    const latestTrainManifest = group.rounds.findLast(({ run }) => run)?.run.manifest ?? null;
    const trainedRound = group.rounds.findLast(({ run }) => run?.training) ?? null;
    const completedDevEvals = evaluationRounds(group.rounds);
    const latestCompletedEval = completedDevEvals.at(-1) ?? null;
    const defaultPair = defaultEvaluationPair(completedDevEvals) ?? null;
    const latestRound = group.rounds.at(-1);
    const roundsTrained = group.rounds.filter(({ run }) => Boolean(run?.training)).length;
    const devEvalRoundsObserved = group.rounds.filter(({ evaluation }) => Boolean(evaluation)).length;
    const roundsPlanned = group.manifest.rounds ?? null;
    const trainRunsPlanned = latestTrainManifest && Number.isInteger(roundsPlanned)
      ? latestTrainManifest.chunk_count * (latestTrainManifest.chunk_size ?? 1) * roundsPlanned
      : null;

    const evalMetrics = latestCompletedEval ? summarizeResults(latestCompletedEval.results) : null;
    const latestTrainingReport = trainedRound ? formatTrainingReport(trainedRound.run.training) : null;

    return {
      seriesId: group.id,
      label: group.label,
      title: group.title,
      status: deriveSeriesStatus(group, peers),
      launchedAt,
      latestActivityAt,
      config: seriesConfig(latestTrainManifest ?? group.manifest),
      progress: {
        roundsPlanned,
        roundsObserved: group.rounds.length,
        roundsTrained,
        trainRunsObserved: latestRound?.runs ?? 0,
        trainRunsPlanned,
        devEvalRoundsObserved,
        devEvalRoundsCompleted: completedDevEvals.length,
        latestObservedRound: latestRound?.round ?? null,
        latestTrainedRound: trainedRound?.round ?? null,
        latestCompletedEvalRound: latestCompletedEval?.manifest.round ?? null,
        eligibleBaselineEvalRound: defaultPair ? defaultPair[0].manifest.round : null,
      },
      latestTraining: trainedRound ? {
        round: trainedRound.round,
        manifestId: trainedRound.run.manifest.id,
        inputModelRevision: trainedRound.run.manifest.model_revision ?? null,
        trainedModelRevision: latestTrainingReport?.modelRevision ?? null,
        completedAt: latestTrainingReport?.completedAt ?? null,
        strategicLoss: latestTrainingReport?.strategicLoss ?? null,
        tacticalLoss: latestTrainingReport?.tacticalLoss ?? null,
      } : null,
      latestEvaluation: latestCompletedEval ? {
        round: latestCompletedEval.manifest.round,
        manifestId: latestCompletedEval.manifest.id,
        modelRevision: latestCompletedEval.manifest.model_revision ?? null,
        createdAt: toTimestamp(latestCompletedEval.manifest.created_at),
        chunksObserved: latestCompletedEval.results.length,
        chunksExpected: latestCompletedEval.manifest.chunk_count,
        runs: evalMetrics.count,
        meanFloors: evalMetrics.meanFloors,
        winPercent: evalMetrics.winPercent,
        actIIPercent: evalMetrics.actIIPercent,
        actIIIPercent: evalMetrics.actIIIPercent,
        cappedRuns: evalMetrics.truncated,
      } : null,
      hasFinalPanel: Boolean(
        finalPanels[group.id] ||
        group.finalEvaluations?.baseline ||
        group.finalEvaluations?.candidate,
      ),
    };
  });

  enriched.sort((a, b) =>
    compareDescNullable(a.latestActivityAt, b.latestActivityAt) ||
    compareDescNullable(a.launchedAt, b.launchedAt) ||
    a.seriesId.localeCompare(b.seriesId));

  const returnedSeries = enriched.slice(0, limit);
  return {
    ok: true,
    report: {
      limit,
      totalSeries: enriched.length,
      returned: returnedSeries.length,
      hasMore: enriched.length > returnedSeries.length,
      order: "latest_activity_desc",
      series: returnedSeries,
    },
  };
}

export function buildExperimentShowReport(
  replica,
  {
    seriesId,
    limit = DEFAULT_SHOW_ROUND_LIMIT,
    beforeRound = null,
    peers = [],
    runtime = {},
  } = {},
) {
  if (typeof seriesId !== "string" || !seriesId.trim()) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string." },
    };
  }
  if (!isPositiveInt(limit) || limit > MAX_SHOW_ROUND_LIMIT) {
    return {
      ok: false,
      error: {
        code: "BAD_ARGS",
        message: `limit must be an integer between 1 and ${MAX_SHOW_ROUND_LIMIT}.`,
      },
    };
  }
  if (beforeRound !== null && beforeRound !== undefined && !isPositiveInt(beforeRound)) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "beforeRound must be a positive integer." },
    };
  }

  const experiments = replica?.experiments ?? [];
  const finalPanels = replica?.finalPanels ?? {};
  const finalConflicts = replica?.finalConflicts ?? {};
  const groups = groupSeries(experiments);
  const group = groups.find((entry) => entry.id === seriesId);

  if (!group) {
    return {
      ok: false,
      error: {
        code: "SERIES_NOT_FOUND",
        message: `Experiment series '${seriesId}' was not found in the observed replica.`,
      },
    };
  }

  const { launchedAt, latestActivityAt } = seriesTimestamps(group, finalPanels[group.id]);
  const firstTrain = group.rounds.find(({ round, run }) => round === 1 && run)?.run.manifest ?? null;
  const latestTrain = group.rounds.findLast(({ run }) => run)?.run.manifest ?? null;
  const provenance = buildProvenance(firstTrain ?? latestTrain ?? group.manifest, {
    experiments,
    runtime,
    heldOutCoverage: replica.heldOutCoverage,
  });

  const observedRoundNumbers = group.rounds.map((r) => r.round);
  const observedSet = new Set(observedRoundNumbers);
  const maxObserved = observedRoundNumbers.at(-1) ?? 0;
  const minObserved = observedRoundNumbers[0] ?? null;
  const roundsPlanned = group.manifest.rounds ?? null;
  const upperBound = Math.max(roundsPlanned ?? 0, maxObserved);

  const missingRounds = [];
  let missingRoundCount = 0;
  for (let r = 1; r <= upperBound; r += 1) {
    if (!observedSet.has(r)) {
      missingRoundCount += 1;
      if (missingRounds.length < MAX_MISSING_ROUNDS_LIST) {
        missingRounds.push(r);
      }
    }
  }

  const completedDevEvals = evaluationRounds(group.rounds);
  const defaultPair = defaultEvaluationPair(completedDevEvals) ?? null;

  const missingTrainingReportRounds = group.rounds
    .filter(({ run }) => run && !run.training)
    .map(({ round }) => round);
  const inProgressDevEvalRounds = group.rounds
    .filter(({ evaluation }) => evaluation && !completedEvaluation(evaluation))
    .map(({ round }) => round);

  // Bounded round pagination: take the latest `limit` rounds with round < beforeRound (or all if omitted).
  const eligibleRounds = beforeRound != null
    ? group.rounds.filter((r) => r.round < beforeRound)
    : group.rounds;
  const windowStartIndex = Math.max(0, eligibleRounds.length - limit);
  const pagedRounds = eligibleRounds.slice(windowStartIndex);
  const hasMore = windowStartIndex > 0;
  const nextBeforeRound = hasMore ? pagedRounds[0].round : null;

  const rounds = pagedRounds.map((round) => {
    const train = summarizeTrainEntry(round.run, peers);
    const evalScheduledRuns = round.run?.manifest.eval_runs ?? round.evaluation?.manifest.eval_runs ?? group.manifest.eval_runs ?? 0;
    let evaluation;
    if (round.evaluation) {
      const summarized = summarizeEvalEntry(round.evaluation, peers);
      let eligibleBaselineRound = null;
      if (summarized.completedForPairing) {
        const earlier = completedDevEvals.findLast(
          (candidate) => candidate.manifest.round < round.round && compatibleEvaluations(candidate, round.evaluation),
        );
        eligibleBaselineRound = earlier?.manifest.round ?? null;
      }
      evaluation = {
        ...summarized,
        eligibleBaselineRound,
      };
    } else if (evalScheduledRuns === 0) {
      evaluation = {
        present: false,
        scheduled: false,
        panel: "development",
        status: "not_scheduled",
        expectedRuns: 0,
        eligibleBaselineRound: null,
      };
    } else {
      evaluation = {
        present: false,
        scheduled: true,
        panel: "development",
        status: "missing",
        expectedRuns: evalScheduledRuns,
        eligibleBaselineRound: null,
      };
    }

    return {
      round: round.round,
      hasPriorRuns: round.hasPriorRuns,
      cumulativeTrainingRuns: round.runs,
      elapsedSeconds: round.elapsedSeconds,
      train,
      evaluation,
    };
  });

  const finalReservation = finalPanels[group.id] ?? null;
  const finalConflict = finalConflicts[group.id] ?? null;
  const finalBaseline = summarizeEvalEntry(group.finalEvaluations?.baseline ?? null, peers);
  const finalCandidate = summarizeEvalEntry(group.finalEvaluations?.candidate ?? null, peers);

  return {
    ok: true,
    report: {
      seriesId: group.id,
      label: group.label,
      title: group.title,
      status: deriveSeriesStatus(group, peers),
      launchedAt,
      latestActivityAt,
      config: seriesConfig(latestTrain ?? group.manifest),
      provenance,
      roundsSummary: {
        planned: roundsPlanned,
        observedCount: group.rounds.length,
        observedRange: minObserved != null ? { min: minObserved, max: maxObserved } : null,
        missingRoundCount,
        missingRounds,
        missingRoundsTruncated: missingRoundCount > missingRounds.length,
        trainedCount: group.rounds.filter(({ run }) => Boolean(run?.training)).length,
        missingTrainingReportRounds,
        completedDevEvalRounds: completedDevEvals.map((e) => e.manifest.round),
        inProgressDevEvalRounds,
      },
      eligibleBaseline: defaultPair ? {
        baselineRound: defaultPair[0].manifest.round,
        baselineManifestId: defaultPair[0].manifest.id,
        baselineModelRevision: defaultPair[0].manifest.model_revision ?? null,
        comparisonRound: defaultPair[1].manifest.round,
        comparisonManifestId: defaultPair[1].manifest.id,
        comparisonModelRevision: defaultPair[1].manifest.model_revision ?? null,
      } : null,
      finalPanel: {
        panel: "final",
        separateFromDevelopment: true,
        reserved: Boolean(finalReservation || finalBaseline || finalCandidate),
        reservation: finalReservation,
        conflict: finalConflict,
        baseline: finalBaseline,
        candidate: finalCandidate,
      },
      pagination: {
        limit,
        beforeRound: beforeRound ?? null,
        returned: rounds.length,
        totalObservedRounds: group.rounds.length,
        windowStartRound: rounds[0]?.round ?? null,
        windowEndRound: rounds.at(-1)?.round ?? null,
        hasMore,
        nextBeforeRound,
      },
      rounds,
    },
  };
}

function describeIncompatibility(a, b) {
  const x = a.manifest;
  const y = b.manifest;
  const mismatches = [];
  const xPanel = x.eval_panel ?? "development";
  const yPanel = y.eval_panel ?? "development";
  if (xPanel !== yPanel) {
    mismatches.push({ field: "eval_panel", baseline: xPanel, comparison: yPanel });
  }
  const shared = [
    "series_id",
    "engine_version",
    "character",
    "ascension",
    "simulations",
    "eval_start_seed",
    "eval_runs",
  ];
  for (const field of shared) {
    if (x[field] !== y[field]) {
      mismatches.push({ field, baseline: x[field], comparison: y[field] });
    }
  }
  return mismatches;
}

export function buildRoundsCompareReport(
  replica,
  { seriesId, baselineRound, comparisonRound, seed = undefined } = {},
) {
  if (typeof seriesId !== "string" || !seriesId.trim()) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string." },
    };
  }
  if (!isPositiveInt(baselineRound) || !isPositiveInt(comparisonRound)) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "baselineRound and comparisonRound must be positive integers." },
    };
  }
  if (seed !== undefined && seed !== null && !isNonNegativeSafeInt(seed)) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "seed must be a non-negative integer." },
    };
  }
  if (baselineRound === comparisonRound) {
    return {
      ok: false,
      error: {
        code: "INVALID_COMPARISON",
        message: `Baseline round (${baselineRound}) and comparison round (${comparisonRound}) must be different.`,
      },
    };
  }

  const experiments = replica?.experiments ?? [];
  const groups = groupSeries(experiments);
  const group = groups.find((entry) => entry.id === seriesId);
  if (!group) {
    return {
      ok: false,
      error: {
        code: "SERIES_NOT_FOUND",
        message: `Experiment series '${seriesId}' was not found in the observed replica.`,
      },
    };
  }

  const baseRoundEntry = group.rounds.find((r) => r.round === baselineRound) ?? null;
  const compRoundEntry = group.rounds.find((r) => r.round === comparisonRound) ?? null;
  const baseEval = baseRoundEntry?.evaluation ?? null;
  const compEval = compRoundEntry?.evaluation ?? null;

  if (!baseEval || !compEval) {
    const missing = [];
    if (!baseEval) missing.push(`baseline round ${baselineRound}`);
    if (!compEval) missing.push(`comparison round ${comparisonRound}`);
    return {
      ok: false,
      error: {
        code: "ROUND_NOT_FOUND",
        message: `Development evaluation not found for ${missing.join(" and ")} in series '${seriesId}'.`,
        details: {
          seriesId,
          baselineRound,
          comparisonRound,
          baselinePresent: Boolean(baseEval),
          comparisonPresent: Boolean(compEval),
          baselineTrainPresent: Boolean(baseRoundEntry?.run),
          comparisonTrainPresent: Boolean(compRoundEntry?.run),
        },
      },
    };
  }

  const baseComplete = completedEvaluation(baseEval);
  const compComplete = completedEvaluation(compEval);
  if (!baseComplete || !compComplete) {
    const incomplete = [];
    if (!baseComplete) {
      incomplete.push(`baseline round ${baselineRound} (${baseEval.results.length}/${baseEval.manifest.chunk_count} chunks)`);
    }
    if (!compComplete) {
      incomplete.push(`comparison round ${comparisonRound} (${compEval.results.length}/${compEval.manifest.chunk_count} chunks)`);
    }
    return {
      ok: false,
      error: {
        code: "INCOMPLETE_EVALUATION",
        message: `Cannot compare incomplete evaluation: ${incomplete.join(" and ")}.`,
        details: {
          seriesId,
          baseline: {
            round: baselineRound,
            manifestId: baseEval.manifest.id,
            chunksObserved: baseEval.results.length,
            chunksExpected: baseEval.manifest.chunk_count,
            complete: baseComplete,
          },
          comparison: {
            round: comparisonRound,
            manifestId: compEval.manifest.id,
            chunksObserved: compEval.results.length,
            chunksExpected: compEval.manifest.chunk_count,
            complete: compComplete,
          },
        },
      },
    };
  }

  if (!compatibleEvaluations(baseEval, compEval)) {
    const mismatches = describeIncompatibility(baseEval, compEval);
    return {
      ok: false,
      error: {
        code: "INCOMPATIBLE_EVALUATIONS",
        message: `Evaluation rounds ${baselineRound} and ${comparisonRound} in series '${seriesId}' are incompatible (${mismatches.map((m) => m.field).join(", ")}).`,
        details: {
          seriesId,
          baselineRound,
          comparisonRound,
          mismatches,
        },
      },
    };
  }

  const paired = pairedEvaluationReport(baseEval, compEval);
  const report = {
    version: paired.version,
    seriesId,
    panel: paired.panel,
    direction: "comparison_minus_baseline",
    baseline: {
      round: baseEval.manifest.round,
      manifestId: baseEval.manifest.id,
      modelRevision: baseEval.manifest.model_revision ?? null,
      createdAt: toTimestamp(baseEval.manifest.created_at),
      evalStartSeed: baseEval.manifest.eval_start_seed,
      evalRuns: baseEval.manifest.eval_runs,
      character: baseEval.manifest.character,
      ascension: baseEval.manifest.ascension,
      simulations: baseEval.manifest.simulations,
    },
    comparison: {
      round: compEval.manifest.round,
      manifestId: compEval.manifest.id,
      modelRevision: compEval.manifest.model_revision ?? null,
      createdAt: toTimestamp(compEval.manifest.created_at),
      evalStartSeed: compEval.manifest.eval_start_seed,
      evalRuns: compEval.manifest.eval_runs,
      character: compEval.manifest.character,
      ascension: compEval.manifest.ascension,
      simulations: compEval.manifest.simulations,
    },
    manifests: paired.manifests,
    method: paired.method,
    overall: paired.overall,
    byCharacter: paired.byCharacter,
    metrics: paired.metrics,
    distribution: paired.distribution,
    totalMatchedRows: paired.rows.length,
  };

  if (seed !== undefined && seed !== null) {
    const match = paired.rows.find((row) => row.seed === seed) ?? null;
    report.seedLookup = {
      requestedSeed: seed,
      matched: Boolean(match),
      row: match,
      message: match ? null : `No matched pair exists for seed ${seed} in this comparison.`,
    };
  }

  return { ok: true, report };
}

function projectCompareResultInput(result) {
  return {
    manifest_id: result.manifest_id,
    chunk_index: result.chunk_index,
    peer_id: result.peer_id ?? null,
    digest: result.digest ?? null,
    summary: result.summary,
  };
}

function canonicalJson(value) {
  if (value === null || typeof value !== "object") return JSON.stringify(value);
  if (Array.isArray(value)) return `[${value.map((item) => canonicalJson(item)).join(",")}]`;
  const keys = Object.keys(value).sort();
  return `{${keys.map((k) => `${JSON.stringify(k)}:${canonicalJson(value[k])}`).join(",")}}`;
}

export async function buildRoundsCompareInputsReport(
  replica,
  {
    seriesId,
    baselineRound,
    comparisonRound,
    offset = 0,
    limit = DEFAULT_COMPARE_INPUTS_LIMIT,
  } = {},
) {
  if (!Number.isInteger(offset) || offset < 0) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "offset must be a non-negative integer." },
    };
  }
  if (!isPositiveInt(limit) || limit > MAX_COMPARE_INPUTS_LIMIT) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: `limit must be an integer between 1 and ${MAX_COMPARE_INPUTS_LIMIT}.` },
    };
  }

  // Reuse buildRoundsCompareReport for exact validation, completeness, and compatibility checks.
  const compareCheck = buildRoundsCompareReport(replica, { seriesId, baselineRound, comparisonRound });
  if (!compareCheck.ok) return compareCheck;

  const experiments = replica?.experiments ?? [];
  const group = groupSeries(experiments).find((entry) => entry.id === seriesId);
  const baseEval = group.rounds.find((r) => r.round === baselineRound).evaluation;
  const compEval = group.rounds.find((r) => r.round === comparisonRound).evaluation;

  const baseSorted = [...baseEval.results]
    .sort((a, b) => a.chunk_index - b.chunk_index)
    .map(projectCompareResultInput);
  const compSorted = [...compEval.results]
    .sort((a, b) => a.chunk_index - b.chunk_index)
    .map(projectCompareResultInput);

  const fingerprintInput = canonicalJson({
    seriesId,
    baselineManifest: baseEval.manifest,
    comparisonManifest: compEval.manifest,
    baselineResults: baseSorted,
    comparisonResults: compSorted,
  });
  const observationFingerprint = await sha256(new TextEncoder().encode(fingerprintInput));

  const totalChunks = baseSorted.length;
  const baselineResults = baseSorted.slice(offset, offset + limit);
  const comparisonResults = compSorted.slice(offset, offset + limit);
  const returned = baselineResults.length;
  const hasMore = offset + returned < totalChunks;

  return {
    ok: true,
    report: {
      version: 1,
      seriesId,
      panel: compareCheck.report.panel,
      baselineRound,
      comparisonRound,
      observationFingerprint,
      manifests: {
        baseline: baseEval.manifest,
        comparison: compEval.manifest,
      },
      pagination: {
        totalChunks,
        offset,
        limit,
        returned,
        hasMore,
        nextOffset: hasMore ? offset + returned : null,
      },
      baselineResults,
      comparisonResults,
    },
  };
}

export function buildRoundProgressReport(
  replica,
  { seriesId, round } = {},
) {
  if (typeof seriesId !== "string" || !seriesId.trim()) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "seriesId must be a non-empty string." },
    };
  }
  if (!isPositiveInt(round)) {
    return {
      ok: false,
      error: { code: "BAD_ARGS", message: "round must be a positive integer." },
    };
  }

  const experiments = replica?.experiments ?? [];
  const pausedSeriesList = Array.isArray(replica?.pausedSeries) ? replica.pausedSeries : [];
  const seriesEntries = experiments.filter(
    (entry) => entry?.manifest?.series_id === seriesId && entry.manifest.eval_panel !== "final",
  );
  const seriesFound = seriesEntries.length > 0;
  const seriesPaused = pausedSeriesList.includes(seriesId) ||
    seriesEntries.some((entry) => entry?.lifecycle?.status === "paused");

  const trainEntry = seriesEntries.find(
    (entry) => entry.manifest.phase === "train" && entry.manifest.round === round,
  ) ?? null;
  const evalEntry = seriesEntries.find(
    (entry) => entry.manifest.phase === "eval" && entry.manifest.round === round,
  ) ?? null;

  const trainReissues = Array.isArray(trainEntry?.lifecycle?.reissue_chunks)
    ? [...trainEntry.lifecycle.reissue_chunks].sort((a, b) => a - b)
    : [];
  const evalReissues = Array.isArray(evalEntry?.lifecycle?.reissue_chunks)
    ? [...evalEntry.lifecycle.reissue_chunks].sort((a, b) => a - b)
    : [];

  const trainObserved = Array.isArray(trainEntry?.results) ? trainEntry.results.length : 0;
  const trainExpected = trainEntry?.manifest?.chunk_count ?? null;
  const trainLifecycleStatus = trainEntry?.lifecycle?.status ?? null;
  const trainLifecycleRevision = trainEntry?.lifecycle?.revision ?? null;
  const trainingReportPresent = Boolean(trainEntry?.training);
  const trainChunksDone = Boolean(
    trainEntry && trainExpected > 0 && trainObserved >= trainExpected && trainReissues.length === 0,
  );
  const trainComplete = Boolean(
    trainChunksDone && trainingReportPresent && trainLifecycleStatus !== "canceled",
  );

  let trainStatus = "missing";
  if (trainEntry) {
    if (trainLifecycleStatus === "canceled") trainStatus = "canceled";
    else if (trainComplete) trainStatus = "complete";
    else if (trainLifecycleStatus === "paused") trainStatus = "paused";
    else if (trainReissues.length > 0) trainStatus = "reissuing";
    else if (trainChunksDone) trainStatus = "awaiting_training_report";
    else if (trainObserved > 0) trainStatus = "in_progress";
    else trainStatus = "pending";
  }

  const evalScheduled = trainEntry
    ? (trainEntry.manifest.eval_runs ?? 0) > 0
    : (evalEntry ? true : null);
  const evalObserved = Array.isArray(evalEntry?.results) ? evalEntry.results.length : 0;
  const evalExpected = evalEntry?.manifest?.chunk_count ?? (trainEntry?.manifest?.eval_runs ?? null);
  const evalLifecycleStatus = evalEntry?.lifecycle?.status ?? null;
  const evalLifecycleRevision = evalEntry?.lifecycle?.revision ?? null;
  const evalComplete = Boolean(
    evalEntry && evalExpected > 0 && evalObserved >= evalExpected && evalReissues.length === 0 &&
    evalLifecycleStatus !== "canceled",
  );

  let evalStatus = "pending";
  if (evalScheduled === false) {
    evalStatus = "not_scheduled";
  } else if (!evalEntry) {
    evalStatus = "pending";
  } else if (evalLifecycleStatus === "canceled") {
    evalStatus = "canceled";
  } else if (evalComplete) {
    evalStatus = "complete";
  } else if (evalLifecycleStatus === "paused") {
    evalStatus = "paused";
  } else if (evalReissues.length > 0) {
    evalStatus = "reissuing";
  } else if (evalObserved > 0) {
    evalStatus = "in_progress";
  }

  const complete = Boolean(trainComplete && (evalScheduled === false || evalComplete));
  const canceled = Boolean(
    !complete && (trainLifecycleStatus === "canceled" || (evalScheduled === true && evalLifecycleStatus === "canceled")),
  );
  const paused = Boolean(
    !complete && !canceled && (seriesPaused || trainLifecycleStatus === "paused" || evalLifecycleStatus === "paused"),
  );

  let reason;
  if (complete) {
    reason = evalScheduled === false
      ? `Round ${round} completed (training reported; development evaluation disabled).`
      : `Round ${round} completed (training and development evaluation finished).`;
  } else if (canceled) {
    reason = `Round ${round} was canceled.`;
  } else if (paused) {
    reason = `Series '${seriesId}' is paused.`;
  } else if (!seriesFound) {
    reason = `Series '${seriesId}' has not been observed in the replica yet.`;
  } else if (!trainEntry) {
    reason = `Waiting for round ${round} training manifest to be published.`;
  } else if (trainReissues.length > 0) {
    reason = `Round ${round} training has pending chunk reissues (${trainReissues.join(", ")}).`;
  } else if (!trainChunksDone) {
    reason = `Round ${round} training in progress (${trainObserved}/${trainExpected} chunks).`;
  } else if (!trainingReportPresent) {
    reason = `Round ${round} training chunks complete (${trainObserved}/${trainExpected}); awaiting signed training report.`;
  } else if (evalScheduled && !evalEntry) {
    reason = `Round ${round} trained; awaiting development evaluation manifest.`;
  } else if (evalReissues.length > 0) {
    reason = `Round ${round} evaluation has pending chunk reissues (${evalReissues.join(", ")}).`;
  } else {
    reason = `Round ${round} development evaluation in progress (${evalObserved}/${evalExpected} chunks).`;
  }

  const lastActivityAt = maxTimestamp([
    trainEntry?.manifest?.created_at,
    trainEntry?.training?.completed_at,
    evalEntry?.manifest?.created_at,
  ]);

  const progressKey = JSON.stringify([
    Boolean(trainEntry),
    trainObserved,
    trainReissues,
    trainingReportPresent,
    trainLifecycleStatus,
    trainLifecycleRevision,
    Boolean(evalEntry),
    evalObserved,
    evalReissues,
    evalLifecycleStatus,
    evalLifecycleRevision,
  ]);

  return {
    ok: true,
    report: {
      progress: {
        seriesId,
        round,
        seriesFound,
        seriesPaused,
        complete,
        paused,
        canceled,
        reason,
        lastActivityAt,
        progressKey,
        manifestIds: {
          train: trainEntry?.manifest?.id ?? null,
          eval: evalEntry?.manifest?.id ?? null,
        },
        train: {
          present: Boolean(trainEntry),
          manifestId: trainEntry?.manifest?.id ?? null,
          status: trainStatus,
          chunksObserved: trainObserved,
          chunksExpected: trainExpected,
          reissueChunks: trainReissues,
          trainingReportPresent,
          trainingCompletedAt: toTimestamp(trainEntry?.training?.completed_at),
          lifecycleStatus: trainLifecycleStatus,
          lifecycleRevision: trainLifecycleRevision,
          createdAt: toTimestamp(trainEntry?.manifest?.created_at),
        },
        evaluation: {
          scheduled: evalScheduled,
          present: Boolean(evalEntry),
          manifestId: evalEntry?.manifest?.id ?? null,
          status: evalStatus,
          chunksObserved: evalObserved,
          chunksExpected: evalExpected,
          reissueChunks: evalReissues,
          lifecycleStatus: evalLifecycleStatus,
          lifecycleRevision: evalLifecycleRevision,
          createdAt: toTimestamp(evalEntry?.manifest?.created_at),
        },
      },
    },
  };
}
