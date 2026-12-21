import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience, readCampaignExperience, validActionIndex } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import { createSharedDictionary, materializeFrame, numbers, packFrame } from "./experience_inputs.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";
import { exampleAt, shuffledIndices, TacticalTrainer } from "./tactical_trainer.mjs";

const { values } = parseArgs({
  options: {
    "train-runs": { type: "string", default: "48" },
    "eval-runs": { type: "string", default: "48" },
    "train-seed": { type: "string", default: "1001" },
    "eval-seed": { type: "string", default: "2001" },
    "model-seed": { type: "string", default: "101" },
    "train-shuffle-seed": { type: "string", default: "1001" },
    simulations: { type: "string", default: "4" },
    width: { type: "string", default: "16" },
    heads: { type: "string", default: "2" },
    layers: { type: "string", default: "1" },
    ascension: { type: "string", default: "0" },
    character: { type: "string", default: "all" },
    "learning-rate": { type: "string", default: "0.003" },
    "batch-size": { type: "string", default: "16" },
    epochs: { type: "string", default: "3" },
    repetitions: { type: "string", default: "3" },
    output: { type: "string" },
  },
});

const config = {
  trainRuns: Number(values["train-runs"]),
  evalRuns: Number(values["eval-runs"]),
  trainSeed: Number(values["train-seed"]),
  evalSeed: Number(values["eval-seed"]),
  modelSeed: Number(values["model-seed"]),
  trainShuffleSeed: Number(values["train-shuffle-seed"]),
  simulations: Number(values.simulations),
  width: Number(values.width),
  heads: Number(values.heads),
  layers: Number(values.layers),
  ascension: Number(values.ascension),
  character: values.character,
  learningRate: Number(values["learning-rate"]),
  batchSize: Number(values["batch-size"]),
  epochs: Number(values.epochs),
  repetitions: Number(values.repetitions),
};

assert(Number.isInteger(config.trainRuns) && config.trainRuns >= 1, "--train-runs must be >= 1");
assert(Number.isInteger(config.evalRuns) && config.evalRuns >= 1, "--eval-runs must be >= 1");
assert(Number.isInteger(config.trainSeed) && config.trainSeed >= 0, "--train-seed must be >= 0");
assert(Number.isInteger(config.evalSeed) && config.evalSeed >= 0, "--eval-seed must be >= 0");
assert(
  config.trainSeed + config.trainRuns <= config.evalSeed || config.evalSeed + config.evalRuns <= config.trainSeed,
  "Training and held-out campaign seed ranges must be disjoint",
);
assert(Number.isInteger(config.simulations) && config.simulations >= 1, "--simulations must be >= 1");
assert(Number.isInteger(config.batchSize) && config.batchSize >= 1, "--batch-size must be >= 1");
assert(Number.isInteger(config.epochs) && config.epochs >= 1, "--epochs must be >= 1");
assert(Number.isInteger(config.repetitions) && config.repetitions >= 1, "--repetitions must be >= 1");

const round = (value, digits = 6) => Number(value.toFixed(digits));

