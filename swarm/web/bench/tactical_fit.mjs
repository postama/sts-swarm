import { encodeBrowserModel } from "../browser_model.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } from "../campaign_model.mjs";
import { TacticalShardPool } from "../tactical_shards.mjs";
import { TacticalTrainer } from "../tactical_trainer.mjs";
import { TacticalGpuTrainer, openTacticalGpu } from "../tactical_gpu.mjs";
import { assembleCampaignExamples, fitTacticalSchedule } from "../train_worker.mjs";

const batchSize = 16;
const epochs = 3;

function toBase64(bytes) {
  let binary = "";
  for (let offset = 0; offset < bytes.length; offset += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(offset, offset + 0x8000));
  }
  return btoa(binary);
}

async function loadWorkload(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Could not load workload at ${url}`);
  const { manifest, modelBase64, chunks: encodedChunks } = await response.json();
  const schema = campaignSchemaFor(manifest);
  const model = Uint8Array.fromBase64(modelBase64);
  const tactical = decodeCampaignModel(model, schema).tactical;
  const strategicEnd = 8 + new DataView(model.buffer, model.byteOffset, model.byteLength).getUint32(4, true);
  const chunks = encodedChunks.map(({ bytesBase64, manifest: source, result }) => ({
    bytes: Uint8Array.fromBase64(bytesBase64), manifest: source, result,
  }));
  const examples = (await assembleCampaignExamples(chunks, manifest, schema)).tactical;
  return { manifest, schema, tactical, strategicBytes: model.slice(8, strategicEnd), examples };
}

function makeTrainer(backend, gpu, workload) {
  const { schema, tactical, manifest } = workload;
  if (backend === "webgpu") return new TacticalGpuTrainer(gpu, schema, tactical, manifest.learning_rate);
  return new TacticalTrainer(schema, tactical.weights.slice(), {
    step: tactical.optimizer.step,
    first: tactical.optimizer.first.slice(),
    second: tactical.optimizer.second.slice(),
  }, manifest.learning_rate);
}

async function runFit(gpu, workload, backend, diagnostics, limits = {}) {
  const { examples, manifest, schema, strategicBytes } = workload;
  const started = performance.now();
  const trainer = makeTrainer(backend, gpu, workload);
  const pool = backend === "fourWorkers" ? new TacticalShardPool(4, trainer, examples.dictionaryEntries) : null;
  const setupMs = performance.now() - started;
  try {
    const schedule = await fitTacticalSchedule(trainer, examples, manifest.start_seed, {
      epochs: limits.updates === undefined && limits.budgetMs === undefined ? epochs : undefined,
      updates: limits.updates, budgetMs: limits.budgetMs, budgetStartedAt: started, batchSize, diagnostics,
      updateBatch: pool ? (model, data, batch) => pool.update(model, data, batch) : undefined,
    });
    const checkpointStart = performance.now();
    const checkpoint = new Uint8Array(encodeCampaignModel(strategicBytes,
      encodeBrowserModel(schedule.checkpoint.weights, schedule.checkpoint.optimizer, schema)));
    const readbackMs = schedule.readbackMs + performance.now() - checkpointStart;
    const checkpointSha256 = new Uint8Array(await crypto.subtle.digest("SHA-256", checkpoint)).toHex();
    return {
      setupMs, updateMs: schedule.updateMs, diagnosticMs: schedule.diagnosticMs, readbackMs,
      totalMs: performance.now() - started, losses: schedule.losses,
      steps: schedule.updates, updates: schedule.updates, frames: schedule.frames,
      optimizerStep: schedule.checkpoint.optimizer.step, checkpointSha256,
      checkpoint: toBase64(checkpoint),
    };
  } finally {
    pool?.close();
    trainer.destroy?.();
  }
}

const start = performance.now();
const gpu = await openTacticalGpu();
if (!gpu) throw new Error("The WebGPU benchmark requires a hardware adapter");
const gpuSetupMs = performance.now() - start;

self.runTacticalFit = async (url, { budgetMs, updates, fitEpochs, backend } = {}) => {
  const prepareStart = performance.now();
  const workload = await loadWorkload(url);
  const prepareMs = performance.now() - prepareStart;
  if (!workload.examples.length) throw new Error("Workload has no completed Tactical frames");
  if (fitEpochs !== undefined) updates = fitEpochs * Math.ceil(workload.examples.length / batchSize);
  if (budgetMs !== undefined || updates !== undefined) {
    if (!backend) throw new Error("Limited fits require a backend");
    const result = await runFit(gpu, workload, backend, false, { budgetMs, updates });
    return { width: workload.schema.width, examples: workload.examples.length, batchSize,
      gpuSetupMs, gpuAdapter: gpu.info, prepareMs, budgetMs, backend, ...result };
  }

  const backends = {};
  for (const name of ["serial", "fourWorkers", "webgpu"]) {
    const completeFit = await runFit(gpu, workload, name, true);
    const updateOnly = await runFit(gpu, workload, name, false);
    if (completeFit.steps !== updateOnly.steps || completeFit.checkpointSha256 !== updateOnly.checkpointSha256) {
      throw new Error(`${name} complete-fit and update-only parity failed`);
    }
    backends[name] = { completeFit, updateOnly };
  }
  const rows = Object.values(backends);
  if (rows.some(({ completeFit }) => completeFit.optimizerStep !== rows[0].completeFit.optimizerStep ||
      Math.abs(completeFit.losses[0] - rows[0].completeFit.losses[0]) > 3e-5)) {
    throw new Error(`Matched-work backend parity failed: ${JSON.stringify(backends)}`);
  }
  return { width: workload.schema.width, examples: workload.examples.length, batchSize, epochs,
    gpuSetupMs, gpuAdapter: gpu.info, prepareMs, backends };
};
window.swarmStatus = () => ({ ready: true });
