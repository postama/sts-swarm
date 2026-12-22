import { campaignCharacters, finalEvalId, maxSeriesRounds, roundId, wireMessage } from "../../web/protocol.mjs";
import { defaultArchitecture } from "../../web/tactical_schema.mjs";

export function launchWorkload(rounds, runs, evaluation) {
  if (![rounds, runs, evaluation].every(Number.isSafeInteger) || rounds < 1 || runs < 1 || evaluation < 0) return;
  const training = rounds * runs;
  const heldOut = rounds * evaluation;
  return { training, heldOut, total: training + heldOut };
}

function rangesOverlap(aStart, aEnd, bStart, bEnd) {
  return aStart <= bEnd && aEnd >= bStart;
}

function mergeContiguousRanges(seriesId, upToRound, roundRanges) {
  const sorted = [...roundRanges].sort((a, b) => a.start - b.start);
  const merged = [];
  for (const range of sorted) {
    const previous = merged.at(-1);
    if (previous && range.start <= previous.end + 1) {
      previous.end = Math.max(previous.end, range.end);
    } else {
      merged.push({ seriesId, upToRound, start: range.start, end: range.end });
    }
  }
  return merged;
}

export function collectAncestorTrainingRanges(parentModelRevision, experiments = []) {
  if (!parentModelRevision) return { ranges: [], complete: true, missing: [] };
  const producers = new Map();
  const freshInitials = new Set();
  for (const run of experiments) {
    const manifest = run?.manifest;
    if (!manifest || manifest.phase !== "train") continue;
    if (manifest.round === 1 && manifest.launch_mode === "fresh" && manifest.model_revision) {
      freshInitials.add(manifest.model_revision);
    }
    const produced = run.training?.model_revision;
    if (produced && !producers.has(produced)) producers.set(produced, run);
  }

  const perSeries = new Map();
  const seriesOrder = [];
  const missing = [];
  const visited = new Set();
  let complete = true;
  let currentRevision = parentModelRevision;

  while (currentRevision) {
    if (visited.has(currentRevision)) {
      complete = false;
      missing.push({ kind: "cycle", revision: currentRevision });
      break;
    }
    visited.add(currentRevision);
    const producer = producers.get(currentRevision);
    if (!producer) {
      if (freshInitials.has(currentRevision)) break;
      complete = false;
      missing.push({ kind: "missing_checkpoint", revision: currentRevision });
      break;
    }
    const {
      series_id: seriesId, round, start_seed, chunk_count, model_revision,
      launch_mode, parent_model_revision,
    } = producer.manifest;
    let bucket = perSeries.get(seriesId);
    if (!bucket) {
      bucket = { upToRound: round, roundRanges: [] };
      perSeries.set(seriesId, bucket);
      seriesOrder.push(seriesId);
    } else {
      bucket.upToRound = Math.max(bucket.upToRound, round);
    }
    bucket.roundRanges.push({ start: start_seed, end: start_seed + chunk_count - 1 });

    if (round > 1) {
      if (!model_revision) {
        complete = false;
        missing.push({ kind: "missing_checkpoint", revision: null });
        break;
      }
      currentRevision = model_revision;
      continue;
    }

    if (launch_mode === "fresh") break;
    if (launch_mode === "resume" && parent_model_revision) {
      if (model_revision && model_revision !== parent_model_revision) {
        complete = false;
        missing.push({ kind: "missing_checkpoint", revision: model_revision });
        break;
      }
      currentRevision = parent_model_revision;
      continue;
    }
    complete = false;
    missing.push({ kind: "historical_ancestor", seriesId });
    break;
  }

  const ranges = [];
  for (const seriesId of seriesOrder) {
    const { upToRound, roundRanges } = perSeries.get(seriesId);
    ranges.push(...mergeContiguousRanges(seriesId, upToRound, roundRanges));
  }
  return { ranges, complete, missing };
}

