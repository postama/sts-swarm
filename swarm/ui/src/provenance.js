import { strategicSchema } from "../../web/strategic_schema.mjs";
import { tacticalSchema } from "../../web/tactical_schema.mjs";
import { heldOutSeedCoverage } from "./experiment_launch.js";

export const unavailable = "unavailable";

function findSeriesTrainRuns(seriesId, experiments) {
  if (!seriesId || !Array.isArray(experiments)) return [];
  return experiments
    .filter(({ manifest }) => manifest?.series_id === seriesId && manifest.phase === "train")
    .sort((a, b) => a.manifest.round - b.manifest.round);
}

export function buildProvenance(manifest, { experiments = [], runtime = {} } = {}) {
  const trainRuns = findSeriesTrainRuns(manifest.series_id, experiments);
  const round1Manifest = manifest.phase === "train" && manifest.round === 1
    ? manifest
    : trainRuns.find(({ manifest: m }) => m.round === 1)?.manifest;
  const latestTrainManifest = manifest.phase === "train"
    ? manifest
    : trainRuns.at(-1)?.manifest;

  const launchSource = round1Manifest ?? manifest;
  const launchMode = launchSource.launch_mode ?? manifest.launch_mode ?? unavailable;
  const optimizerState = launchSource.optimizer_state ?? manifest.optimizer_state ?? unavailable;
  const parentModelRevision = launchMode === "resume"
    ? (launchSource.parent_model_revision ?? manifest.parent_model_revision ?? unavailable)
    : launchMode === "fresh" ? null : unavailable;
  const initSeed = launchMode === "fresh"
    ? (launchSource.init_seed ?? manifest.init_seed ?? unavailable)
    : launchMode === "resume" ? null : unavailable;

  const startingModelRevision = manifest.model_revision ?? unavailable;
  const initialModelRevision = round1Manifest?.model_revision
    ?? (launchMode === "resume" ? parentModelRevision : unavailable);

  let trainingStartSeed = unavailable;
  if (round1Manifest && Number.isSafeInteger(round1Manifest.start_seed)) {
    trainingStartSeed = round1Manifest.start_seed;
  } else if (latestTrainManifest &&
      Number.isSafeInteger(latestTrainManifest.start_seed) &&
      Number.isSafeInteger(latestTrainManifest.chunk_count) &&
      Number.isSafeInteger(latestTrainManifest.round)) {
    trainingStartSeed = latestTrainManifest.start_seed - latestTrainManifest.chunk_count * (latestTrainManifest.round - 1);
  }

  const evalRuns = manifest.eval_runs ?? unavailable;
  const evalStartSeed = evalRuns === 0
    ? null
    : (Number.isSafeInteger(manifest.eval_start_seed) ? manifest.eval_start_seed : unavailable);

  let heldOutCoverage = {
    status: unavailable, ancestryComplete: false, ancestorRanges: [], overlaps: [], missing: [],
  };
  if (latestTrainManifest &&
      Number.isSafeInteger(latestTrainManifest.start_seed) &&
      Number.isSafeInteger(latestTrainManifest.chunk_count) &&
      Number.isSafeInteger(latestTrainManifest.rounds)) {
    const coverage = heldOutSeedCoverage({
      ...latestTrainManifest,
      launch_mode: launchMode === unavailable ? undefined : launchMode,
      parent_model_revision: typeof parentModelRevision === "string" && parentModelRevision !== unavailable
        ? parentModelRevision : undefined,
    }, experiments);
    heldOutCoverage = {
      status: coverage.status,
      ancestryComplete: coverage.ancestryComplete,
      ancestorRanges: coverage.ancestorRanges,
      overlaps: coverage.overlaps,
      missing: coverage.missing,
    };
  }

  const engineVersion = manifest.engine_version ?? unavailable;
  const runtimeMismatch = Boolean(
    manifest.engine_version && runtime.engineVersion && manifest.engine_version !== runtime.engineVersion,
  );
  const schemaAvailable = !runtimeMismatch;

  return {
    startingModelRevision,
    initialModelRevision,
    launchMode,
    parentModelRevision,
    optimizerState,
    seeds: {
      initSeed,
      trainingStartSeed,
      roundStartSeed: Number.isSafeInteger(manifest.start_seed) ? manifest.start_seed : unavailable,
      evalStartSeed,
      evalRuns,
    },
    heldOutCoverage,
    character: manifest.character ?? unavailable,
    ascension: Number.isInteger(manifest.ascension) ? manifest.ascension : unavailable,
    search: {
      simulations: Number.isInteger(manifest.simulations) ? manifest.simulations : unavailable,
      depth: schemaAvailable ? tacticalSchema.search.depth : unavailable,
      exploration: schemaAvailable ? tacticalSchema.search.exploration : unavailable,
      rootNoise: manifest.phase === "eval" ? false : manifest.phase === "train" ? true : unavailable,
    },
    engine: {
      version: engineVersion,
      rustWasmSha256: !runtimeMismatch && runtime.rustWasmSha256 ? runtime.rustWasmSha256 : unavailable,
    },
    schema: {
      tacticalVersion: schemaAvailable ? tacticalSchema.version : unavailable,
      strategicVersion: schemaAvailable ? strategicSchema.version : unavailable,
      tacticalVocabSize: schemaAvailable ? tacticalSchema.vocab_size : unavailable,
      strategicVocabSize: schemaAvailable ? strategicSchema.vocab_size : unavailable,
      sha256: !runtimeMismatch && runtime.schemaSha256 ? runtime.schemaSha256 : unavailable,
    },
    trainer: {
      mode: "browser_train_worker",
      revision: !runtimeMismatch && runtime.trainerSha256 ? runtime.trainerSha256 : unavailable,
      pinned: Boolean(!runtimeMismatch && runtime.trainerSha256),
    },
  };
}
