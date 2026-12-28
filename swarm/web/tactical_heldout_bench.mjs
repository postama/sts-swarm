import assert from "node:assert/strict";
import { readFile, writeFile } from "node:fs/promises";
import { parseArgs } from "node:util";
import { isMainThread, parentPort, Worker, workerData } from "node:worker_threads";
import { sha256 } from "./blobs.mjs";
import { campaignSchemaFor, decodeCampaignModel } from "./campaign_model.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const wasmUrl = new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url);


function random(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6D2B79F5) | 0;
    let bits = Math.imul(state ^ (state >>> 15), state | 1);
    bits ^= bits + Math.imul(bits ^ (bits >>> 7), bits | 61);
    return ((bits ^ (bits >>> 14)) >>> 0) / 4294967296;
  };
}

async function evaluatePanel(seeds, models, options, workerCount) {
  const panel = new Array(seeds.length);
  let nextSeed = 0;
  const workers = Array.from({ length: Math.min(workerCount, seeds.length) }, () =>
    new Worker(new URL(import.meta.url), { workerData: { models, options } }));
  try {
    await Promise.all(workers.map((worker) => new Promise((resolve, reject) => {
      let active;
      function dispatch() {
        active = nextSeed++;
        if (active >= seeds.length) resolve();
        else worker.postMessage(seeds[active]);
      }
      worker.on("message", (outcome) => {
        panel[active] = outcome;
        dispatch();
      });
      worker.once("error", reject);
      worker.once("exit", (code) => {
        if (active < seeds.length) reject(new Error(`Evaluation worker exited before its result (${code})`));
      });
      dispatch();
    })));
    return panel;
  } finally {
    await Promise.all(workers.map((worker) => worker.terminate()));
  }
}

function scorePanel(panel, backend) {
  const entries = panel.map(({ results }) => results[backend]);
  return {
    meanFloors: entries.reduce((sum, result) => sum + result.total_floors, 0) / entries.length,
    wins: entries.reduce((sum, result) => sum + result.wins, 0),
    actII: entries.reduce((sum, result) => sum + result.act_ii, 0),
    truncated: entries.reduce((sum, result) => sum + result.truncated, 0),
    combatWins: entries.reduce((sum, result) => sum + result.combat_wins, 0),
    combats: entries.reduce((sum, result) => sum + result.combats, 0),
  };
}

function pairedFloors(pairs, cpu = "fourWorkers", gpu = "webgpu") {
  if (!pairs.length) return null;
  const deltas = pairs.map(({ results }) => results[gpu].total_floors - results[cpu].total_floors);
  const mean = deltas.reduce((sum, delta) => sum + delta, 0) / deltas.length;
  const next = random(0x57504755);
  const draws = Array.from({ length: 10000 }, () => {
    let sum = 0;
    for (let i = 0; i < deltas.length; i++) sum += deltas[Math.floor(next() * deltas.length)];
    return sum / deltas.length;
  }).sort((a, b) => a - b);
  return {
    pairs: pairs.length, mean, interval95: [draws[250], draws[9749]],
    better: deltas.filter((delta) => delta > 0).length,
    tied: deltas.filter((delta) => delta === 0).length,
    worse: deltas.filter((delta) => delta < 0).length,
  };
}

function strategicBytes(model) {
  const header = new DataView(model.buffer, model.byteOffset, model.byteLength);
  return model.subarray(8, 8 + header.getUint32(4, true));
}