export function heldOutSeedCoverage(config, experiments = []) {
  const {
    start_seed, chunk_count, rounds, round = 1, eval_runs = 0, eval_start_seed,
    launch_mode, parent_model_revision,
  } = config;
  const ownStart = start_seed - chunk_count * (round - 1);
  const ownEnd = ownStart + (chunk_count * rounds - 1);
  const ownRange = Number.isSafeInteger(ownStart) && ownStart >= 0 && Number.isSafeInteger(ownEnd)
    ? { start: ownStart, end: ownEnd }
    : null;

  let ancestorRanges = [];
  let ancestryComplete = true;
  let missing = [];
  if (launch_mode === "resume" || parent_model_revision) {
    const ancestry = collectAncestorTrainingRanges(parent_model_revision, experiments);
    ancestorRanges = ancestry.ranges;
    ancestryComplete = ancestry.complete;
    missing = ancestry.missing;
  } else if (launch_mode !== "fresh") {
    ancestryComplete = false;
    missing = [{ kind: "historical_launch" }];
  }

  if (!eval_runs) {
    return {
      status: "disabled", ownRange, evalRange: null, overlaps: [],
      ancestorRanges, ancestryComplete, missing,
    };
  }

  const evalEnd = eval_start_seed + (eval_runs - 1);
  const evalRange = Number.isSafeInteger(eval_start_seed) && eval_start_seed >= 0 && Number.isSafeInteger(evalEnd)
    ? { start: eval_start_seed, end: evalEnd }
    : null;
  const overlaps = [];
  if (evalRange && ownRange && rangesOverlap(evalRange.start, evalRange.end, ownRange.start, ownRange.end)) {
    overlaps.push({ source: "self", start: ownRange.start, end: ownRange.end });
  }
  if (evalRange) {
    for (const ancestor of ancestorRanges) {
      if (rangesOverlap(evalRange.start, evalRange.end, ancestor.start, ancestor.end)) {
        overlaps.push({ source: "ancestor", ...ancestor });
      }
    }
  }
  const status = overlaps.length ? "overlap" : ancestryComplete ? "disjoint" : "unknown";
  return { status, ownRange, evalRange, overlaps, ancestorRanges, ancestryComplete, missing };
}

export function launchIssue(config, experiments = []) {
  const {
    start_seed, chunk_count, rounds, round = 1, width, heads, eval_runs, eval_start_seed,
    launch_mode, init_seed, parent_model_revision,
  } = config;
  if (launch_mode === "fresh" && (!Number.isSafeInteger(init_seed) || init_seed < 0)) {
    return ["init-seed", "Enter a non-negative whole number for the initialization seed."];
  }
  if (launch_mode === "resume" && !parent_model_revision) {
    return ["starting", "Choose a learned checkpoint to resume."];
  }
  const firstTraining = start_seed - chunk_count * (round - 1);
  const lastTraining = firstTraining + (chunk_count * rounds - 1);
  if (!Number.isSafeInteger(firstTraining) || firstTraining < 0 || !Number.isSafeInteger(lastTraining)) {
    return ["seed", "Lower the training start seed, runs per round, or number of rounds so every seed is in range."];
  }
  if (width % heads !== 0) return ["heads", "Heads must divide Width evenly."];
  if (eval_runs) {
    const lastEvaluation = eval_start_seed + (eval_runs - 1);
    if (!Number.isSafeInteger(lastEvaluation)) {
      return ["eval-start-seed", "Lower the evaluation start seed or run count so every seed is in range."];
    }
    const coverage = heldOutSeedCoverage({ ...config, launch_mode: launch_mode ?? "fresh" }, experiments);
    if (coverage.status === "overlap") {
      const overlap = coverage.overlaps[0];
      if (overlap.source === "self") {
        return ["eval-start-seed", `Evaluation seeds must be outside the training range (${overlap.start}–${overlap.end}).`];
      }
      return [
        "eval-start-seed",
        `Evaluation seeds overlap ancestor training seeds (${overlap.start}–${overlap.end} from ${overlap.seriesId}).`,
      ];
    }
  }
}

export const DEFAULT_PREVIEW_SCHEDULE_LIMIT = 20;
export const MAX_PREVIEW_SCHEDULE_LIMIT = 50;

