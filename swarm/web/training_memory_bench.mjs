import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFile, writeFile } from "node:fs/promises";
import { arch, cpus, platform, totalmem } from "node:os";
import { parseArgs } from "node:util";
import { gzipSync } from "node:zlib";
import { sha256 } from "./blobs.mjs";
import { encodeCampaignExperience, readCampaignExperience } from "./campaign_experience.mjs";
import { campaignSchemaFor, freshCampaignModel } from "./campaign_model.mjs";
import { withChrome } from "./chrome.mjs";
import { frameInputs } from "./experience_inputs.mjs";
import { loadSwarmAssets, serve } from "./hosting.mjs";
import initWasm, { run_campaign, warmup_catalog } from "./rust_wasm/spire_wasm.js";
import { StrategicTrainer } from "./strategic_trainer.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

const { values } = parseArgs({
  options: {
    runs: { type: "string", default: "16" },
    "replay-rounds": { type: "string", default: "3" },
    width: { type: "string", default: "16" },
    heads: { type: "string", default: "2" },
    layers: { type: "string", default: "1" },
    simulations: { type: "string", default: "1" },
    character: { type: "string", default: "all" },
    seed: { type: "string", default: "101" },
    repetitions: { type: "string", default: "1" },
    breakdown: { type: "boolean", default: false },
    browser: { type: "boolean", default: false },
    "skip-build": { type: "boolean", default: false },
    chrome: { type: "string" },
    output: { type: "string" },
  },
});

const runsPerRound = Number(values.runs);
const replayRounds = Number(values["replay-rounds"]);
const width = Number(values.width);
const heads = Number(values.heads);
const layers = Number(values.layers);
const simulations = Number(values.simulations);
const character = values.character;
const baseSeed = Number(values.seed);
const repetitions = Number(values.repetitions);

