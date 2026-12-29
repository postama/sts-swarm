import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience, readCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import { withChrome } from "./chrome.mjs";
import { createSharedDictionary, materializeFrame, packFrame } from "./experience_inputs.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";
import { StrategicTrainer } from "./strategic_trainer.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

const { values } = parseArgs({
  options: {
    runs: { type: "string", default: "16" },
    "replay-rounds": { type: "string", default: "3" },
    width: { type: "string", default: "16" },
    "fit-width": { type: "string" },
    "rollout-checkpoint": { type: "string" },
    "workload-output": { type: "string" },
    heads: { type: "string", default: "2" },
    layers: { type: "string", default: "1" },
    simulations: { type: "string", default: "1" },
    character: { type: "string", default: "all" },
    seed: { type: "string", default: "101" },
    "init-seed": { type: "string" },
    repetitions: { type: "string", default: "1" },
    breakdown: { type: "boolean", default: false },
    browser: { type: "boolean", default: false },
    shards: { type: "string" },
    "batch-size": { type: "string", default: "16" },
    "eval-runs": { type: "string", default: "0" },
    "eval-start-seed": { type: "string", default: "2000000" },
    "skip-build": { type: "boolean", default: false },
    chrome: { type: "string" },
    output: { type: "string" },
  },
});

const runsPerRound = Number(values.runs);
const replayRounds = Number(values["replay-rounds"]);
const width = Number(values.width);
const fitWidth = Number(values["fit-width"] ?? width);
const heads = Number(values.heads);
const layers = Number(values.layers);
const simulations = Number(values.simulations);
const character = values.character;
const baseSeed = Number(values.seed);
const initSeed = Number(values["init-seed"] ?? values.seed);
const repetitions = Number(values.repetitions);
const batchSize = Number(values["batch-size"]);
const evalRuns = Number(values["eval-runs"]);
const evalStartSeed = Number(values["eval-start-seed"]);
const shardCounts = values.shards === undefined ? [] : values.shards.split(",").map(Number);
assert(shardCounts.every((count) => Number.isInteger(count) && count >= 1 && count <= 16),
  "--shards takes comma-separated worker counts between 1 and 16");
assert(!shardCounts.length || values.browser, "--shards requires --browser");
assert(Number.isSafeInteger(batchSize) && batchSize >= 1, "--batch-size must be a positive integer");
assert(Number.isSafeInteger(fitWidth) && fitWidth > 0 && fitWidth % heads === 0,
  "Fit width must be a positive integer divisible by the number of heads");
assert(Number.isSafeInteger(evalRuns) && evalRuns >= 0, "--eval-runs must be a nonnegative integer");
assert(!evalRuns || values.browser, "--eval-runs requires --browser");
assert(!evalRuns || fitWidth === width, "Cross-width fitting is for timing only");
assert(Number.isSafeInteger(evalStartSeed) && evalStartSeed >= 0 && Number.isSafeInteger(evalStartSeed + evalRuns),
  "--eval-start-seed and the last evaluation seed must fit in a nonnegative safe integer");
assert(!evalRuns || evalStartSeed >= baseSeed + runsPerRound * replayRounds || evalStartSeed + evalRuns <= baseSeed,
  "Training and held-out seed ranges must be disjoint");

assert(Number.isInteger(runsPerRound) && runsPerRound >= 1, "--runs must be >= 1");
assert(Number.isInteger(replayRounds) && replayRounds >= 1, "--replay-rounds must be >= 1");
assert(Number.isInteger(repetitions) && repetitions >= 1, "--repetitions must be >= 1");
assert(Number.isSafeInteger(initSeed) && initSeed >= 0, "--init-seed must be a nonnegative integer");

const mib = (bytes) => Number((bytes / (1024 * 1024)).toFixed(2));