export function resolveLaunchProposal({
  config,
  revisions = [],
  learnedModels = new Map(),
  experiments = [],
  strictResumeArchitecture = false,
  requireConcreteCheckpoint = false,
}) {
  const {
    rounds, starting, launch_mode: explicitMode, init_seed: explicitInitSeed,
    parent_model_revision: explicitParent, ...fields
  } = config ?? {};
  const launchMode = explicitMode ?? (starting === "fresh" ? "fresh" : "resume");
  const settings = {
    ascension: 0, learning_rate: 0.003, eval_runs: 8, eval_start_seed: 1_000_000,
    character: "all", strategic_replay_rounds: 1, tactical_replay_rounds: 3,
    ...fields, workload: "campaign_self_play", chunk_size: 1,
  };
  if (Object.hasOwn(settings, "label")) settings.label = settings.label.trim();

  let architecture = {
    width: fields.width ?? defaultArchitecture.width,
    heads: fields.heads ?? defaultArchitecture.heads,
    layers: fields.layers ?? defaultArchitecture.layers,
  };
  let provenance;
  let target = null;
  let checkpointSource;
  let requestedStarting = null;

  if (launchMode === "fresh") {
    const init_seed = explicitInitSeed;
    const problem = launchIssue({ ...settings, ...architecture, rounds, launch_mode: "fresh", init_seed }, experiments);
    if (problem) {
      const err = new Error(problem[1]);
      err.field = problem[0];
      throw err;
    }
    provenance = { launch_mode: "fresh", optimizer_state: "fresh", init_seed };
    checkpointSource = "fresh";
  } else if (launchMode === "resume") {
    requestedStarting = starting ?? explicitParent ?? null;
    if (requireConcreteCheckpoint && requestedStarting === "latest") {
      const err = new Error("Resumed launch requires a concrete 64-hex checkpoint revision; 'latest' is only allowed in preview.");
      err.field = "starting";
      err.code = "CONCRETE_CHECKPOINT_REQUIRED";
      throw err;
    }
    target = starting === "latest"
      ? revisions[0] ?? null
      : learnedModels.get(requestedStarting) ?? revisions.find(({ digest }) => digest === requestedStarting) ?? null;
    if (!target) {
      const err = new Error(
        starting === "latest"
          ? "No learned checkpoints are available in the current replica to resolve 'latest'."
          : "Choose a learned revision.",
      );
      err.field = "starting";
      err.code = "CHECKPOINT_UNAVAILABLE";
      throw err;
    }
    if (strictResumeArchitecture) {
      for (const key of ["width", "layers", "heads"]) {
        if (config?.[key] !== undefined && config[key] !== target[key]) {
          const err = new Error(
            `Resumed launch cannot override ${key} (${config[key]}); checkpoint ${target.digest.slice(0, 8)} pins ${target.width}x${target.layers}x${target.heads}.`,
          );
          err.field = key;
          err.code = "ARCHITECTURE_MISMATCH";
          throw err;
        }
      }
    }
    architecture = { width: target.width, heads: target.heads, layers: target.layers };
    const problem = launchIssue({
      ...settings, ...architecture, rounds, launch_mode: "resume", parent_model_revision: target.digest,
    }, experiments);
    if (problem) {
      const err = new Error(problem[1]);
      err.field = problem[0];
      throw err;
    }
    provenance = { launch_mode: "resume", optimizer_state: "restored", parent_model_revision: target.digest };
    checkpointSource = starting === "latest" ? "latest" : "explicit";
  } else {
    const err = new Error("Choose either fresh weights or a checkpoint to resume.");
    err.field = "launch-mode";
    throw err;
  }

  const workload = launchWorkload(rounds, settings.chunk_count, settings.eval_runs);
  const seedCoverage = heldOutSeedCoverage({
    ...settings,
    ...architecture,
    rounds,
    ...provenance,
  }, experiments);

  return {
    launchMode,
    rounds,
    settings,
    architecture,
    provenance,
    target,
    checkpointSource,
    requestedStarting,
    workload,
    seedCoverage,
  };
}

export async function prepareLaunchManifest({
  config, id, engineVersion, revisions = [], learnedModels = new Map(), experiments = [],
  createFreshCheckpoint, loadLearnedCheckpoint,
  strictResumeArchitecture = false, requireConcreteCheckpoint = false,
}) {
  const proposal = resolveLaunchProposal({
    config, revisions, learnedModels, experiments, strictResumeArchitecture, requireConcreteCheckpoint,
  });
  let model_revision;

  if (proposal.launchMode === "fresh") {
    model_revision = await createFreshCheckpoint(proposal.provenance.init_seed, proposal.architecture);
  } else {
    await loadLearnedCheckpoint(proposal.target);
    model_revision = proposal.target.digest;
  }

  return {
    ...proposal.settings, ...proposal.architecture, ...proposal.provenance,
    id: roundId(id, 1), engine_version: engineVersion, round: 1, rounds: proposal.rounds, series_id: id,
    phase: "train", model_revision,
  };
}

function buildRoundScheduleEntry(round, startSeed, chunkCount, evalRuns, evalStartSeed) {
  const trainStart = startSeed + chunkCount * (round - 1);
  const trainEnd = trainStart + chunkCount - 1;
  return {
    round,
    train: { startSeed: trainStart, endSeed: trainEnd, runs: chunkCount },
    eval: evalRuns > 0
      ? { startSeed: evalStartSeed, endSeed: evalStartSeed + evalRuns - 1, runs: evalRuns }
      : null,
  };
}

