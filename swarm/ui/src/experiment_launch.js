import { maxSeriesRounds, roundId, wireMessage } from "../../web/protocol.mjs";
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
  for (const run of experiments) {
    const manifest = run?.manifest;
    if (!manifest || manifest.phase !== "train") continue;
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

export async function prepareLaunchManifest({
  config, id, engineVersion, revisions = [], learnedModels = new Map(), experiments = [],
  createFreshCheckpoint, loadLearnedCheckpoint,
}) {
  const {
    rounds, starting, launch_mode: explicitMode, init_seed: explicitInitSeed,
    parent_model_revision: explicitParent, ...fields
  } = config;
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
  let model_revision;
  let provenance;

  if (launchMode === "fresh") {
    const init_seed = explicitInitSeed;
    const problem = launchIssue({ ...settings, ...architecture, rounds, launch_mode: "fresh", init_seed }, experiments);
    if (problem) throw new Error(problem[1]);
    model_revision = await createFreshCheckpoint(init_seed, architecture);
    provenance = { launch_mode: "fresh", optimizer_state: "fresh", init_seed };
  } else if (launchMode === "resume") {
    const target = starting === "latest"
      ? revisions[0]
      : learnedModels.get(starting ?? explicitParent) ?? revisions.find(({ digest }) => digest === (starting ?? explicitParent));
    if (!target) throw new Error("Choose a learned revision.");
    architecture = { width: target.width, heads: target.heads, layers: target.layers };
    const problem = launchIssue({
      ...settings, ...architecture, rounds, launch_mode: "resume", parent_model_revision: target.digest,
    }, experiments);
    if (problem) throw new Error(problem[1]);
    await loadLearnedCheckpoint(target);
    model_revision = target.digest;
    provenance = { launch_mode: "resume", optimizer_state: "restored", parent_model_revision: target.digest };
  } else {
    throw new Error("Choose either fresh weights or a checkpoint to resume.");
  }

  return {
    ...settings, ...architecture, ...provenance,
    id: roundId(id, 1), engine_version: engineVersion, round: 1, rounds, series_id: id,
    phase: "train", model_revision,
  };
}

export function prepareExtensionManifest(lastManifest, lastTraining, extraRounds, experiments = []) {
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
  try {
    wireMessage("manifest", { ...next, room, signature, created_at });
  } catch {
    throw new Error("The extended training seeds must stay in range and disjoint from the evaluation seeds.");
  }
  return next;
}
