import assert from "node:assert/strict";
import { once } from "node:events";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import { cpus } from "node:os";
import { join } from "node:path";
import { parseArgs } from "node:util";
import { isMainThread, parentPort, Worker } from "node:worker_threads";
import { gzipSync } from "node:zlib";
import { withTacticalBrowser } from "./bench/tactical_browser.mjs";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel } from "./campaign_model.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";

const wasmUrl = new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url);

function strategicBytes(model) {
  const header = new DataView(model.buffer, model.byteOffset, model.byteLength);
  return model.subarray(8, 8 + header.getUint32(4, true));
}

async function collect(workers, model, options, firstSeed, count) {
  const results = new Array(count);
  let next = 0;
  await Promise.all(workers.map(async (worker) => {
    worker.postMessage({ model });
    while (next < count) {
      const index = next++;
      const pending = once(worker, "message");
      worker.postMessage({ options: { ...options, seed: firstSeed + index } });
      const [episode] = await pending;
      results[index] = episode;
    }
  }));
  return results;
}

async function runArm(browser, workers, initial, config, backend, originalSeeds) {
  const { files, fit } = browser;
  const { options, runs, seed, budgetMs, epochs, learningRate, replayRounds = 1,
    rounds: roundLimit = Infinity, updatesPerRound, name = backend } = config;
  const schema = campaignSchemaFor(options);
  const initialStep = decodeCampaignModel(initial, schema).tactical.optimizer.step;
  const rounds = [];
  const artifacts = [];
  const history = [];
  let model = initial;
  let optimizerStep = initialStep;
  const start = performance.now();
  for (let round = 1; round <= roundLimit && performance.now() - start < budgetMs; round++) {
    const roundStart = performance.now();
    const start_seed = seed + (round - 1) * runs;
    for (let i = 0; i < runs; i++) {
      assert(!originalSeeds.has(start_seed + i), "Fresh cohort overlaps the input workload");
    }
    const model_revision = await sha256(model);
    const manifest = {
      ...options, id: `${name}:r${round}`, series_id: name, round, phase: "train",
      workload: "campaign_self_play", chunk_size: 1, chunk_count: runs, start_seed,
      learning_rate: learningRate, model_revision, tactical_replay_rounds: replayRounds,
    };
    const episodes = await collect(workers, model, { ...options, evaluation: false }, start_seed, runs);
    const rolloutMs = performance.now() - roundStart;
    const chunks = episodes.map(({ summary, gz }, chunk_index) => ({
      manifest, result: { summary, chunk_index },
      bytesBase64: Buffer.from(encodeCampaignExperience(manifest, chunk_index, gz)).toString("base64"),
    }));
    history.push(chunks);
    if (history.length > replayRounds) history.shift();
    const payload = Buffer.from(JSON.stringify({ modelBase64: model.toString("base64"), manifest, chunks: history.flat() }));
    const path = `/cohorts/${name}-${round}`;
    files.set(path, { type: "application/json", raw: payload });

    // A round that cannot start fitting within the budget contributes no trained checkpoint.
    const canFit = performance.now() - start < budgetMs;
    const trainingStart = performance.now();
    const result = canFit ? await fit(path, updatesPerRound
      ? { updates: updatesPerRound, backend }
      : { fitEpochs: epochs, backend }) : null;
    files.delete(path);
    const candidate = result && Buffer.from(result.checkpoint, "base64");
    if (candidate) {
      assert.deepEqual(strategicBytes(candidate), strategicBytes(initial));
      const step = decodeCampaignModel(candidate, schema).tactical.optimizer.step;
      assert.equal(step, optimizerStep + result.steps);
      if (updatesPerRound) assert.equal(result.steps, updatesPerRound);
    }
    const candidateSha256 = candidate && await sha256(candidate);
    const elapsedMs = performance.now() - start;
    const accepted = Boolean(candidate) && elapsedMs <= budgetMs;
    const row = {
      round, start_seed, runs, rolloutMs, fitMs: result && performance.now() - trainingStart,
      elapsedMs, accepted, model_revision, candidateSha256, steps: result?.steps, frames: result?.examples,
      trainedFrames: result?.frames, replayCohorts: history.length,
      rolloutMeanFloors: episodes.reduce((total, { summary }) => total + summary.total_floors, 0) / runs,
      rolloutWins: episodes.reduce((total, { summary }) => total + summary.wins, 0),
      rolloutActII: episodes.reduce((total, { summary }) => total + summary.act_ii, 0),
    };
    rounds.push(row);
    artifacts.push({ round, payload, candidate });
    if (accepted) {
      model = candidate;
      optimizerStep += result.steps;
    }
    console.error(`${name} round ${round} at ${(elapsedMs / 1000).toFixed(1)} s ${accepted ? "counted" : "past cutoff"}`);
  }
  const accepted = rounds.filter((round) => round.accepted);
  const report = {
    backend, name, learningRate, replayRounds, completedRounds: accepted.length, freshCampaigns: accepted.length * runs, optimizerStep,
    updates: optimizerStep - initialStep, elapsedMs: accepted.at(-1)?.elapsedMs ?? 0,
    rolloutMs: accepted.reduce((sum, x) => sum + x.rolloutMs, 0),
    fitMs: accepted.reduce((sum, x) => sum + x.fitMs, 0),
    checkpointSha256: await sha256(model), rounds,
  };
  return { report, model, artifacts };
}