export function buildLaunchPreview({
  config,
  revisions = [],
  learnedModels = new Map(),
  experiments = [],
  scheduleLimit = DEFAULT_PREVIEW_SCHEDULE_LIMIT,
  observation = null,
}) {
  const limit = Number.isInteger(scheduleLimit) && scheduleLimit >= 1
    ? Math.min(scheduleLimit, MAX_PREVIEW_SCHEDULE_LIMIT)
    : DEFAULT_PREVIEW_SCHEDULE_LIMIT;

  const proposal = resolveLaunchProposal({
    config, revisions, learnedModels, experiments, strictResumeArchitecture: true,
  });
  const { settings, architecture, provenance, target, checkpointSource, requestedStarting, rounds, workload, seedCoverage } = proposal;

  const evalEnabled = settings.eval_runs > 0;
  const trainingRange = {
    start: settings.start_seed,
    end: settings.start_seed + settings.chunk_count * rounds - 1,
  };
  const heldOutRange = evalEnabled
    ? { start: settings.eval_start_seed, end: settings.eval_start_seed + settings.eval_runs - 1 }
    : null;

  const summarized = rounds > limit;
  const scheduleRounds = [];
  let omittedRange = null;
  let omittedRounds = 0;
  if (!summarized) {
    for (let r = 1; r <= rounds; r++) {
      scheduleRounds.push(
        buildRoundScheduleEntry(r, settings.start_seed, settings.chunk_count, settings.eval_runs, settings.eval_start_seed),
      );
    }
  } else {
    const headCount = Math.ceil(limit / 2);
    const tailCount = Math.floor(limit / 2);
    for (let r = 1; r <= headCount; r++) {
      scheduleRounds.push(
        buildRoundScheduleEntry(r, settings.start_seed, settings.chunk_count, settings.eval_runs, settings.eval_start_seed),
      );
    }
    const tailStart = rounds - tailCount + 1;
    omittedRange = { startRound: headCount + 1, endRound: tailStart - 1 };
    omittedRounds = tailStart - headCount - 1;
    for (let r = tailStart; r <= rounds; r++) {
      scheduleRounds.push(
        buildRoundScheduleEntry(r, settings.start_seed, settings.chunk_count, settings.eval_runs, settings.eval_start_seed),
      );
    }
  }

  const warnings = [];
  if (seedCoverage.status === "unknown" || !seedCoverage.ancestryComplete) {
    warnings.push({
      code: "INCOMPLETE_ANCESTRY",
      message: "Checkpoint lineage is incomplete in the current replica; only known ancestor training ranges could be checked for overlap.",
    });
  }
  if (proposal.launchMode === "resume") {
    warnings.push({
      code: "CHECKPOINT_BYTES_NOT_VERIFIED",
      message: "Preview resolves checkpoint metadata only and does not fetch or verify checkpoint bytes; launch must verify availability before publishing.",
    });
  }
  if (observation) {
    if (observation.replicaState === "cached_offline" || observation.connectionState === "disconnected" || observation.connectionState === "connecting") {
      warnings.push({
        code: "OFFLINE_CACHED_OBSERVATION",
        message: "Preview was resolved against a disconnected or cached offline replica; revalidate against a synced swarm before launching.",
      });
    } else if (observation.connectionState !== "synced" || observation.applyingSync) {
      warnings.push({
        code: "PARTIAL_OBSERVATION",
        message: "Replica observation may be partial or still syncing; revalidate against current swarm state before launching.",
      });
    }
  }

  return {
    valid: true,
    published: false,
    publishAuthorized: false,
    revalidationRequired: true,
    seriesId: null,
    modelRevision: null,
    resolved: {
      character: settings.character,
      ascension: settings.ascension,
      label: Object.hasOwn(settings, "label") && settings.label ? settings.label : null,
      launchMode: provenance.launch_mode,
      optimizerState: provenance.optimizer_state,
      initSeed: provenance.launch_mode === "fresh" ? provenance.init_seed : null,
      parentModelRevision: provenance.launch_mode === "resume" ? provenance.parent_model_revision : null,
      architecture: { ...architecture },
      learningRate: settings.learning_rate,
      simulations: settings.simulations,
      runsPerRound: settings.chunk_count,
      chunkSize: settings.chunk_size,
      rounds,
      replay: {
        strategicReplayRounds: settings.strategic_replay_rounds,
        tacticalReplayRounds: settings.tactical_replay_rounds,
      },
      evaluation: {
        enabled: evalEnabled,
        evalRuns: settings.eval_runs,
        evalStartSeed: evalEnabled ? settings.eval_start_seed : null,
        reuseSchedule: evalEnabled ? "same_seeds_each_round" : "disabled",
      },
    },
    checkpoint: proposal.launchMode === "fresh"
      ? {
        mode: "fresh",
        source: checkpointSource,
        initSeed: provenance.init_seed,
        revision: null,
        bytesVerifiedAvailable: false,
      }
      : {
        mode: "resume",
        requested: requestedStarting,
        source: checkpointSource,
        revision: target.digest,
        seriesId: target.series ?? null,
        round: target.round ?? null,
        step: target.step ?? null,
        strategicStep: target.strategicStep ?? null,
        architecture: { width: target.width, layers: target.layers, heads: target.heads },
        bytesVerifiedAvailable: false,
      },
    workload: {
      trainingRuns: workload.training,
      heldOutRuns: workload.heldOut,
      totalRuns: workload.total,
      simulationsPerDecision: settings.simulations,
      rounds,
      runsPerRound: settings.chunk_count,
      evalRunsPerRound: settings.eval_runs,
    },
    schedule: {
      trainingRange,
      heldOutRange,
      heldOutReuse: evalEnabled ? "same_seeds_each_round" : "disabled",
      roundsTotal: rounds,
      returned: scheduleRounds.length,
      summarized,
      omittedRounds,
      omittedRange,
      rounds: scheduleRounds,
    },
    seedCoverage: {
      status: seedCoverage.status,
      ancestryComplete: seedCoverage.ancestryComplete,
      ownRange: seedCoverage.ownRange,
      evalRange: seedCoverage.evalRange,
      overlaps: seedCoverage.overlaps,
      ancestorRanges: seedCoverage.ancestorRanges,
      missing: seedCoverage.missing,
    },
    warnings,
  };
}

