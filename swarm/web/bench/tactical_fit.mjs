import { encodeBrowserModel } from "../browser_model.mjs";
import { readCampaignExperience } from "../campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } from "../campaign_model.mjs";
import { createSharedDictionary, materializeFrame, packFrame } from "../experience_inputs.mjs";
import { TacticalShardPool, tacticalShardGradient } from "../tactical_shards.mjs";
import { TacticalTrainer, tacticalBatches } from "../tactical_trainer.mjs";
import { TacticalGpuTrainer, openTacticalGpu } from "./tactical_gpu.mjs";

const batchSize = 16;
const epochs = 3;
const gpuQueueDepth = 4;

async function loadWorkload(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Could not load workload at ${url}`);
  const { manifest, modelBase64, chunks } = await response.json();
  const schema = campaignSchemaFor(manifest);
  const model = Uint8Array.fromBase64(modelBase64);
  const { tactical } = decodeCampaignModel(model, schema);
  const strategicEnd = 8 + new DataView(model.buffer).getUint32(4, true);
  const dictionary = createSharedDictionary(schema);
  const refs = [];
  for (const { bytesBase64, manifest: source, result } of chunks) {
    const episode = await readCampaignExperience(Uint8Array.fromBase64(bytesBase64), source, result);
    const resolve = dictionary.forEpisode(episode.dictionary);
    for (const { frames, value } of episode.tactical.slice(0, episode.summary.combats)) {
      for (const [frame, policy] of frames) {
        refs.push({ packed: packFrame(frame, resolve), label: Float32Array.from([...policy, ...value]) });
      }
    }
  }
  const dictionaryEntries = dictionary.seal();
  return {
    manifest, schema, tactical, strategicBytes: model.slice(8, strategicEnd),
    examples: {
      refs, dictionaryEntries, length: refs.length,
      get(index) {
        const { packed, label } = refs[index];
        return { inputs: materializeFrame(packed, dictionaryEntries), labels: [label] };
      },
    },
  };
}

function cpuTrainer({ schema, tactical, manifest }) {
  const { weights, optimizer: { step, first, second } } = tactical;
  return new TacticalTrainer(schema, weights.slice(), { step, first: first.slice(), second: second.slice() },
    manifest.learning_rate);
}

function gpuTrainer(gpu, { schema, tactical, manifest }) {
  return new TacticalGpuTrainer(gpu, schema, tactical, manifest.learning_rate);
}

function framesFor(examples, indices) {
  return Array.from(indices, (index) => {
    const { inputs, labels } = examples.get(index);
    return { inputs, label: labels[0] };
  });
}

function difference(a, b) {
  let maxAbs = 0, maxReference = 0, d2 = 0, r2 = 0;
  let index = 0;
  for (let i = 0; i < a.length; i++) {
    const delta = Math.abs(a[i] - b[i]);
    if (delta > maxAbs) {
      maxAbs = delta;
      index = i;
    }
    maxReference = Math.max(maxReference, Math.abs(b[i]));
    d2 += delta * delta;
    r2 += b[i] * b[i];
  }
  return { maxAbs, maxReference, relativeL2: Math.sqrt(d2 / Math.max(r2, 1e-30)), index };
}

function parameterAt(schema, index) {
  for (const { name, shape } of schema.weights) {
    index -= shape.reduce((a, b) => a * b, 1);
    if (index < 0) return name;
  }
}

async function verifySaturation(gpu, workload) {
  const cpu = cpuTrainer(workload);
  cpu.layers.action_features.bias.set([48, -48]);
  cpu.layers.policy_logits.kernel.set([0.125, -0.125]);
  const [frame] = framesFor(workload.examples, [0]);
  const expected = cpu.forward(frame.inputs, [frame.label]).loss;
  const trainer = gpuTrainer(gpu, { ...workload, tactical: cpu });
  try {
    trainer.resetLoss();
    trainer.submit([frame], { training: false });
    await trainer.sync();
    const [actual] = await trainer.read("values", trainer.persistentWords - 1, 1);
    const error = Math.abs(actual - expected);
    if (error > 3e-5) throw new Error(`WebGPU saturated activation loss differs by ${error}`);
    return error;
  } finally {
    trainer.destroy();
  }
}

async function verify(gpu, workload) {
  const { examples, manifest, schema } = workload;
  const indices = tacticalBatches(examples.length, manifest.start_seed + 1, batchSize).next().value;
  const frames = framesFor(examples, indices);
  const cpu = cpuTrainer(workload);
  const trainer = gpuTrainer(gpu, workload);
  try {
    const expectedLoss = frames.reduce((sum, { inputs, label }) => sum + cpu.forward(inputs, [label]).loss, 0);
    const { gradient } = tacticalShardGradient(cpu, Array.from(indices, (i) => examples.refs[i]), examples.dictionaryEntries);
    trainer.resetLoss();
    trainer.submit(frames, { training: true, step: false, loss: true });
    await trainer.sync();
    const loss = (await trainer.read("values", trainer.persistentWords - 1, 1))[0];
    const actual = await trainer.read("grads", 0, gradient.length);
    const lossError = Math.abs(loss - expectedLoss) / frames.length;
    const gradientError = difference(actual, gradient);
    const meanGradientMaxAbs = gradientError.maxAbs / frames.length;
    cpu.step(1 / frames.length);
    trainer.submit(frames, { training: true });
    await trainer.sync();
    const updated = await trainer.checkpoint();
    const weights = difference(updated.weights, cpu.weights);
    const first = difference(updated.optimizer.first, cpu.optimizer.first);
    const second = difference(updated.optimizer.second, cpu.optimizer.second);
    const checks = {
      lossError, meanGradientMaxAbs, gradient: gradientError, weights, first, second,
      worstGradient: parameterAt(schema, gradientError.index),
      worstWeight: parameterAt(schema, weights.index),
      optimizerStep: updated.optimizer.step,
    };
    if (lossError > 3e-5 || meanGradientMaxAbs > 3e-5 || gradientError.relativeL2 > 2e-4 ||
        first.maxAbs > 3e-6 || second.maxAbs > 3e-7 || weights.relativeL2 > 5e-4 ||
        updated.optimizer.step !== cpu.optimizer.step) {
      throw new Error(`WebGPU first-step parity failed: ${JSON.stringify(checks)}`);
    }
    return checks;
  } finally {
    trainer.destroy();
  }
}

async function digest(schema, { weights, optimizer }) {
  const bytes = encodeBrowserModel(weights, optimizer, schema);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return new Uint8Array(digest).toHex();
}

async function runCpu(workload, workers) {
  const { schema, examples, manifest } = workload;
  const start = performance.now();
  const trainer = cpuTrainer(workload);
  const pool = workers === 4 ? new TacticalShardPool(4, trainer, examples.dictionaryEntries) : null;
  const setupMs = performance.now() - start;
  let updateMs = 0;
  let diagnosticMs = 0;
  const losses = [];
  const diagnose = () => {
    const before = performance.now();
    losses.push(trainer.meanLoss(examples));
    diagnosticMs += performance.now() - before;
  };
  try {
    diagnose();
    for (let epoch = 1; epoch <= epochs; epoch++) {
      const before = performance.now();
      const seed = manifest.start_seed + epoch;
      if (pool) {
        await pool.train(trainer, examples, seed, batchSize);
      } else {
        for (const batch of tacticalBatches(examples.length, seed, batchSize)) {
          for (const index of batch) {
            const { inputs, labels } = examples.get(index);
            trainer.forward(inputs, labels, true);
          }
          trainer.step(1 / batch.length);
        }
      }
      updateMs += performance.now() - before;
      diagnose();
    }
    const totalMs = performance.now() - start;
    return { totalMs, setupMs, updateMs, diagnosticMs, losses, optimizerStep: trainer.optimizer.step,
      checkpointSha256: await digest(schema, trainer) };
  } finally {
    pool?.close();
  }
}

async function runGpu(gpu, workload) {
  const { schema, manifest, examples } = workload;
  const start = performance.now();
  const trainer = gpuTrainer(gpu, workload);
  const setupMs = performance.now() - start;
  let updateMs = 0, diagnosticMs = 0;
  let updatePackMs = 0, updateSubmitMs = 0, diagnosticPackMs = 0, diagnosticSubmitMs = 0;
  const losses = [];
  async function batches(indices, training) {
    let count = 0;
    for (const batch of indices) {
      const materializeStart = performance.now();
      const frames = framesFor(examples, batch);
      const materializeMs = performance.now() - materializeStart;
      const { packMs, submitMs } = trainer.submit(frames, { training });
      if (training) {
        updatePackMs += materializeMs + packMs;
        updateSubmitMs += submitMs;
      } else {
        diagnosticPackMs += materializeMs + packMs;
        diagnosticSubmitMs += submitMs;
      }
      if (++count % gpuQueueDepth === 0) await trainer.sync();
    }
    await trainer.sync();
  }
  function* sequentialBatches() {
    for (let start = 0; start < examples.length; start += batchSize) {
      const count = Math.min(batchSize, examples.length - start);
      yield Int32Array.from({ length: count }, (_, i) => start + i);
    }
  }
  async function diagnose() {
    const before = performance.now();
    trainer.resetLoss();
    await batches(sequentialBatches(), false);
    const [loss] = await trainer.read("values", trainer.persistentWords - 1, 1);
    losses.push(loss / examples.length);
    diagnosticMs += performance.now() - before;
  }
  try {
    await diagnose();
    for (let epoch = 1; epoch <= epochs; epoch++) {
      const before = performance.now();
      await batches(tacticalBatches(examples.length, manifest.start_seed + epoch, batchSize), true);
      updateMs += performance.now() - before;
      await diagnose();
    }
    const readStart = performance.now();
    const checkpoint = await trainer.checkpoint();
    const readbackMs = performance.now() - readStart;
    const totalMs = performance.now() - start;
    return { totalMs, setupMs, updateMs, diagnosticMs, readbackMs, updatePackMs, updateSubmitMs,
      diagnosticPackMs, diagnosticSubmitMs, losses, optimizerStep: checkpoint.optimizer.step,
      checkpointSha256: await digest(schema, checkpoint) };
  } finally {
    trainer.destroy();
  }
}

async function runLimitedFit(gpu, workload, { budgetMs, updates, backend }) {
  const { schema, examples, manifest, tactical, strategicBytes } = workload;
  const start = performance.now();
  const deadline = budgetMs ? start + budgetMs : Infinity;
  const cpu = backend === "fourWorkers" ? cpuTrainer(workload) : null;
  const trainer = cpu ? null : gpuTrainer(gpu, workload);
  const pool = cpu ? new TacticalShardPool(4, cpu, examples.dictionaryEntries) : null;
  let steps = 0;
  let frames = 0;
  try {
    train: for (let epoch = 1; ; epoch++) {
      for (const batch of tacticalBatches(examples.length, manifest.start_seed + epoch, batchSize)) {
        if (steps === updates || performance.now() >= deadline) break train;
        if (cpu) {
          await pool.update(cpu, examples, batch);
        } else {
          trainer.submit(framesFor(examples, batch), { training: true });
          if ((steps + 1) % gpuQueueDepth === 0) await trainer.sync();
        }
        steps++;
        frames += batch.length;
      }
    }
    if (trainer) await trainer.sync();
    const state = cpu ?? await trainer.checkpoint();
    const checkpoint = new Uint8Array(encodeCampaignModel(strategicBytes,
      encodeBrowserModel(state.weights, state.optimizer, schema)));
    const elapsedMs = performance.now() - start;
    if (state.optimizer.step !== tactical.optimizer.step + steps) throw new Error("Wrong optimizer step count");
    return { elapsedMs, steps, frames, checkpoint: checkpoint.toBase64() };
  } finally {
    pool?.close();
    trainer?.destroy();
  }
}

const start = performance.now();
const gpu = await openTacticalGpu();
const gpuSetupMs = performance.now() - start;

self.runTacticalFit = async (url, { checkOnly = false, budgetMs, updates, fitEpochs, backend } = {}) => {
  const prepareStart = performance.now();
  const workload = await loadWorkload(url);
  const prepareMs = performance.now() - prepareStart;
  if (!workload.examples.length) throw new Error("Workload has no completed Tactical frames");
  if (fitEpochs) {
    updates = fitEpochs * Math.ceil(workload.examples.length / batchSize);
  }
  if (budgetMs || updates) {
    const fit = await runLimitedFit(gpu, workload, { budgetMs, updates, backend });
    return { width: workload.schema.width, examples: workload.examples.length, batchSize,
      gpuSetupMs, gpuAdapter: gpu.info, prepareMs, budgetMs, backend, ...fit };
  }
  const result = { width: workload.schema.width, examples: workload.examples.length, batchSize, epochs,
    gpuSetupMs, gpuAdapter: gpu.info, prepareMs, parity: await verify(gpu, workload),
    saturatedActivationLossError: await verifySaturation(gpu, workload) };
  if (checkOnly) return result;
  result.serial = await runCpu(workload, 1);
  result.fourWorkers = await runCpu(workload, 4);
  result.webgpu = await runGpu(gpu, workload);
  if (result.serial.optimizerStep !== result.fourWorkers.optimizerStep ||
      result.serial.optimizerStep !== result.webgpu.optimizerStep ||
      Math.abs(result.serial.losses[0] - result.webgpu.losses[0]) > 3e-5) {
    throw new Error(`Full-fit parity failed: ${JSON.stringify(result)}`);
  }
  return result;
};
window.swarmStatus = () => ({ ready: true });
