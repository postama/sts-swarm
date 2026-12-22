import assert from "node:assert/strict";
import { readFile, writeFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { Worker, isMainThread, parentPort } from "node:worker_threads";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, freshCampaignModel } from "./campaign_model.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

if (!isMainThread) {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
  parentPort.on("message", ({ id, opts, modelU8 }) => {
    const { raw, summary } = JSON.parse(run_campaign(JSON.stringify(opts), modelU8));
    const gz = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    parentPort.postMessage({ id, summary, gz });
  });
} else {
const { values } = parseArgs({
  options: {
    rounds: { type: "string", default: "6" },
    "runs-per-round": { type: "string", default: "16" },
    "start-seed": { type: "string", default: "1" },
    "model-seed": { type: "string", default: "101" },
    simulations: { type: "string", default: "4" },
    width: { type: "string", default: "16" },
    heads: { type: "string", default: "2" },
    layers: { type: "string", default: "1" },
    ascension: { type: "string", default: "0" },
    character: { type: "string", default: "all" },
    "learning-rate": { type: "string", default: "0.003" },
    "tactical-replay-rounds": { type: "string", default: "3" },
    "series-id": { type: "string", default: "m8-bootstrap" },
    workers: { type: "string", default: "1" },
    output: { type: "string" },
    "meta-output": { type: "string" },
  },
});

const config = {
  rounds: Number(values.rounds),
  runsPerRound: Number(values["runs-per-round"]),
  startSeed: Number(values["start-seed"]),
  modelSeed: Number(values["model-seed"]),
  simulations: Number(values.simulations),
  width: Number(values.width),
  heads: Number(values.heads),
  layers: Number(values.layers),
  ascension: Number(values.ascension),
  character: values.character,
  learningRate: Number(values["learning-rate"]),
  tacticalReplayRounds: Number(values["tactical-replay-rounds"]),
  seriesId: values["series-id"],
  workers: Number(values.workers),
};

assert(Number.isInteger(config.rounds) && config.rounds >= 1, "--rounds must be >= 1");
assert(Number.isInteger(config.runsPerRound) && config.runsPerRound >= 1, "--runs-per-round must be >= 1");
assert(Number.isInteger(config.startSeed) && config.startSeed >= 0, "--start-seed must be >= 0");
assert(Number.isInteger(config.simulations) && config.simulations >= 1, "--simulations must be >= 1");
assert(Number.isInteger(config.tacticalReplayRounds) && config.tacticalReplayRounds >= 1, "--tactical-replay-rounds must be >= 1");
assert(Number.isInteger(config.workers) && config.workers >= 1, "--workers must be >= 1");
assert(values.output, "--output path is required");

const roundNum = (v, digits = 6) => Number(v.toFixed(digits));

function summarizeArrayStats(arr) {
  let nonZero = 0;
  let maxAbs = 0;
  let sumSq = 0;
  let minVal = Infinity;
  let maxVal = -Infinity;
  for (let i = 0; i < arr.length; i++) {
    const v = arr[i];
    if (v !== 0) nonZero++;
    const abs = Math.abs(v);
    if (abs > maxAbs) maxAbs = abs;
    sumSq += v * v;
    if (v < minVal) minVal = v;
    if (v > maxVal) maxVal = v;
  }
  return {
    length: arr.length,
    nonZero,
    nonZeroFraction: roundNum(arr.length ? nonZero / arr.length : 0, 6),
    l2Norm: roundNum(Math.sqrt(sumSq), 6),
    maxAbs: roundNum(maxAbs, 6),
    min: roundNum(minVal, 6),
    max: roundNum(maxVal, 6),
  };
}

let workerLoaded = false;
let workerHandler = null;
let currentListener = null;

async function runTrainWorker({ model, chunks, seed, manifest }) {
  if (!workerLoaded) {
    globalThis.self = {
      postMessage(msg) {
        currentListener?.(msg);
      },
    };
    await import("./train_worker.mjs");
    workerHandler = globalThis.self.onmessage;
    workerLoaded = true;
  }
  const done = Promise.withResolvers();
  currentListener = (msg) => {
    if (msg.error) done.reject(new Error(msg.error));
    else if (!msg.epoch) done.resolve(msg);
  };
  try {
    await workerHandler({ data: { model: model.slice(0), chunks, seed, manifest } });
    return await done.promise;
  } finally {
    currentListener = null;
  }
}

const pool = [];
if (config.workers > 1) {
  for (let w = 0; w < config.workers; w++) {
    pool.push(new Worker(new URL(import.meta.url)));
  }
} else {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();
}

function runRollouts(tasks) {
  if (config.workers === 1) {
    return Promise.resolve(
      tasks.map(({ opts, modelU8 }) => {
        const { raw, summary } = JSON.parse(run_campaign(JSON.stringify(opts), modelU8));
        const gz = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
        return { summary, gz };
      }),
    );
  }
  return new Promise((resolveAll, rejectAll) => {
    const results = new Array(tasks.length);
    let nextIdx = 0;
    let doneCount = 0;
    const dispatch = (worker) => {
      if (nextIdx >= tasks.length) return;
      const idx = nextIdx++;
      const onMsg = (msg) => {
        worker.off("message", onMsg);
        worker.off("error", onErr);
        results[idx] = msg;
        if (++doneCount === tasks.length) resolveAll(results);
        else dispatch(worker);
      };
      const onErr = (err) => {
        worker.off("message", onMsg);
        rejectAll(err);
      };
      worker.on("message", onMsg);
      worker.on("error", onErr);
      worker.postMessage({ id: idx, ...tasks[idx] });
    };
    for (const w of pool) dispatch(w);
  });
}

const schema = campaignSchemaFor({ width: config.width, heads: config.heads, layers: config.layers });
let modelBytes = freshCampaignModel(config.modelSeed, schema);
const initialModelRevision = await sha256(modelBytes);

const replayHistory = [];
const roundSummaries = [];

for (let r = 1; r <= config.rounds; r++) {
  const roundStartSeed = config.startSeed + (r - 1) * config.runsPerRound;
  const modelRevision = await sha256(modelBytes);
  const modelU8 = new Uint8Array(modelBytes);
  const manifest = {
    id: `${config.seriesId}:r${r}`,
    series_id: config.seriesId,
    round: r,
    rounds: config.rounds,
    phase: "train",
    workload: "campaign_self_play",
    chunk_size: 1,
    chunk_count: config.runsPerRound,
    start_seed: roundStartSeed,
    ascension: config.ascension,
    character: config.character,
    simulations: config.simulations,
    width: config.width,
    heads: config.heads,
    layers: config.layers,
    learning_rate: config.learningRate,
    tactical_replay_rounds: config.tacticalReplayRounds,
    strategic_replay_rounds: 1,
    model_revision: modelRevision,
  };

  const genStart = performance.now();
  const tasks = [];
  for (let i = 0; i < config.runsPerRound; i++) {
    tasks.push({
      opts: {
        seed: roundStartSeed + i,
        simulations: config.simulations,
        ascension: config.ascension,
        evaluation: false,
        character: config.character,
        width: config.width,
        heads: config.heads,
        layers: config.layers,
      },
      modelU8,
    });
  }
  const batch = await runRollouts(tasks);
  const roundChunks = [];
  let wins = 0;
  let losses = 0;
  let truncated = 0;
  let combats = 0;
  let combatWins = 0;
  let actII = 0;
  let actIII = 0;
  let totalFloors = 0;

  for (let i = 0; i < batch.length; i++) {
    const { summary, gz } = batch[i];
    wins += summary.wins;
    losses += summary.losses;
    truncated += summary.truncated;
    combats += summary.combats;
    combatWins += summary.combat_wins;
    actII += summary.act_ii;
    actIII += summary.act_iii;
    totalFloors += summary.total_floors;

    roundChunks.push({
      bytes: encodeCampaignExperience(manifest, i, gz),
      manifest,
      result: { chunk_index: i, summary },
    });
  }
  const genMs = roundNum(performance.now() - genStart, 2);

  replayHistory.push(roundChunks);
  while (replayHistory.length > config.tacticalReplayRounds) {
    replayHistory.shift();
  }
  const trainChunks = replayHistory
    .flat()
    .map(({ bytes, manifest: m, result: res }) => ({ bytes: bytes.slice(), manifest: m, result: res }));

  const trainStart = performance.now();
  const trainResult = await runTrainWorker({
    model: modelBytes,
    chunks: trainChunks,
    seed: roundStartSeed,
    manifest,
  });
  const trainMs = roundNum(performance.now() - trainStart, 2);

  modelBytes = trainResult.bytes;
  const nextRevision = await sha256(modelBytes);

  const rSummary = {
    round: r,
    seedRange: [roundStartSeed, roundStartSeed + config.runsPerRound - 1],
    wins,
    losses,
    truncated,
    combats,
    combatWins,
    actII,
    actIII,
    meanFloors: roundNum(totalFloors / config.runsPerRound, 3),
    tacticalExamples: trainResult.examples,
    tacticalOptimizerSteps: trainResult.optimizer_steps,
    strategicExamples: trainResult.strategic_examples,
    strategicOptimizerSteps: trainResult.strategic_optimizer_steps,
    genMs,
    trainMs,
    modelRevision: nextRevision,
  };
  roundSummaries.push(rSummary);
  console.error(
    `[round ${r}/${config.rounds}] seeds=${roundStartSeed}-${roundStartSeed + config.runsPerRound - 1} ` +
      `W/L/T=${wins}/${losses}/${truncated} actII=${actII} actIII=${actIII} meanFloors=${rSummary.meanFloors} ` +
      `combats=${combats} tacRows=${trainResult.examples} tacStep=${trainResult.optimizer_steps} ` +
      `gen=${genMs}ms train=${trainMs}ms`,
  );
}

await writeFile(values.output, new Uint8Array(modelBytes));

const finalRevision = await sha256(modelBytes);
const decoded = decodeCampaignModel(modelBytes, schema);
const metadata = {
  timestamp: new Date().toISOString(),
  config,
  seedRange: [config.startSeed, config.startSeed + config.rounds * config.runsPerRound - 1],
  initialModelRevision,
  finalModelRevision: finalRevision,
  architecture: {
    width: config.width,
    heads: config.heads,
    layers: config.layers,
    tacticalVocabSize: schema.vocab_size,
    strategicVocabSize: schema.strategic.vocab_size,
    tacticalParameters: decoded.tactical.weights.length,
    strategicParameters: decoded.strategic.weights.length,
  },
  tacticalOptimizer: {
    step: decoded.tactical.optimizer.step,
    first: summarizeArrayStats(decoded.tactical.optimizer.first),
    second: summarizeArrayStats(decoded.tactical.optimizer.second),
  },
  strategicOptimizer: {
    step: decoded.strategic.optimizer.step,
    first: summarizeArrayStats(decoded.strategic.optimizer.first),
    second: summarizeArrayStats(decoded.strategic.optimizer.second),
  },
  rounds: roundSummaries,
};

if (values["meta-output"]) {
  await writeFile(values["meta-output"], JSON.stringify(metadata, null, 2));
}
for (const w of pool) await w.terminate();
console.log(JSON.stringify(metadata, null, 2));
}