function snapshotMemory(collect = false) {
  if (collect && typeof globalThis.gc === "function") {
    globalThis.gc();
    globalThis.gc();
  }
  const m = process.memoryUsage();
  return {
    heapUsedBytes: m.heapUsed,
    heapTotalBytes: m.heapTotal,
    arrayBuffersBytes: m.arrayBuffers,
    externalBytes: m.external,
    rssBytes: m.rss,
    heapUsedMiB: mib(m.heapUsed),
    arrayBuffersMiB: mib(m.arrayBuffers),
    externalMiB: mib(m.external),
    rssMiB: mib(m.rss),
  };
}

function recordStage(stages, name, t0) {
  const preGc = snapshotMemory(false);
  const postGc = typeof globalThis.gc === "function" ? snapshotMemory(true) : null;
  stages.push({
    stage: name,
    elapsedMs: Number((performance.now() - t0).toFixed(2)),
    preGc,
    postGc,
  });
}

async function generateWorkload() {
  const wasmBytes = await readFile(new URL("./rust_wasm/spire_wasm_bg.wasm", import.meta.url));
  await initWasm({ module_or_path: wasmBytes });
  warmup_catalog();

  const architecture = { width, heads, layers };
  const rolloutSchema = campaignSchemaFor(architecture);
  const modelU8 = values["rollout-checkpoint"]
    ? new Uint8Array(await readFile(values["rollout-checkpoint"]))
    : new Uint8Array(freshCampaignModel(initSeed, rolloutSchema));
  const rolloutRevision = await sha256(modelU8);
  const schema = fitWidth === width ? rolloutSchema : campaignSchemaFor({ ...architecture, width: fitWidth });
  const modelBytes = fitWidth === width ? modelU8 : new Uint8Array(freshCampaignModel(initSeed, schema));
  const modelRevision = fitWidth === width ? rolloutRevision : await sha256(modelBytes);
  const experienceHash = createHash("sha256");

  const seriesId = `bench-${baseSeed}`;
  const chunks = [];
  let compressedBytes = 0;
  let tacticalFrames = 0;
  let strategicRows = 0;
  let totalCombats = 0;
  let truncatedRuns = 0;
  let totalFloors = 0;
  let maxFloors = 0;
  let maxAct = 1;
  let boardSum = 0;
  let maxBoard = 0;
  let actionSum = 0;
  let maxActions = 0;
  let dictSum = 0;
  let maxDict = 0;

  let currentManifest;
  const genStart = performance.now();
  for (let round = 1; round <= replayRounds; round++) {
    const startSeed = baseSeed + (round - 1) * runsPerRound;
    const manifest = {
      id: `${seriesId}:r${round}`,
      series_id: seriesId,
      round,
      rounds: replayRounds,
      phase: "train",
      workload: "campaign_self_play",
      chunk_size: 1,
      chunk_count: runsPerRound,
      start_seed: startSeed,
      ascension: 0,
      character,
      simulations,
      width,
      heads,
      layers,
      learning_rate: 0.003,
      tactical_replay_rounds: replayRounds,
      strategic_replay_rounds: 1,
      model_revision: rolloutRevision,
    };
    if (round === replayRounds) currentManifest = { ...manifest, width: fitWidth };

    for (let index = 0; index < runsPerRound; index++) {
      const seed = startSeed + index;
      const { raw, summary } = JSON.parse(
        run_campaign(
          JSON.stringify({ seed, simulations, ascension: 0, evaluation: false, character, width, heads, layers }),
          modelU8,
        ),
      );
      const gzBase64 = gzipSync(Buffer.from(raw, "utf8")).toString("base64");
      const bytes = encodeCampaignExperience(manifest, index, gzBase64);
      experienceHash.update(bytes);
      compressedBytes += bytes.byteLength;
      const result = { chunk_index: index, summary };
      chunks.push({ bytes, manifest, result });

      const [, , strategic, tactical, dictionary] = JSON.parse(raw);
      totalCombats += summary.combats;
      truncatedRuns += summary.truncated;
      totalFloors += summary.total_floors;
      if (summary.total_floors > maxFloors) maxFloors = summary.total_floors;
      maxAct = Math.max(maxAct, 1 + summary.act_ii + summary.act_iii);
      dictSum += dictionary.length;
      if (dictionary.length > maxDict) maxDict = dictionary.length;

      for (const combat of tactical.slice(0, summary.combats)) {
        for (const [frame] of combat.frames) {
          tacticalFrames++;
          const entities = frame[0].length;
          const actions = frame[2].length;
          boardSum += entities;
          if (entities > maxBoard) maxBoard = entities;
          actionSum += actions;
          if (actions > maxActions) maxActions = actions;
        }
      }
      if (round === replayRounds && !summary.truncated) {
        strategicRows += strategic.length;
      }
    }
  }
  const generationMs = Number((performance.now() - genStart).toFixed(2));
  const episodes = chunks.length;

  return {
    schema,
    modelBytes,
    modelRevision,
    rolloutRevision,
    experienceSha256: experienceHash.digest("hex"),
    manifest: currentManifest,
    chunks,
    workload: {
      runsPerRound,
      replayRounds,
      episodes,
      tacticalFrames,
      strategicRows,
      totalCombats,
      truncatedRuns,
      compressedBytes,
      compressedMiB: mib(compressedBytes),
      avgFloors: Number((totalFloors / episodes).toFixed(2)),
      maxFloors,
      maxActReached: maxAct,
      avgBoardEntities: tacticalFrames ? Number((boardSum / tacticalFrames).toFixed(2)) : 0,
      maxBoardEntities: maxBoard,
      avgLegalActions: tacticalFrames ? Number((actionSum / tacticalFrames).toFixed(2)) : 0,
      maxLegalActions: maxActions,
      avgDictEntries: Number((dictSum / episodes).toFixed(2)),
      maxDictEntries: maxDict,
      generationMs,
    },
  };
}