assert(Number.isInteger(runsPerRound) && runsPerRound >= 1, "--runs must be >= 1");
assert(Number.isInteger(replayRounds) && replayRounds >= 1, "--replay-rounds must be >= 1");
assert(Number.isInteger(repetitions) && repetitions >= 1, "--repetitions must be >= 1");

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
  const schema = campaignSchemaFor(architecture);
  const modelBytes = freshCampaignModel(baseSeed, schema);
  const modelRevision = await sha256(modelBytes);
  const modelU8 = new Uint8Array(modelBytes);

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
      model_revision: modelRevision,
    };
    if (round === replayRounds) currentManifest = manifest;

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
      compressedBytes += bytes.byteLength;
      const result = { chunk_index: index, summary };
      chunks.push({ bytes, manifest, result });

      const [, , strategic, tactical, dictionary] = JSON.parse(raw);
      totalCombats += summary.combats;
      truncatedRuns += summary.truncated;
      totalFloors += summary.total_floors;
      if (summary.total_floors > maxFloors) maxFloors = summary.total_floors;
      const estAct = summary.total_floors > 34 ? 3 : summary.total_floors > 17 ? 2 : 1;
      if (estAct > maxAct) maxAct = estAct;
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
    for (const combat of episode.tactical.slice(0, episode.summary.combats)) {
      for (const [frame] of combat.frames) {
        const inputs = frameInputs(frame, schema, episode.dictionary);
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

async function runNodeTrainingPass(workloadData) {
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

  let completion;
  const done = Promise.withResolvers();
  const prevSelf = globalThis.self;
  globalThis.self = {
    postMessage(msg) {
      if (msg.error) {
        done.reject(new Error(msg.error));
      } else if (msg.epoch) {
        if (msg.brain === "Strategic" && msg.epoch === 3) {
          recordStage(stages, "strategic_trained", t0);
        } else if (msg.brain === "Tactical" && msg.epoch === 3) {
          recordStage(stages, "tactical_trained", t0);
        }
      } else {
        recordStage(stages, "encoded_outputs", t0);
        completion = msg;
        done.resolve(msg);
      }
    },
  };

  // Instrument Trainer prototype methods to capture exact stage boundaries without
  // modifying production train_worker.mjs.
  const origStratMeanLoss = StrategicTrainer.prototype.meanLoss;
  const origTactMeanLoss = TacticalTrainer.prototype.meanLoss;
  const origTactStep = TacticalTrainer.prototype.step;
  let experienceRecorded = false;
  let stratInitialDone = false;
  let tactInitialDone = false;
  let stepMs = 0;
  let stepCount = 0;

  const ensureExperienceRecorded = () => {
    if (!experienceRecorded) {
      experienceRecorded = true;
      recordStage(stages, "experience_decoded", t0);
    }
  };

  StrategicTrainer.prototype.meanLoss = function (...args) {
    ensureExperienceRecorded();
    const res = origStratMeanLoss.apply(this, args);
    if (!stratInitialDone) {
      stratInitialDone = true;
      recordStage(stages, "strategic_initial_loss", t0);
    }
    return res;
  };
  TacticalTrainer.prototype.meanLoss = function (...args) {
    ensureExperienceRecorded();
    const res = origTactMeanLoss.apply(this, args);
    if (!tactInitialDone) {
      tactInitialDone = true;
      recordStage(stages, "tactical_initial_loss", t0);
    }
    return res;
  };
  TacticalTrainer.prototype.step = function (...args) {
    const s0 = performance.now();
    try {
      return origTactStep.apply(this, args);
    } finally {
      stepMs += performance.now() - s0;
      stepCount++;
    }
  };

  let peakArrayBuffersPreGc = 0;
  let peakHeapUsedPreGc = 0;
  let peakArrayBuffersPostGc = 0;
  let peakHeapUsedPostGc = 0;
  let peakRssBytes = 0;

  try {
    await import("./train_worker.mjs");
    const trainStart = performance.now();
    await globalThis.self.onmessage({
      data: {
        model: modelCopy,
        chunks: chunksCopy,
        seed: workloadData.manifest.start_seed,
        manifest: workloadData.manifest,
      },
    });
    const result = await done.promise;
    const totalTrainMs = Number((performance.now() - trainStart).toFixed(2));
    const outputModelSha256 = await sha256(result.bytes);
    const analyticsSha256 = await sha256(result.analyticsBytes);

    // Release local references before final GC sample.
    completion = null;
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
      optimizerStepMs: Number(stepMs.toFixed(2)),
      optimizerStepCount: stepCount,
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
    TacticalTrainer.prototype.step = origTactStep;
    globalThis.self = prevSelf;
  }
}

async function runBrowserTrainingPass(workloadData) {
  const files = await loadSwarmAssets(values["skip-build"]);
  const benchHtml = `<!doctype html><meta charset="utf-8"><title>Training Memory Bench</title><script type="module">
    window.swarmStatus = () => ({ ok: true });
    window.__runBench = async (payloadUrl) => {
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
      const worker = new Worker("/train_worker.mjs", { type: "module" });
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
            { model, chunks: decodedChunks, seed: manifest.start_seed, manifest },
            [model, ...decodedChunks.map(({ bytes }) => bytes.buffer)],
          );
        });
        const elapsedMs = performance.now() - started;
        const hex = async (buf) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", buf)))
          .map((b) => b.toString(16).padStart(2, "0")).join("");
        return {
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

  const payload = JSON.stringify({
    modelBase64: Buffer.from(workloadData.modelBytes).toString("base64"),
    manifest: workloadData.manifest,
    chunks: workloadData.chunks.map(({ bytes, manifest, result }) => ({
      bytesBase64: Buffer.from(bytes).toString("base64"),
      manifest,
      result,
    })),
  });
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

      let polling = true;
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

      const result = await devtools.evaluate(tab.sessionId, `window.__runBench("/__training_payload.json")`);
      polling = false;
      await pollLoop;
      devtools.socket.removeEventListener("message", onMessage);

      const peakWorkerHeapUsedMiB = workerSamples.length
        ? Math.max(...workerSamples.map((s) => s.usedMiB))
        : null;
      const peakWorkerHeapTotalMiB = workerSamples.length
        ? Math.max(...workerSamples.map((s) => s.totalMiB))
        : null;

      return {
        browserProduct: browserInfo?.product ?? null,
        ...result,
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

const workloadData = await generateWorkload();
const breakdown = values.breakdown ? await measureInputBreakdown(workloadData.chunks, workloadData.schema) : null;

const runs = [];
for (let rep = 0; rep < repetitions; rep++) {
  runs.push(await runNodeTrainingPass(workloadData));
}

const browserResult = values.browser ? await runBrowserTrainingPass(workloadData) : null;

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
  config: { runsPerRound, replayRounds, width, heads, layers, simulations, character, baseSeed, repetitions },
  inputModelSha256: workloadData.modelRevision,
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