export function prepareExtensionManifest(
  lastManifest, lastTraining, extraRounds, experiments = [], reservedFinalPanel = null,
) {
  if (!Number.isSafeInteger(extraRounds) || extraRounds < 1) {
    throw new Error("Enter a positive whole number of rounds.");
  }
  const { type, protocol_version, room, signature, created_at, ...fields } = lastManifest;
  const { series_id: seriesId, round, start_seed, chunk_count } = fields;
  const rounds = round + extraRounds;
  if (rounds > maxSeriesRounds) throw new Error(`A series can have at most ${maxSeriesRounds} rounds.`);
  const next = {
    ...fields,
    id: roundId(seriesId, round + 1),
    round: round + 1,
    rounds,
    start_seed: start_seed + chunk_count,
    model_revision: lastTraining.model_revision,
  };
  const problem = launchIssue(next, experiments);
  if (problem) throw new Error(problem[1]);
  const firstTraining = next.start_seed - next.chunk_count * (next.round - 1);
  const lastTrainingSeed = firstTraining + (next.chunk_count * next.rounds - 1);
  const protectedPanels = [];
  const panel = reservedFinalPanel?.panel;
  if (panel && Number.isSafeInteger(panel.start_seed) && Number.isSafeInteger(panel.eval_runs) && panel.eval_runs > 0) {
    protectedPanels.push({
      label: "reserved final panel",
      start: panel.start_seed,
      end: panel.start_seed + (panel.eval_runs - 1),
    });
  }
  for (const run of experiments) {
    const manifest = run?.manifest;
    if (!manifest || manifest.series_id !== seriesId || manifest.phase !== "eval" || manifest.eval_panel !== "final") {
      continue;
    }
    const start = manifest.eval_start_seed ?? manifest.start_seed;
    const count = manifest.eval_runs ?? manifest.chunk_count;
    if (Number.isSafeInteger(start) && Number.isSafeInteger(count) && count > 0) {
      protectedPanels.push({
        label: `published final panel (${manifest.eval_role ?? "final"})`,
        start,
        end: start + (count - 1),
      });
    }
  }
  for (const reserved of protectedPanels) {
    if (rangesOverlap(firstTraining, lastTrainingSeed, reserved.start, reserved.end)) {
      throw new Error(
        `Extended training seeds (${firstTraining}–${lastTrainingSeed}) would overlap the ${reserved.label} (${reserved.start}–${reserved.end}).`,
      );
    }
  }
  try {
    wireMessage("manifest", { ...next, room, signature, created_at });
  } catch {
    throw new Error("The extended training seeds must stay in range and disjoint from the evaluation seeds.");
  }
  return next;
}