async function measureInputBreakdown(chunks, schema) {
  const shared = createSharedDictionary(schema);
  const totals = {
    frames: 0,
    entity_fields: 0,
    entity_mask: 0,
    entity_owners: 0,
    actor_entity_idx: 0,
    actor_mask: 0,
    action_owners: 0,
    action_scalars: 0,
    actor_deltas: 0,
    actor_affected: 0,
    legal_mask: 0,
    tokens: 0,
    token_numbers: 0,
    token_owners: 0,
    joinIndices: 0,
    joinOffsets: 0,
    totalArrayBufferBytes: 0,
  };
  for (const { bytes, manifest, result } of chunks) {
    const episode = await readCampaignExperience(bytes, manifest, result);
    const resolveToken = shared.forEpisode(episode.dictionary);
    for (const combat of episode.tactical.slice(0, episode.summary.combats)) {
      for (const [frame] of combat.frames) {
        const inputs = materializeFrame(packFrame(frame, resolveToken), shared.entries);
        totals.frames++;
        // joinValues shares the same ArrayBuffer as joinIndices, so only count joinIndices once.
        for (const key of Object.keys(totals)) {
          if (key === "frames" || key === "totalArrayBufferBytes") continue;
          const b = inputs[key].byteLength;
          totals[key] += b;
          totals.totalArrayBufferBytes += b;
        }
      }
    }
  }
  const perFrameKiB = {};
  for (const [key, bytes] of Object.entries(totals)) {
    if (key === "frames") continue;
    perFrameKiB[key] = Number((bytes / totals.frames / 1024).toFixed(3));
  }
  return {
    frames: totals.frames,
    totalMiB: mib(totals.totalArrayBufferBytes),
    avgFrameKiB: perFrameKiB.totalArrayBufferBytes,
    perFrameKiB,
  };
}