async function main() {
  const { positionals, values } = parseArgs({ allowPositionals: true, options: {
    "budget-ms": { type: "string", default: "120000" },
    runs: { type: "string", default: "16" },
    seed: { type: "string", default: "72001" },
    workers: { type: "string", default: "4" },
    chrome: { type: "string" },
    output: { type: "string" },
    schedules: { type: "string" },
  } });
  assert.equal(positionals.length, 2, "Provide a workload manifest template and a starting SWC2 checkpoint");
  assert(values.output, "--output expects an artifact directory");
  const [budgetMs, runs, seed, workerCount] = [values["budget-ms"], values.runs, values.seed, values.workers].map(Number);
  assert([budgetMs, runs, workerCount].every((value) => Number.isSafeInteger(value) && value > 0));
  assert(Number.isSafeInteger(seed) && seed >= 0);
  const [templatePath, modelPath] = positionals;
  const template = JSON.parse(await readFile(templatePath, "utf8"));
  const initial = await readFile(modelPath);
  const { width, heads, layers, character, simulations, ascension, learning_rate: learningRate } = template.manifest;
  const options = { width, heads, layers, character, simulations, ascension };
  const sweep = values.schedules ? JSON.parse(await readFile(values.schedules, "utf8")) : null;
  if (values.schedules) {
    assert(sweep && typeof sweep === "object", "Schedules must be a JSON object");
    assert([sweep.rounds, sweep.updatesPerRound].every((n) => Number.isSafeInteger(n) && n > 0));
    assert(Array.isArray(sweep.schedules) && sweep.schedules.length > 0);
    const names = new Set();
    for (const { name, learningRate, replayRounds } of sweep.schedules) {
      assert(typeof name === "string" && /^[a-z][a-z0-9-]*$/.test(name) && !names.has(name));
      assert(Number.isFinite(learningRate) && learningRate > 0);
      assert(Number.isSafeInteger(replayRounds) && replayRounds > 0);
      names.add(name);
    }
  }
  const originalSeeds = new Set(template.chunks.map(({ manifest, result }) => manifest.start_seed + result.chunk_index));
  const config = { options, runs, seed, budgetMs, epochs: 3, learningRate, rolloutWorkers: Math.min(runs, workerCount) };
  await mkdir(values.output, { recursive: true });

  const workerPool = Array.from({ length: config.rolloutWorkers }, () => new Worker(new URL(import.meta.url)));
  try {
    await Promise.all(workerPool.map((worker) => once(worker, "message")));
    await withTacticalBrowser(values.chrome, async ({ files, fit, browser }) => {
      const arms = [];
      const evalChunks = template.chunks.map(({ manifest, result }) => ({ manifest, result }));
      const report = { config: sweep ? { ...config, budgetMs: null, epochs: null, rounds: sweep.rounds,
        updatesPerRound: sweep.updatesPerRound, schedules: sweep.schedules } : config,
        arms, browser: browser.product, node: process.version, cpu: cpus()[0]?.model,
        initialModelSha256: await sha256(initial), wasmSha256: await sha256(await readFile(wasmUrl)) };
      const variants = sweep
        ? sweep.schedules.map(({ name, learningRate, replayRounds }) => ({ ...config, name, learningRate, replayRounds,
          backend: "webgpu", budgetMs: Infinity, rounds: sweep.rounds, updatesPerRound: sweep.updatesPerRound }))
        : ["fourWorkers", "webgpu"].map((backend) => ({ ...config, backend }));
      for (const variant of variants) {
        const arm = await runArm({ files, fit }, workerPool, initial, variant, variant.backend, originalSeeds);
        const { name } = arm.report;
        arms.push(arm.report);
        await writeFile(join(values.output, `${name}.swc2`), arm.model);
        const dir = join(values.output, name);
        await mkdir(dir, { recursive: true });
        for (const { round, payload, candidate } of arm.artifacts) {
          await writeFile(join(dir, `r${round}.json.gz`), gzipSync(payload));
          if (candidate) await writeFile(join(dir, `r${round}.swc2`), candidate);
        }
        for (const { start_seed, runs } of arm.report.rounds) {
          for (let chunk_index = 0; chunk_index < runs; chunk_index++) {
            evalChunks.push({ manifest: { start_seed }, result: { chunk_index } });
          }
        }
        await writeFile(join(values.output, "fit.json"), JSON.stringify(report, null, 2) + "\n");
        await writeFile(join(values.output, "evaluation-source.json"), JSON.stringify({
          modelBase64: initial.toString("base64"), manifest: template.manifest, chunks: evalChunks,
        }));
      }
      console.log(JSON.stringify(report, null, 2));
    });
  } finally {
    await Promise.all(workerPool.map((worker) => worker.terminate()));
  }
}

if (isMainThread) {
  await main();
} else {
  await initWasm({ module_or_path: await readFile(wasmUrl) });
  warmup_catalog();
  let model;
  parentPort.on("message", (message) => {
    if (message.model) {
      model = message.model;
      return;
    }
    const { raw, summary } = JSON.parse(run_campaign(JSON.stringify(message.options), model));
    const gz = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
    parentPort.postMessage({ summary, gz });
  });
  parentPort.postMessage("ready");
}