function seriesSeedInfo(seriesId, experiments = []) {
  const trainRuns = experiments
    .filter((run) => run?.manifest?.series_id === seriesId && run.manifest.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round);
  const round1 = trainRuns.find(({ manifest }) => manifest.round === 1)?.manifest;
  const latestTrain = trainRuns.at(-1)?.manifest;
  const source = round1 ?? latestTrain;
  if (!source) {
    return {
      trainRanges: [],
      devRange: null,
      seriesAncestry: { ranges: [], complete: false, missing: [{ kind: "missing_series", seriesId }] },
    };
  }

  const rawRanges = [];
  if (latestTrain &&
      Number.isSafeInteger(latestTrain.start_seed) &&
      Number.isSafeInteger(latestTrain.chunk_count) &&
      Number.isSafeInteger(latestTrain.rounds)) {
    const ownStart = latestTrain.start_seed - latestTrain.chunk_count * (latestTrain.round - 1);
    const ownEnd = ownStart + (latestTrain.chunk_count * latestTrain.rounds - 1);
    if (Number.isSafeInteger(ownStart) && ownStart >= 0 && Number.isSafeInteger(ownEnd)) {
      rawRanges.push({ start: ownStart, end: ownEnd });
    }
  }
  for (const { manifest } of trainRuns) {
    const start = manifest.start_seed;
    const end = start + (manifest.chunk_count - 1);
    if (Number.isSafeInteger(start) && start >= 0 && Number.isSafeInteger(end)) {
      rawRanges.push({ start, end });
    }
  }
  const trainRanges = mergeContiguousRanges(seriesId, latestTrain?.rounds ?? 0, rawRanges);

  const devRuns = latestTrain?.eval_runs ?? source.eval_runs ?? 0;
  const devStart = latestTrain?.eval_start_seed ?? source.eval_start_seed;
  const devRange = devRuns > 0 && Number.isSafeInteger(devStart) && devStart >= 0 &&
      Number.isSafeInteger(devStart + (devRuns - 1))
    ? { start: devStart, end: devStart + (devRuns - 1) }
    : null;

  let seriesAncestry;
  if (source.launch_mode === "resume" || source.parent_model_revision) {
    seriesAncestry = collectAncestorTrainingRanges(source.parent_model_revision, experiments);
  } else if (source.launch_mode === "fresh") {
    seriesAncestry = { ranges: [], complete: true, missing: [] };
  } else {
    seriesAncestry = { ranges: [], complete: false, missing: [{ kind: "historical_launch", seriesId }] };
  }
  return { trainRanges, devRange, seriesAncestry, source, latestTrain };
}

export function finalPanelCoverage(seriesId, panelConfig, experiments = [], checkpoints = {}) {
  const { start_seed, eval_runs } = panelConfig ?? {};
  const endSeed = start_seed + (eval_runs - 1);
  const panelRange = Number.isSafeInteger(start_seed) && start_seed >= 0 &&
      Number.isSafeInteger(eval_runs) && eval_runs >= 1 && Number.isSafeInteger(endSeed)
    ? { start: start_seed, end: endSeed }
    : null;

  const { trainRanges, devRange, seriesAncestry } = seriesSeedInfo(seriesId, experiments);
  const baselineAncestry = checkpoints.baseline
    ? collectAncestorTrainingRanges(checkpoints.baseline, experiments)
    : { ranges: [], complete: true, missing: [] };
  const candidateAncestry = checkpoints.candidate
    ? collectAncestorTrainingRanges(checkpoints.candidate, experiments)
    : { ranges: [], complete: true, missing: [] };

  const overlaps = [];
  if (panelRange) {
    if (devRange && rangesOverlap(panelRange.start, panelRange.end, devRange.start, devRange.end)) {
      overlaps.push({ source: "development", start: devRange.start, end: devRange.end });
    }
    for (const range of trainRanges) {
      if (rangesOverlap(panelRange.start, panelRange.end, range.start, range.end)) {
        overlaps.push({ source: "self", start: range.start, end: range.end, seriesId });
      }
    }
    for (const [source, ancestry] of [
      ["series_ancestor", seriesAncestry],
      ["baseline_ancestor", baselineAncestry],
      ["candidate_ancestor", candidateAncestry],
    ]) {
      for (const range of ancestry.ranges) {
        if (rangesOverlap(panelRange.start, panelRange.end, range.start, range.end)) {
          overlaps.push({ source, ...range });
        }
      }
    }
  }

  const ancestryComplete = seriesAncestry.complete && baselineAncestry.complete && candidateAncestry.complete;
  const status = !panelRange ? "invalid" : overlaps.length ? "overlap" : ancestryComplete ? "disjoint" : "unknown";
  return {
    status,
    panelRange,
    devRange,
    trainRanges,
    overlaps,
    ancestryComplete,
    series: seriesAncestry,
    baseline: baselineAncestry,
    candidate: candidateAncestry,
  };
}