async function runNodeTrainingPass(workloadData, trainCampaign) {
  const stages = [];
  const t0 = performance.now();
  recordStage(stages, "initial_worker", t0);

  // Clone chunks & model for this pass so the benchmark can repeat cleanly.
  const modelCopy = workloadData.modelBytes.slice(0);
  const chunksCopy = workloadData.chunks.map(({ bytes, manifest, result }) => ({
    bytes: bytes.slice(),
    manifest,
    result,
  }));
  recordStage(stages, "compressed_chunks_loaded", t0);

  let result;
  globalThis.self.postMessage = (msg) => {
    if (msg.epoch) {
      if (msg.epoch === 3) recordStage(stages, msg.brain.toLowerCase() + "_trained", t0);
    } else {
      result = msg;
      if (!msg.error) recordStage(stages, "encoded_outputs", t0);
    }
  };

  // Instrument Trainer prototype methods to capture exact stage boundaries without
  // modifying production train_worker.mjs.
  const origStratMeanLoss = StrategicTrainer.prototype.meanLoss;
  const origTactMeanLoss = TacticalTrainer.prototype.meanLoss;
  const origForward = TacticalTrainer.prototype.forward;
  const origTactStep = TacticalTrainer.prototype.step;
  const timings = {
    strategic: { targetForwardMs: 0, forwardBackwardMs: 0, diagnosticMs: 0, adamMs: 0 },
    tactical: { forwardBackwardMs: 0, diagnosticMs: 0, adamMs: 0 },
  };
  let experienceRecorded = false;
  let stratInitialDone = false;
  let tactInitialDone = false;
  let stepCount = 0;

  const ensureExperienceRecorded = () => {
    if (!experienceRecorded) {
      experienceRecorded = true;
      recordStage(stages, "experience_decoded", t0);
    }
  };

  StrategicTrainer.prototype.meanLoss = function (...args) {
    ensureExperienceRecorded();
    const start = performance.now();
    const res = origStratMeanLoss.apply(this, args);
    timings.strategic.diagnosticMs += performance.now() - start;
    if (!stratInitialDone) {
      stratInitialDone = true;
      recordStage(stages, "strategic_initial_loss", t0);
    }
    return res;
  };
  TacticalTrainer.prototype.meanLoss = function (...args) {
    ensureExperienceRecorded();
    const start = performance.now();
    const res = origTactMeanLoss.apply(this, args);
    timings.tactical.diagnosticMs += performance.now() - start;
    if (!tactInitialDone) {
      tactInitialDone = true;
      recordStage(stages, "tactical_initial_loss", t0);
    }
    return res;
  };
  TacticalTrainer.prototype.forward = function (inputs, labels, gradients) {
    if (labels && !gradients) return origForward.call(this, inputs, labels, gradients);
    const start = performance.now();
    const result = origForward.call(this, inputs, labels, gradients);
    const brain = this instanceof StrategicTrainer ? timings.strategic : timings.tactical;
    if (gradients) brain.forwardBackwardMs += performance.now() - start;
    else if (brain === timings.strategic) brain.targetForwardMs += performance.now() - start;
    return result;
  };
  TacticalTrainer.prototype.step = function (...args) {
    const s0 = performance.now();
    const result = origTactStep.apply(this, args);
    const elapsed = performance.now() - s0;
    if (this instanceof StrategicTrainer) {
      timings.strategic.adamMs += elapsed;
    } else {
      timings.tactical.adamMs += elapsed;
      stepCount++;
    }
    return result;
  };

  let peakArrayBuffersPreGc = 0;
  let peakHeapUsedPreGc = 0;
  let peakArrayBuffersPostGc = 0;
  let peakHeapUsedPostGc = 0;
  let peakRssBytes = 0;

  try {
    const trainStart = performance.now();
    await trainCampaign({
      model: modelCopy,
      chunks: chunksCopy,
      seed: workloadData.manifest.start_seed,
      manifest: workloadData.manifest,
    }, (trainer, examples, seed) => trainer.epoch(examples, seed, batchSize));
    if (result.error) throw new Error(result.error);
    const totalTrainMs = Number((performance.now() - trainStart).toFixed(2));
    const outputModelSha256 = await sha256(result.bytes);
    const analyticsSha256 = await sha256(result.analyticsBytes);

    // Release local references before final GC sample.
    chunksCopy.length = 0;
    recordStage(stages, "released_post_gc", t0);

    for (const s of stages) {
      if (s.preGc.arrayBuffersBytes > peakArrayBuffersPreGc) peakArrayBuffersPreGc = s.preGc.arrayBuffersBytes;
      if (s.preGc.heapUsedBytes > peakHeapUsedPreGc) peakHeapUsedPreGc = s.preGc.heapUsedBytes;
      if (s.preGc.rssBytes > peakRssBytes) peakRssBytes = s.preGc.rssBytes;
      if (s.postGc) {
        if (s.postGc.arrayBuffersBytes > peakArrayBuffersPostGc) peakArrayBuffersPostGc = s.postGc.arrayBuffersBytes;
        if (s.postGc.heapUsedBytes > peakHeapUsedPostGc) peakHeapUsedPostGc = s.postGc.heapUsedBytes;
      }
    }

    const tacticalEpochMs = result.epochs.reduce((sum, [, ms]) => sum + ms, 0);
    const strategicEpochMs = result.strategic_epochs.reduce((sum, [, ms]) => sum + ms, 0);

    return {
      totalTrainMs,
      optimizerStepMs: Number(timings.tactical.adamMs.toFixed(2)),
      optimizerStepCount: stepCount,
      timings,
      tacticalExamplesPerSec: tacticalEpochMs > 0
        ? Number(((result.examples * result.epochs.length) / (tacticalEpochMs / 1000)).toFixed(2))
        : 0,
      strategicExamplesPerSec: strategicEpochMs > 0
        ? Number(((result.strategic_examples * result.strategic_epochs.length) / (strategicEpochMs / 1000)).toFixed(2))
        : 0,
      peaks: {
        preGcArrayBuffersMiB: mib(peakArrayBuffersPreGc),
        postGcArrayBuffersMiB: mib(peakArrayBuffersPostGc),
        preGcHeapUsedMiB: mib(peakHeapUsedPreGc),
        postGcHeapUsedMiB: mib(peakHeapUsedPostGc),
        rssMiB: mib(peakRssBytes),
      },
      stages,
      report: {
        outputModelSha256,
        analyticsSha256,
        outputModelBytes: result.bytes.byteLength,
        analyticsBytes: result.analyticsBytes.byteLength,
        examples: result.examples,
        initial_loss: result.initial_loss,
        epochs: result.epochs.map(([loss, ms]) => [loss, Number(ms.toFixed(2))]),
        optimizer_steps: result.optimizer_steps,
        strategic_examples: result.strategic_examples,
        strategic_initial_loss: result.strategic_initial_loss,
        strategic_epochs: result.strategic_epochs.map(([loss, ms]) => [loss, Number(ms.toFixed(2))]),
        strategic_optimizer_steps: result.strategic_optimizer_steps,
      },
    };
  } finally {
    StrategicTrainer.prototype.meanLoss = origStratMeanLoss;
    TacticalTrainer.prototype.meanLoss = origTactMeanLoss;
    TacticalTrainer.prototype.forward = origForward;
    TacticalTrainer.prototype.step = origTactStep;
    delete globalThis.self.postMessage;
  }
}