async function main() {
  const { positionals, values } = parseArgs({ allowPositionals: true, options: {
    runs: { type: "string", default: "128" },
    seed: { type: "string", default: "2170000" },
    workers: { type: "string", default: "4" },
    "matched-cpu": { type: "string" },
    "matched-webgpu": { type: "string" },
    checkpoint: { type: "string", multiple: true },
    reference: { type: "string", default: "start" },
    output: { type: "string" },
  } });
  const [workloadPath, cpuPath, gpuPath] = positionals;
  const named = values.checkpoint ?? [];
  assert(positionals.length === 3 || (positionals.length === 1 && named.length),
    "Provide a workload and two checkpoints, or a workload with --checkpoint NAME=PATH");
  const [runs, startSeed, workers] = [values.runs, values.seed, values.workers].map(Number);
  assert(Number.isSafeInteger(runs) && runs > 0 && Number.isSafeInteger(workers) && workers > 0);
  assert(Number.isSafeInteger(startSeed) && startSeed >= 0 && Number.isSafeInteger(startSeed + runs));
  const { modelBase64, manifest, chunks } = JSON.parse(await readFile(workloadPath, "utf8"));
  const heldOut = Array.from({ length: runs }, (_, i) => startSeed + i);
  const trainingSeeds = new Set(chunks.map(({ manifest, result }) => manifest.start_seed + result.chunk_index));
  assert(heldOut.every((seed) => !trainingSeeds.has(seed)), "Held-out seeds overlap recorded training runs");
  const models = { start: Buffer.from(modelBase64, "base64") };
  if (cpuPath) models.fourWorkers = await readFile(cpuPath);
  if (gpuPath) models.webgpu = await readFile(gpuPath);
  if (values["matched-cpu"]) models.matchedCpu = await readFile(values["matched-cpu"]);
  if (values["matched-webgpu"]) models.matchedWebgpu = await readFile(values["matched-webgpu"]);
  for (const spec of named) {
    const equal = spec.indexOf("=");
    const name = spec.slice(0, equal);
    assert(equal > 0 && /^[a-z][a-z0-9-]*$/.test(name) && !Object.hasOwn(models, name),
      "Expected a unique checkpoint name in NAME=PATH");
    models[name] = await readFile(spec.slice(equal + 1));
  }
  assert(Object.hasOwn(models, values.reference), "Reference checkpoint is missing");
  if (models.matchedCpu || models.matchedWebgpu) assert(models.fourWorkers && models.webgpu);
  const { width, heads, layers, character, simulations, ascension } = manifest;
  const options = { width, heads, layers, character, simulations, ascension, evaluation: true };
  const schema = campaignSchemaFor(options);
  for (const bytes of Object.values(models)) {
    decodeCampaignModel(bytes, schema);
    assert.deepEqual(strategicBytes(bytes), strategicBytes(models.start), "Strategic checkpoint changed");
  }

  const start = performance.now();
  const panel = await evaluatePanel(heldOut, models, options, workers);
  const report = {
    options, startSeed, runs, elapsedMs: performance.now() - start,
    wasmSha256: await sha256(await readFile(wasmUrl)),
    models: Object.fromEntries(await Promise.all(Object.entries(models).map(async ([backend, bytes]) =>
      [backend, { sha256: await sha256(bytes), ...scorePanel(panel, backend) }]))),
  };
  if (models.fourWorkers && models.webgpu) {
    report.pairedFloors = pairedFloors(panel);
    report.uncappedPairedFloors = pairedFloors(panel.filter(({ results }) =>
      !results.fourWorkers.truncated && !results.webgpu.truncated));
  }
  if (named.length) {
    const reference = values.reference;
    report.reference = reference;
    report.comparisons = Object.fromEntries(Object.keys(models).filter((name) => name !== reference).map((name) =>
      [name, {
        all: pairedFloors(panel, reference, name),
        uncapped: pairedFloors(panel.filter(({ results }) =>
          !results[reference].truncated && !results[name].truncated), reference, name),
      }]));
  }
  if (models.matchedCpu || models.matchedWebgpu) {
    const cpu = models.matchedCpu ? "matchedCpu" : "fourWorkers";
    const gpu = models.matchedWebgpu ? "matchedWebgpu" : "webgpu";
    report.matchedCohortFloors = pairedFloors(panel, cpu, gpu);
    report.uncappedMatchedCohortFloors = pairedFloors(
      panel.filter(({ results }) => !results[cpu].truncated && !results[gpu].truncated), cpu, gpu);
  }
  if (values.output) await writeFile(values.output, JSON.stringify({ ...report, panel }, null, 2) + "\n");
  console.log(JSON.stringify(report, null, 2));
}

if (isMainThread) {
  await main();
} else {
  await initWasm({ module_or_path: await readFile(wasmUrl) });
  warmup_catalog();
  const { models, options } = workerData;
  parentPort.on("message", (seed) => {
    const config = JSON.stringify({ ...options, seed });
    const results = Object.fromEntries(Object.entries(models).map(([backend, bytes]) =>
      [backend, JSON.parse(run_campaign(config, bytes)).summary]));
    parentPort.postMessage({ seed, results });
  });
}