export function finalPanelIssue(seriesId, panelConfig, experiments = [], checkpoints = {}) {
  const { start_seed, eval_runs, simulations, character, ascension } = panelConfig ?? {};
  if (!Number.isSafeInteger(eval_runs) || eval_runs < 1 || eval_runs > 256) {
    return ["final-eval-runs", "Enter between 1 and 256 runs for the final panel."];
  }
  if (!Number.isSafeInteger(start_seed) || start_seed < 0 || !Number.isSafeInteger(start_seed + (eval_runs - 1))) {
    return ["final-start-seed", "Enter a valid non-negative start seed so every final seed is in range."];
  }
  if (!Number.isInteger(simulations) || simulations < 1 || simulations > 64) {
    return ["final-simulations", "Enter between 1 and 64 MCTS simulations."];
  }
  if (!Number.isInteger(ascension) || ascension < 0 || ascension > 13) {
    return ["final-ascension", "Enter an Ascension level between 0 and 13."];
  }
  if (character !== "all" && !campaignCharacters.includes(character)) {
    return ["final-character", "Choose a valid character setting for the final panel."];
  }
  const coverage = finalPanelCoverage(seriesId, panelConfig, experiments, checkpoints);
  if (coverage.status === "overlap") {
    const overlap = coverage.overlaps[0];
    if (overlap.source === "development") {
      return [
        "final-start-seed",
        `Final panel seeds must be disjoint from the development panel (${overlap.start}–${overlap.end}).`,
      ];
    }
    if (overlap.source === "self") {
      return [
        "final-start-seed",
        `Final panel seeds must be outside the series training range (${overlap.start}–${overlap.end}).`,
      ];
    }
    const label = overlap.source === "baseline_ancestor"
      ? "baseline checkpoint ancestor"
      : overlap.source === "candidate_ancestor"
        ? "candidate checkpoint ancestor"
        : "series ancestor";
    return [
      "final-start-seed",
      `Final panel seeds overlap ${label} training seeds (${overlap.start}–${overlap.end} from ${overlap.seriesId}).`,
    ];
  }
}

export function suggestedFinalStartSeed(seriesId, evalRuns = 8, experiments = []) {
  const candidate = 2_000_000;
  const coverage = finalPanelCoverage(seriesId, { start_seed: candidate, eval_runs: evalRuns }, experiments);
  if (coverage.status !== "overlap") return candidate;
  const maxEnd = Math.max(
    candidate,
    coverage.devRange?.end ?? -1,
    ...coverage.trainRanges.map((r) => r.end),
    ...coverage.series.ranges.map((r) => r.end),
  );
  return maxEnd + 1;
}

export function compatibleFinalCheckpoints(seriesManifest, experiments = [], learnedModels = []) {
  if (!seriesManifest) return [];
  const { width, layers, heads, series_id: currentSeries } = seriesManifest;
  const byDigest = new Map();

  for (const run of experiments) {
    const m = run?.manifest;
    if (!m || m.phase !== "train" || m.round !== 1 || m.launch_mode !== "fresh") continue;
    if (m.width !== width || m.layers !== layers || m.heads !== heads) continue;
    if (!byDigest.has(m.model_revision)) {
      byDigest.set(m.model_revision, {
        model_revision: m.model_revision,
        series_id: m.series_id,
        round: 0,
        source: "initial",
        label: m.series_id === currentSeries
          ? `Initial fresh weights (${m.model_revision.slice(0, 8)})`
          : `Initial fresh weights · ${m.series_id.slice(-8)} (${m.model_revision.slice(0, 8)})`,
        width: m.width,
        layers: m.layers,
        heads: m.heads,
        step: 0,
        strategicStep: 0,
      });
    }
  }

  for (const rev of learnedModels) {
    if (rev.width !== width || rev.layers !== layers || rev.heads !== heads) continue;
    if (!byDigest.has(rev.digest)) {
      byDigest.set(rev.digest, {
        model_revision: rev.digest,
        series_id: rev.series,
        round: rev.round,
        source: "trained",
        label: rev.series === currentSeries
          ? `Round ${rev.round} (${rev.digest.slice(0, 8)})`
          : `Round ${rev.round} · ${rev.series.slice(-8)} (${rev.digest.slice(0, 8)})`,
        width: rev.width,
        layers: rev.layers,
        heads: rev.heads,
        step: rev.step,
        strategicStep: rev.strategicStep,
      });
    }
  }

  return [...byDigest.values()].sort((a, b) =>
    Number(b.series_id === currentSeries) - Number(a.series_id === currentSeries) ||
    b.series_id.localeCompare(a.series_id) ||
    a.round - b.round);
}