function workloadPayload({ modelBytes, manifest, chunks }) {
  return JSON.stringify({
    modelBase64: Buffer.from(modelBytes).toString("base64"),
    manifest,
    chunks: chunks.map(({ bytes, manifest, result }) => ({
      bytesBase64: Buffer.from(bytes).toString("base64"),
      manifest,
      result,
    })),
  });
}

async function runBrowserTrainingPass(workloadData, payload) {
  const files = await loadSwarmAssets(values["skip-build"]);
  if (shardCounts.length || batchSize !== 16) {
    for (const name of ["tactical_shards.mjs", "tactical_shard_worker.mjs", "tactical_shard_bench_worker.mjs"]) {
      files.set(`/${name}`, { type: "text/javascript", raw: await readFile(new URL(name, import.meta.url)) });
    }
  }
  const benchHtml = `<!doctype html><meta charset="utf-8"><title>Training Memory Bench</title><script type="module">
    window.swarmStatus = () => ({ ok: true });
    import { campaignSchemaFor, decodeCampaignModel } from "/campaign_model.mjs";
    let reference;
    window.__runBench = async (payloadUrl, tacticalShards, batchSize, includeCheckpoint) => {
      const res = await fetch(payloadUrl);
      const { modelBase64, manifest, chunks } = await res.json();
      const decodeB64 = (b64) => {
        const bin = atob(b64);
        const out = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
        return out;
      };
      const model = decodeB64(modelBase64).buffer;
      const decodedChunks = chunks.map((c) => ({
        bytes: decodeB64(c.bytesBase64),
        manifest: c.manifest,
        result: c.result,
      }));
      const module = tacticalShards || batchSize !== 16
        ? "/tactical_shard_bench_worker.mjs" : "/train_worker.mjs";
      const worker = new Worker(module, { type: "module" });
      const started = performance.now();
      const epochs = [];
      try {
        const out = await new Promise((resolve, reject) => {
          worker.onerror = (e) => reject(new Error(e.message));
          worker.onmessage = ({ data }) => {
            if (data.error) reject(new Error(data.error));
            else if (data.epoch) epochs.push({ ...data, atMs: performance.now() - started });
            else resolve(data);
          };
          worker.postMessage(
            { model, chunks: decodedChunks, seed: manifest.start_seed, manifest, tacticalShards, batchSize },
            [model, ...decodedChunks.map(({ bytes }) => bytes.buffer)],
          );
        });
        const elapsedMs = performance.now() - started;
        const hex = async (buf) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", buf)))
          .map((b) => b.toString(16).padStart(2, "0")).join("");
        const schema = campaignSchemaFor(manifest);
        const decoded = decodeCampaignModel(out.bytes, schema);
        const maxDifference = (a, b) => a.reduce((max, value, i) => Math.max(max, Math.abs(value - b[i])), 0);
        if (!tacticalShards) reference = decoded;
        let offset = 0;
        let worstTacticalWeight = { name: null, maxDifference: 0 };
        for (const { name, shape } of schema.weights) {
          const end = offset + shape.reduce((size, dimension) => size * dimension, 1);
          const max = maxDifference(decoded.tactical.weights.subarray(offset, end), reference.tactical.weights.subarray(offset, end));
          if (max > worstTacticalWeight.maxDifference) worstTacticalWeight = { name, maxDifference: max };
          offset = end;
        }
        return {
          tacticalShards,
          ...(includeCheckpoint ? { checkpoint: new Uint8Array(out.bytes).toBase64() } : {}),
          worstTacticalWeight,
          tacticalAdamFirstMaxDifference: maxDifference(decoded.tactical.optimizer.first, reference.tactical.optimizer.first),
          tacticalAdamSecondMaxDifference: maxDifference(decoded.tactical.optimizer.second, reference.tactical.optimizer.second),
          strategicWeightMaxDifference: maxDifference(decoded.strategic.weights, reference.strategic.weights),
          tacticalEpochs: out.epochs,
          strategicEpochs: out.strategic_epochs,
          elapsedMs: Number(elapsedMs.toFixed(2)),
          outputModelSha256: await hex(out.bytes),
          analyticsSha256: await hex(out.analyticsBytes),
          examples: out.examples,
          initial_loss: out.initial_loss,
          optimizer_steps: out.optimizer_steps,
          strategic_examples: out.strategic_examples,
          strategic_initial_loss: out.strategic_initial_loss,
          strategic_optimizer_steps: out.strategic_optimizer_steps,
          epochEvents: epochs.length,
        };
      } finally {
        worker.terminate();
      }
    };
  </script>`;
  files.set("/__training_bench.html", { type: "text/html", raw: Buffer.from(benchHtml) });

  files.set("/__training_payload.json", { type: "application/json", raw: Buffer.from(payload) });

  const { server, origin } = await serve(files);
  try {
    return await withChrome(values.chrome, async (devtools, browserInfo) => {
      const tab = await devtools.open(`${origin}/__training_bench.html`);
      const workerSamples = [];
      let workerSessionId = null;

      await devtools.call("Target.setAutoAttach", {
        autoAttach: true,
        waitForDebuggerOnStart: false,
        flatten: true,
      }, tab.sessionId);

      const onMessage = ({ data }) => {
        const msg = JSON.parse(data);
        if (msg.method === "Target.attachedToTarget" && msg.params?.targetInfo?.type === "worker") {
          workerSessionId = msg.params.sessionId;
        } else if (msg.method === "Target.detachedFromTarget" && msg.params?.sessionId === workerSessionId) {
          workerSessionId = null;
        }
      };
      devtools.socket.addEventListener("message", onMessage);

      // Keep DevTools heap probes out of every timed comparison.
      let polling = !shardCounts.length;
      const pollLoop = (async () => {
        while (polling) {
          if (workerSessionId) {
            try {
              const usage = await devtools.call("Runtime.getHeapUsage", {}, workerSessionId);
              workerSamples.push({
                usedSizeBytes: usage.usedSize,
                totalSizeBytes: usage.totalSize,
                usedMiB: mib(usage.usedSize),
                totalMiB: mib(usage.totalSize),
              });
            } catch {}
          }
          await new Promise((r) => setTimeout(r, 150));
        }
      })();

      const runTrial = (count) => devtools.evaluate(tab.sessionId,
        `window.__runBench("/__training_payload.json", ${count}, ${batchSize}, ${evalRuns > 0})`);
      let result;
      try {
        result = await runTrial(0);
      } finally {
        polling = false;
        await pollLoop;
        devtools.socket.removeEventListener("message", onMessage);
      }

      const sharded = [];
      const outputDigests = new Map([[1, result.outputModelSha256]]);
      for (const count of shardCounts) {
        const trial = await runTrial(count);
        for (const key of ["analyticsSha256", "examples", "optimizer_steps", "strategic_examples", "strategic_optimizer_steps"]) {
          assert.equal(trial[key], result[key], `${count} shards: ${key}`);
        }
        assert.equal(trial.strategicWeightMaxDifference, 0);
        if (outputDigests.has(count)) assert.equal(trial.outputModelSha256, outputDigests.get(count));
        outputDigests.set(count, trial.outputModelSha256);
        sharded.push(trial);
      }

      const peakWorkerHeapUsedMiB = workerSamples.length
        ? Math.max(...workerSamples.map((s) => s.usedMiB))
        : null;
      const peakWorkerHeapTotalMiB = workerSamples.length
        ? Math.max(...workerSamples.map((s) => s.totalMiB))
        : null;

      const evaluation = evalRuns ? evaluateCheckpoints(result, sharded, workloadData.manifest) : null;
      return {
        browserProduct: browserInfo?.product ?? null,
        ...result,
        ...(sharded.length ? { sharded } : {}),
        ...(evaluation ? { evaluation } : {}),
        workerSampleCount: workerSamples.length,
        peakWorkerHeapUsedMiB,
        peakWorkerHeapTotalMiB,
        note: "Chrome Runtime.getHeapUsage reports V8 JS heap in the worker; ArrayBuffer backing stores are tracked outside usedSize in Chrome CDP.",
      };
    });
  } finally {
    server.close();
  }
}