function median(valuesList) {
  const sorted = [...valuesList].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 === 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

function summarizeTimings(samples) {
  return {
    medianMs: round(median(samples), 2),
    minMs: round(Math.min(...samples), 2),
    maxMs: round(Math.max(...samples), 2),
    samplesMs: samples.map((v) => round(v, 2)),
  };
}

function packTacticalExample([frame, policy, selected], value, resolveToken, combatId) {
  if (!validActionIndex(selected, frame)) throw new Error("Invalid Tactical action index");
  const legalActions = frame[2].length;
  if (
    policy.length !== legalActions ||
    !policy.every((p) => Number.isFinite(p) && p >= 0 && p <= 1) ||
    Math.abs(policy.reduce((sum, p) => sum + p, 0) - 1) >= 1e-6
  ) {
    throw new Error("Invalid Tactical visit policy");
  }
  const [win, hp] = numbers(value, 2);
  if (![0, 1].includes(win) || hp < 0 || hp > 1) {
    throw new Error("Invalid campaign combat target");
  }
  return {
    packed: packFrame(frame, resolveToken),
    label: Float32Array.from([...policy, win, hp]),
    legalActions,
    isForced: legalActions === 1,
    win,
    hp,
    combatId,
  };
}

function makeDataset(refs, dictionaryEntries) {
  return {
    length: refs.length,
    refs,
    get(index) {
      const { packed, label } = refs[index];
      return {
        inputs: materializeFrame(packed, dictionaryEntries),
        labels: [label],
      };
    },
  };
}

function cloneTacticalCheckpoint(tactical) {
  return {
    weights: new Float32Array(tactical.weights),
    optimizer: {
      step: tactical.optimizer.step,
      first: new Float32Array(tactical.optimizer.first),
      second: new Float32Array(tactical.optimizer.second),
    },
  };
}

async function generateSplit(name, startSeed, runCount, schema, modelU8, modelRevision) {
  const dict = createSharedDictionary(schema);
  const refs = [];
  const manifest = {
    id: `m7-${name}:${startSeed}`,
    series_id: `m7-forced-rows`,
    round: 1,
    rounds: 1,
    phase: "train",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: runCount,
    start_seed: startSeed,
    ascension: config.ascension,
    character: config.character,
    simulations: config.simulations,
    width: config.width,
    heads: config.heads,
    layers: config.layers,
    learning_rate: config.learningRate,
    tactical_replay_rounds: 3,
    strategic_replay_rounds: 1,
    model_revision: modelRevision,
  };

  const stats = {
    name,
    startSeed,
    endSeed: startSeed + runCount - 1,
    episodes: runCount,
    wins: 0,
    losses: 0,
    truncated: 0,
    completedCombats: 0,
    completedCombatsFromTruncated: 0,
    combatWins: 0,
    forcedRows: 0,
    multiActionRows: 0,
    totalRows: 0,
    diagnostics: {
      trained_forced: 0,
      trained_search: 0,
      trained_belief_fallback: 0,
      unfinished_forced: 0,
      unfinished_search: 0,
      unfinished_belief_fallback: 0,
      handoff: 0,
      repeated_states: 0,
    },
  };

  const forcedCombats = new Set();
  const multiActionCombats = new Set();
  const allCombats = new Set();
  let nextCombatId = 0;

  const genStart = performance.now();
  for (let index = 0; index < runCount; index++) {
    const seed = startSeed + index;
    const { raw, summary } = JSON.parse(
      run_campaign(
        JSON.stringify({
          seed,
          simulations: config.simulations,
          ascension: config.ascension,
          evaluation: false,
          character: config.character,
          width: config.width,
          heads: config.heads,
          layers: config.layers,
        }),
        modelU8,
      ),
    );
    const gzBase64 = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    const bytes = encodeCampaignExperience(manifest, index, gzBase64);
    const episode = await readCampaignExperience(bytes, manifest, { chunk_index: index, summary });

    stats.wins += summary.wins;
    stats.losses += summary.losses;
    stats.truncated += summary.truncated;
    stats.completedCombats += summary.combats;
    if (summary.truncated) stats.completedCombatsFromTruncated += summary.combats;
    stats.combatWins += summary.combat_wins;

    const td = episode.diagnostics.tactical;
    for (const key of Object.keys(stats.diagnostics)) {
      stats.diagnostics[key] += td[key];
    }

    const resolveTactical = dict.forEpisode(episode.dictionary);
    let epForced = 0;
    let epMulti = 0;
    for (const { value, frames } of episode.tactical.slice(0, summary.combats)) {
      const combatId = nextCombatId++;
      for (const frame of frames) {
        const ref = packTacticalExample(frame, value, resolveTactical, combatId);
        refs.push(ref);
        allCombats.add(combatId);
        if (ref.isForced) {
          epForced++;
          forcedCombats.add(combatId);
        } else {
          epMulti++;
          multiActionCombats.add(combatId);
        }
      }
    }

    assert.equal(
      epForced,
      td.trained_forced,
      `Seed ${seed}: forced row count (${epForced}) != diagnostics.tactical.trained_forced (${td.trained_forced})`,
    );
    assert.equal(
      epMulti,
      td.trained_search + td.trained_belief_fallback,
      `Seed ${seed}: multi-action row count (${epMulti}) != trained_search + trained_belief_fallback (${td.trained_search + td.trained_belief_fallback})`,
    );

    stats.forcedRows += epForced;
    stats.multiActionRows += epMulti;
    stats.totalRows += epForced + epMulti;
  }

  const generationMs = round(performance.now() - genStart, 2);
  const dictionaryEntries = dict.seal();

  const trainedDiagnosticsTotal =
    stats.diagnostics.trained_forced +
    stats.diagnostics.trained_search +
    stats.diagnostics.trained_belief_fallback;
  const unfinishedMultiAction =
    stats.diagnostics.unfinished_search + stats.diagnostics.unfinished_belief_fallback;
  const unfinishedTotal = stats.diagnostics.unfinished_forced + unfinishedMultiAction;

  assert.equal(stats.forcedRows, stats.diagnostics.trained_forced);
  assert.equal(
    stats.multiActionRows,
    stats.diagnostics.trained_search + stats.diagnostics.trained_belief_fallback,
  );
  assert.equal(stats.totalRows, trainedDiagnosticsTotal);

  return {
    refs,
    dictionaryEntries,
    stats: {
      ...stats,
      forcedShare: round(stats.totalRows ? stats.forcedRows / stats.totalRows : 0, 4),
      combatsWithForcedRows: forcedCombats.size,
      combatsWithMultiActionRows: multiActionCombats.size,
      combatsWithAnyRows: allCombats.size,
      reconciled: {
        forcedMatchesTrainedForced: stats.forcedRows === stats.diagnostics.trained_forced,
        multiMatchesTrainedSearchPlusFallback:
          stats.multiActionRows === stats.diagnostics.trained_search + stats.diagnostics.trained_belief_fallback,
        totalMatchesTrainedDiagnostics: stats.totalRows === trainedDiagnosticsTotal,
      },
      unfinished: {
        forced: stats.diagnostics.unfinished_forced,
        multiAction: unfinishedMultiAction,
        search: stats.diagnostics.unfinished_search,
        beliefFallback: stats.diagnostics.unfinished_belief_fallback,
        total: unfinishedTotal,
      },
      generationMs,
    },
  };
}

function scoreHeldOut(trainer, evalDataset) {
  const groups = {
    forced: { rows: 0, combats: new Set(), winSqErr: 0, hpAbsErr: 0, predWinSum: 0, targetWinSum: 0, predHpSum: 0, targetHpSum: 0 },
    multi_action: { rows: 0, combats: new Set(), winSqErr: 0, hpAbsErr: 0, predWinSum: 0, targetWinSum: 0, predHpSum: 0, targetHpSum: 0 },
    all: { rows: 0, combats: new Set(), winSqErr: 0, hpAbsErr: 0, predWinSum: 0, targetWinSum: 0, predHpSum: 0, targetHpSum: 0 },
  };

  for (let i = 0; i < evalDataset.length; i++) {
    const ref = evalDataset.refs[i];
    const { inputs } = evalDataset.get(i);
    const { predictions } = trainer.forward(inputs);
    const [predWin, predHp] = predictions[0].value;
    const winErr = predWin - ref.win;
    const hpErr = Math.abs(predHp - ref.hp);

    for (const bucket of [groups.all, ref.isForced ? groups.forced : groups.multi_action]) {
      bucket.rows++;
      bucket.combats.add(ref.combatId);
      bucket.winSqErr += winErr * winErr;
      bucket.hpAbsErr += hpErr;
      bucket.predWinSum += predWin;
      bucket.targetWinSum += ref.win;
      bucket.predHpSum += predHp;
      bucket.targetHpSum += ref.hp;
    }
  }

  const summarize = (g) => ({
    rows: g.rows,
    combats: g.combats.size,
    winBrier: g.rows ? round(g.winSqErr / g.rows, 6) : null,
    hpMae: g.rows ? round(g.hpAbsErr / g.rows, 6) : null,
    meanPredWin: g.rows ? round(g.predWinSum / g.rows, 6) : null,
    meanTargetWin: g.rows ? round(g.targetWinSum / g.rows, 6) : null,
    meanPredHp: g.rows ? round(g.predHpSum / g.rows, 6) : null,
    meanTargetHp: g.rows ? round(g.targetHpSum / g.rows, 6) : null,
  });

  return {
    forced: summarize(groups.forced),
    multi_action: summarize(groups.multi_action),
    all: summarize(groups.all),
  };
}

/**
 * Runs minibatch updates using the exact same epoch shuffling and gradient
 * accumulation rules as TacticalTrainer.prototype.epoch, stopping at
 * targetSteps and invoking onStep after each optimizer update.
 */
function runUpdatesToStepBudget(trainer, dataset, targetSteps, onStep) {
  let steps = 0;
  let rowsProcessed = 0;
  let fullMinibatches = 0;
  let partialMinibatches = 0;
  const partialSizes = [];
  let epoch = 0;

  while (steps < targetSteps) {
    epoch++;
    const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
    for (let i = 0; i < order.length && steps < targetSteps; i += config.batchSize) {
      const end = Math.min(i + config.batchSize, order.length);
      const batchLen = end - i;
      for (let k = i; k < end; k++) {
        const { inputs, labels } = exampleAt(dataset, order[k]);
        trainer.forward(inputs, labels, true);
      }
      trainer.step(1 / batchLen);
      steps++;
      rowsProcessed += batchLen;
      if (batchLen === config.batchSize) {
        fullMinibatches++;
      } else {
        partialMinibatches++;
        partialSizes.push(batchLen);
      }
      if (onStep) {
        onStep({
          steps,
          rowsProcessed,
          fullMinibatches,
          partialMinibatches,
          partialSizes: [...partialSizes],
          effectiveEpochs: round(rowsProcessed / dataset.length, 4),
          optimizerStep: trainer.optimizer.step,
        });
      }
    }
  }

  return {
    steps,
    rowsProcessed,
    fullMinibatches,
    partialMinibatches,
    partialSizes,
    effectiveEpochs: round(rowsProcessed / dataset.length, 4),
    optimizerStep: trainer.optimizer.step,
  };
}

async function runScoredArm(armName, dataset, baseTactical, schema, evalDataset, checkpointSteps) {
  const cp = cloneTacticalCheckpoint(baseTactical);
  const trainer = new TacticalTrainer(schema, cp.weights, cp.optimizer, config.learningRate);
  const maxSteps = Math.max(...Object.values(checkpointSteps));
  const stepToLabels = new Map();
  for (const [label, stepCount] of Object.entries(checkpointSteps)) {
    const list = stepToLabels.get(stepCount) ?? [];
    list.push(label);
    stepToLabels.set(stepCount, list);
  }

  const endpoints = {};
  const finalAccounting = runUpdatesToStepBudget(trainer, dataset, maxSteps, (accounting) => {
    const labels = stepToLabels.get(accounting.steps);
    if (!labels) return;
    const heldOut = scoreHeldOut(trainer, evalDataset);
    for (const label of labels) {
      endpoints[label] = {
        accounting,
        heldOut,
      };
    }
  });

  const finalWeightsSha256 = await sha256(new Uint8Array(trainer.weights.buffer));
  return {
    armName,
    trainRows: dataset.length,
    finalAccounting,
    finalWeightsSha256,
    endpoints,
  };
}

async function runTimedArm(dataset, baseTactical, schema, threeEpochSteps, commonHighSteps, commonLowSteps) {
  // 1. Time 3-epoch pure updates + train_worker-equivalent diagnostic meanLoss passes
  const cp3 = cloneTacticalCheckpoint(baseTactical);
  const trainer3 = new TacticalTrainer(schema, cp3.weights, cp3.optimizer, config.learningRate);

  const diagStart0 = performance.now();
  const initialTrainLoss = trainer3.meanLoss(dataset);
  let diagnosticLossMs = performance.now() - diagStart0;

  let pureUpdate3EpochMs = 0;
  let pureUpdateCommonLowMs = 0;
  let steps = 0;
  const epochTrainLosses = [];

  for (let epoch = 1; epoch <= config.epochs; epoch++) {
    const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
    const updStart = performance.now();
    for (let i = 0; i < order.length; i += config.batchSize) {
      const end = Math.min(i + config.batchSize, order.length);
      const batchLen = end - i;
      for (let k = i; k < end; k++) {
        const { inputs, labels } = exampleAt(dataset, order[k]);
        trainer3.forward(inputs, labels, true);
      }
      trainer3.step(1 / batchLen);
      steps++;
      if (steps === commonLowSteps) {
        pureUpdateCommonLowMs = pureUpdate3EpochMs + (performance.now() - updStart);
      }
    }
    pureUpdate3EpochMs += performance.now() - updStart;

    const diagStart = performance.now();
    epochTrainLosses.push(round(trainer3.meanLoss(dataset), 6));
    diagnosticLossMs += performance.now() - diagStart;
  }
  assert.equal(steps, threeEpochSteps);
  if (threeEpochSteps === commonLowSteps) {
    pureUpdateCommonLowMs = pureUpdate3EpochMs;
  }

  // 2. If commonHighSteps > threeEpochSteps, continue pure updates to commonHighSteps
  let pureUpdateCommonHighMs = pureUpdate3EpochMs;
  let epoch = config.epochs;
  if (commonHighSteps > steps) {
    const extraStart = performance.now();
    while (steps < commonHighSteps) {
      epoch++;
      const order = shuffledIndices(dataset.length, config.trainShuffleSeed + epoch);
      for (let i = 0; i < order.length && steps < commonHighSteps; i += config.batchSize) {
        const end = Math.min(i + config.batchSize, order.length);
        const batchLen = end - i;
        for (let k = i; k < end; k++) {
          const { inputs, labels } = exampleAt(dataset, order[k]);
          trainer3.forward(inputs, labels, true);
        }
        trainer3.step(1 / batchLen);
        steps++;
      }
    }
    pureUpdateCommonHighMs += performance.now() - extraStart;
  }
  assert.equal(steps, commonHighSteps);

  const finalWeightsSha256 = await sha256(new Uint8Array(trainer3.weights.buffer));
  return {
    pureUpdate3EpochMs,
    diagnosticLossMs,
    trainWorkerEquivalent3EpochMs: pureUpdate3EpochMs + diagnosticLossMs,
    pureUpdateCommonLowMs,
    pureUpdateCommonHighMs,
    initialTrainLoss: round(initialTrainLoss, 6),
    epochTrainLosses,
    finalWeightsSha256,
  };
}

// --- Main ---
const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
await initWasm({ module_or_path: wasmBytes });
warmup_catalog();

const schema = campaignSchemaFor({ width: config.width, heads: config.heads, layers: config.layers });
const modelBytes = freshCampaignModel(config.modelSeed, schema);
const modelRevision = await sha256(modelBytes);
const modelU8 = new Uint8Array(modelBytes);
const { tactical: baseTactical } = decodeCampaignModel(modelBytes, schema);

const trainSplit = await generateSplit(
  "train",
  config.trainSeed,
  config.trainRuns,
  schema,
  modelU8,
  modelRevision,
);
const evalSplit = await generateSplit(
  "held_out",
  config.evalSeed,
  config.evalRuns,
  schema,
  modelU8,
  modelRevision,
);

const trainAllDataset = makeDataset(trainSplit.refs, trainSplit.dictionaryEntries);
const trainMultiDataset = makeDataset(
  trainSplit.refs.filter((r) => !r.isForced),
  trainSplit.dictionaryEntries,
);
const evalDataset = makeDataset(evalSplit.refs, evalSplit.dictionaryEntries);

assert(trainAllDataset.length > 0, "Training dataset is empty");
assert(trainMultiDataset.length > 0, "Multi-action training dataset is empty");
assert(evalDataset.length > 0, "Held-out dataset is empty");

const all3EpochSteps = config.epochs * Math.ceil(trainAllDataset.length / config.batchSize);
const multi3EpochSteps = config.epochs * Math.ceil(trainMultiDataset.length / config.batchSize);
assert(multi3EpochSteps <= all3EpochSteps);

// Score initialization once on held-out set
const initCp = cloneTacticalCheckpoint(baseTactical);
const initTrainer = new TacticalTrainer(schema, initCp.weights, initCp.optimizer, config.learningRate);
const initHeldOut = scoreHeldOut(initTrainer, evalDataset);

// Score both arms at all endpoints (outside timed runs)
const allScored = await runScoredArm("all_rows", trainAllDataset, baseTactical, schema, evalDataset, {
  common_steps_low: multi3EpochSteps,
  three_epochs: all3EpochSteps,
  common_steps_high: all3EpochSteps,
});
const multiScored = await runScoredArm("multi_action_only", trainMultiDataset, baseTactical, schema, evalDataset, {
  common_steps_low: multi3EpochSteps,
  three_epochs: multi3EpochSteps,
  common_steps_high: all3EpochSteps,
});

// Repeated clean timing passes (no held-out evaluation interleaved)
const allTimingRuns = [];
const multiTimingRuns = [];
for (let rep = 0; rep < config.repetitions; rep++) {
  const allRep = await runTimedArm(
    trainAllDataset,
    baseTactical,
    schema,
    all3EpochSteps,
    all3EpochSteps,
    multi3EpochSteps,
  );
  assert.equal(allRep.finalWeightsSha256, allScored.finalWeightsSha256, "all_rows timing run diverged");
  allTimingRuns.push(allRep);

  const multiRep = await runTimedArm(
    trainMultiDataset,
    baseTactical,
    schema,
    multi3EpochSteps,
    all3EpochSteps,
    multi3EpochSteps,
  );
  assert.equal(multiRep.finalWeightsSha256, multiScored.finalWeightsSha256, "multi_action_only timing run diverged");
  multiTimingRuns.push(multiRep);
}

function aggregateTiming(runs) {
  return {
    pureUpdate3Epoch: summarizeTimings(runs.map((r) => r.pureUpdate3EpochMs)),
    diagnosticLoss4Passes: summarizeTimings(runs.map((r) => r.diagnosticLossMs)),
    trainWorkerEquivalent3Epoch: summarizeTimings(runs.map((r) => r.trainWorkerEquivalent3EpochMs)),
    pureUpdateCommonLow: summarizeTimings(runs.map((r) => r.pureUpdateCommonLowMs)),
    pureUpdateCommonHigh: summarizeTimings(runs.map((r) => r.pureUpdateCommonHighMs)),
    initialTrainLoss: runs[0].initialTrainLoss,
    epochTrainLosses: runs[0].epochTrainLosses,
  };
}

const allTimings = aggregateTiming(allTimingRuns);
const multiTimings = aggregateTiming(multiTimingRuns);

const report = {
  timestamp: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  host: {
    platform: platform(),
    arch: arch(),
    cpu: cpus()[0]?.model,
    logicalCpus: cpus().length,
    memoryBytes: totalmem(),
    nodeVersion: process.version,
  },
  config,
  checkpoint: {
    modelRevision,
    initialOptimizerStep: baseTactical.optimizer.step,
    parameterCount: baseTactical.weights.length,
  },
  stepBudgets: {
    all3EpochSteps,
    multi3EpochSteps,
  },
  splits: {
    train: trainSplit.stats,
    held_out: evalSplit.stats,
  },
  heldOutAtInit: initHeldOut,
  arms: {
    all_rows: {
      trainRows: allScored.trainRows,
      finalWeightsSha256: allScored.finalWeightsSha256,
      endpoints: allScored.endpoints,
      timings: allTimings,
    },
    multi_action_only: {
      trainRows: multiScored.trainRows,
      finalWeightsSha256: multiScored.finalWeightsSha256,
      endpoints: multiScored.endpoints,
      timings: multiTimings,
    },
  },
  costRatios: {
    threeEpochPureUpdateMultiOverAll: round(
      multiTimings.pureUpdate3Epoch.medianMs / allTimings.pureUpdate3Epoch.medianMs,
      4,
    ),
    threeEpochWorkerEqMultiOverAll: round(
      multiTimings.trainWorkerEquivalent3Epoch.medianMs / allTimings.trainWorkerEquivalent3Epoch.medianMs,
      4,
    ),
    commonLowPureUpdateMultiOverAll: round(
      multiTimings.pureUpdateCommonLow.medianMs / allTimings.pureUpdateCommonLow.medianMs,
      4,
    ),
    commonHighPureUpdateMultiOverAll: round(
      multiTimings.pureUpdateCommonHigh.medianMs / allTimings.pureUpdateCommonHigh.medianMs,
      4,
    ),
  },
};

if (values.output) {
  await writeFile(values.output, JSON.stringify(report, null, 2));
}

console.log(JSON.stringify(report, null, 2));