export function prepareFinalEvalManifests({ seriesManifest, panel, baseline, candidate, engineVersion }) {
  const shared = {
    series_id: seriesManifest.series_id,
    round: 1,
    rounds: 1,
    phase: "eval",
    eval_panel: "final",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: panel.eval_runs,
    start_seed: panel.start_seed,
    eval_start_seed: panel.start_seed,
    eval_runs: panel.eval_runs,
    simulations: panel.simulations,
    character: panel.character,
    ascension: panel.ascension,
    width: baseline.width,
    layers: baseline.layers,
    heads: baseline.heads,
    learning_rate: seriesManifest.learning_rate,
    strategic_replay_rounds: seriesManifest.strategic_replay_rounds ?? 1,
    tactical_replay_rounds: seriesManifest.tactical_replay_rounds ?? 3,
    engine_version: engineVersion,
    ...(seriesManifest.label ? { label: seriesManifest.label } : {}),
  };
  return {
    baseline: {
      ...shared,
      id: finalEvalId(seriesManifest.series_id, "baseline"),
      eval_role: "baseline",
      model_revision: baseline.model_revision,
    },
    candidate: {
      ...shared,
      id: finalEvalId(seriesManifest.series_id, "candidate"),
      eval_role: "candidate",
      model_revision: candidate.model_revision,
    },
  };
}

const finalManifestCompareKeys = [
  "series_id", "phase", "eval_panel", "eval_role", "model_revision",
  "start_seed", "eval_start_seed", "eval_runs", "chunk_count",
  "simulations", "character", "ascension", "width", "layers", "heads", "engine_version",
];

export function finalManifestMatches(existing, expected) {
  return finalManifestCompareKeys.every((key) => existing?.[key] === expected?.[key]);
}

export function finalPanelConflict(record, baselineEntry, candidateEntry) {
  const comparison = record?.comparison;
  const panel = record?.panel;
  if (!comparison || !panel) return null;
  const mismatched = [];
  for (const [role, entry] of [["baseline", baselineEntry], ["candidate", candidateEntry]]) {
    const manifest = entry?.manifest ?? entry;
    if (!manifest) continue;
    const expected = comparison[role];
    const matches =
      manifest.series_id === record.series_id &&
      manifest.phase === "eval" &&
      manifest.eval_panel === "final" &&
      manifest.eval_role === role &&
      manifest.model_revision === expected?.model_revision &&
      manifest.start_seed === panel.start_seed &&
      manifest.eval_start_seed === panel.start_seed &&
      manifest.eval_runs === panel.eval_runs &&
      manifest.chunk_count === panel.eval_runs &&
      manifest.simulations === panel.simulations &&
      manifest.character === panel.character &&
      manifest.ascension === panel.ascension &&
      manifest.width === expected?.width &&
      manifest.layers === expected?.layers &&
      manifest.heads === expected?.heads;
    if (!matches) mismatched.push(role);
  }
  if (!mismatched.length) return null;
  return `Final ${mismatched.join(" and ")} manifest conflicts with the frozen final comparison.`;
}

export function planFinalReconciliation(record, seriesManifest, existingByRole = {}, engineVersion) {
  const comparison = record?.comparison;
  if (!comparison || !seriesManifest) {
    return { status: "idle", conflicts: [], toPublish: [], error: null };
  }
  const manifests = prepareFinalEvalManifests({
    seriesManifest,
    panel: record.panel,
    baseline: comparison.baseline,
    candidate: comparison.candidate,
    engineVersion,
  });
  const conflicts = [];
  for (const role of ["baseline", "candidate"]) {
    const expected = manifests[role];
    const existing = existingByRole[role]?.manifest ?? existingByRole[role];
    if (existing && !finalManifestMatches(existing, expected)) {
      conflicts.push({ role, manifestId: expected.id, existing, expected });
    }
  }
  if (conflicts.length) {
    const roles = conflicts.map(({ role }) => role).join(" and ");
    return {
      status: "conflict",
      conflicts,
      toPublish: [],
      error: `Final ${roles} manifest conflicts with the frozen final comparison.`,
    };
  }
  const toPublish = [];
  for (const role of ["baseline", "candidate"]) {
    const expected = manifests[role];
    const existing = existingByRole[role]?.manifest ?? existingByRole[role];
    if (!existing) toPublish.push({ role, manifest: expected });
  }
  return {
    status: toPublish.length ? "publish" : "synced",
    conflicts: [],
    toPublish,
    error: null,
  };
}