function evaluateCheckpoints(serial, sharded, manifest) {
  const outcomesByRevision = new Map();
  const options = { width, heads, layers, simulations, character, ascension: manifest.ascension, evaluation: true };
  const checkpoints = [serial, ...sharded].map((trial) => {
    const { outputModelSha256: revision, tacticalShards } = trial;
    const model = Uint8Array.fromBase64(trial.checkpoint);
    delete trial.checkpoint;
    if (!outcomesByRevision.has(revision)) {
      const outcomes = Array.from({ length: evalRuns }, (_, index) => {
        const seed = evalStartSeed + index;
        const { summary } = JSON.parse(run_campaign(JSON.stringify({ ...options, seed }), model));
        return { seed, floors: summary.total_floors, wins: summary.wins, truncated: summary.truncated };
      });
      outcomesByRevision.set(revision, outcomes);
    }
    const outcomes = outcomesByRevision.get(revision);
    const reference = outcomesByRevision.get(serial.outputModelSha256);
    const totals = outcomes.reduce((total, run, index) => {
      const delta = run.floors - reference[index].floors;
      total.floors += run.floors;
      total.wins += run.wins;
      total.truncated += run.truncated;
      total.floorDelta += delta;
      total[delta > 0 ? "better" : delta < 0 ? "worse" : "tied"]++;
      return total;
    }, { floors: 0, wins: 0, truncated: 0, floorDelta: 0, better: 0, tied: 0, worse: 0 });
    const { floors, floorDelta, ...counts } = totals;
    return { tacticalShards, revision, meanFloors: floors / evalRuns, meanFloorDelta: floorDelta / evalRuns, ...counts, outcomes };
  });
  return { runs: evalRuns, startSeed: evalStartSeed, simulations, checkpoints };
}

const workloadData = await generateWorkload();
const payload = values.browser || values["workload-output"] ? workloadPayload(workloadData) : null;
if (values["workload-output"]) await writeFile(values["workload-output"], payload);
const breakdown = values.breakdown ? await measureInputBreakdown(workloadData.chunks, workloadData.schema) : null;

const runs = [];
// The worker module installs onmessage once, even across repeated imports.
const prevSelf = globalThis.self;
globalThis.self = {};
try {
  const { trainCampaign } = await import("./train_worker.mjs");
  for (let rep = 0; rep < repetitions; rep++) {
    runs.push(await runNodeTrainingPass(workloadData, trainCampaign));
  }
} finally {
  globalThis.self = prevSelf;
}

const browserResult = values.browser ? await runBrowserTrainingPass(workloadData, payload) : null;

const summary = {
  timestamp: new Date().toISOString(),
  commit: execFileSync("git", ["rev-parse", "HEAD"], { encoding: "utf8" }).trim(),
  host: {
    platform: platform(),
    arch: arch(),
    cpu: cpus()[0]?.model,
    logicalCpus: cpus().length,
    memoryBytes: totalmem(),
    nodeVersion: process.version,
    exposeGc: typeof globalThis.gc === "function",
  },
  config: { runsPerRound, replayRounds, width, fitWidth, heads, layers, simulations, character, baseSeed, initSeed, repetitions, batchSize },
  inputModelSha256: workloadData.modelRevision,
  rolloutModelSha256: workloadData.rolloutRevision,
  experienceSha256: workloadData.experienceSha256,
  workload: workloadData.workload,
  breakdown,
  runs,
  browser: browserResult,
};

if (values.output) {
  await writeFile(values.output, JSON.stringify(summary, null, 2));
}

const last = runs.at(-1);
console.log(JSON.stringify({
  workload: summary.workload,
  breakdown: summary.breakdown,
  peaks: last.peaks,
  totalTrainMs: last.totalTrainMs,
  tacticalExamplesPerSec: last.tacticalExamplesPerSec,
  strategicExamplesPerSec: last.strategicExamplesPerSec,
  stages: last.stages.map((s) => ({
    stage: s.stage,
    elapsedMs: s.elapsedMs,
    preHeapMiB: s.preGc.heapUsedMiB,
    preABMiB: s.preGc.arrayBuffersMiB,
    postHeapMiB: s.postGc?.heapUsedMiB ?? null,
    postABMiB: s.postGc?.arrayBuffersMiB ?? null,
  })),
  report: {
    outputModelSha256: last.report.outputModelSha256,
    analyticsSha256: last.report.analyticsSha256,
    examples: last.report.examples,
    initial_loss: last.report.initial_loss,
    epochs: last.report.epochs,
    optimizer_steps: last.report.optimizer_steps,
    strategic_examples: last.report.strategic_examples,
    strategic_initial_loss: last.report.strategic_initial_loss,
    strategic_epochs: last.report.strategic_epochs,
    strategic_optimizer_steps: last.report.strategic_optimizer_steps,
  },
  browser: browserResult,
}, null, 2));
