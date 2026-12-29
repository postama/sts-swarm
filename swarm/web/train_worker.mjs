import { createSharedDictionary, materializeFrame, numbers, packFrame } from "./experience_inputs.mjs";
import { addCampaignAnalytics, encodeCampaignRollup, readCampaignExperience, validActionIndex } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } from "./campaign_model.mjs";
import { computeGAE, StrategicTrainer } from "./strategic_trainer.mjs";
import { encodeBrowserModel } from "./browser_model.mjs";
import { tacticalBatches, TacticalTrainer } from "./tactical_trainer.mjs";
import { openTacticalGpu, TacticalGpuTrainer } from "./tactical_gpu.mjs";

function packTacticalExample([frame, policy, selected], value, resolveToken) {
  if (!validActionIndex(selected, frame)) throw new Error("Invalid Tactical action index");
  if (policy.length !== frame[2].length ||
      !policy.every((p) => Number.isFinite(p) && p >= 0 && p <= 1) ||
      Math.abs(policy.reduce((sum, p) => sum + p, 0) - 1) >= 1e-6) {
    throw new Error("Invalid Tactical visit policy");
  }
  return {
    packed: packFrame(frame, resolveToken),
    label: Float32Array.from([...policy, ...value]),
  };
}

function tacticalDataset(refs, dictionaryEntries) {
  return {
    refs,
    dictionaryEntries,
    length: refs.length,
    get(index) {
      const { packed, label } = refs[index];
      return {
        inputs: materializeFrame(packed, dictionaryEntries),
        labels: [label],
      };
    },
  };
}

function strategicDataset(refs, dictionaryEntries) {
  return {
    length: refs.length,
    advantage(index) {
      return refs[index].advantage;
    },
    get(index) {
      const { packed, selected, behavior, value, advantage } = refs[index];
      return {
        inputs: materializeFrame(packed, dictionaryEntries),
        selected,
        behavior,
        value,
        advantage,
      };
    },
  };
}

export async function assembleCampaignExamples(chunks, current, schema, strategicTrainer = null) {
  if (current.phase !== "train" || chunks.some((chunk) => chunk.manifest.phase !== "train")) {
    throw new Error("Training requires train-phase experience");
  }
  const strategicRefs = [];
  const tacticalRefs = [];
  const tacticalDict = createSharedDictionary(schema);
  const strategicDict = strategicTrainer ? createSharedDictionary(schema.strategic) : null;
  const rollup = { version: 1, by_character: {} };
  const seen = new Set();
  let currentChunks = 0;
  for (let idx = 0; idx < chunks.length; idx++) {
    const { bytes, manifest, result } = chunks[idx];
    chunks[idx] = null;
    const key = `${manifest.id}:${result.chunk_index}`;
    if (seen.has(key) || manifest.series_id !== current.series_id ||
        manifest.round > current.round || manifest.round <= current.round - current.tactical_replay_rounds ||
        (manifest.round === current.round && (manifest.id !== current.id ||
          manifest.model_revision !== current.model_revision))) {
      throw new Error("Campaign training received experience outside its replay window");
    }
    seen.add(key);
    const onPolicy = manifest.id === current.id;
    const episode = await readCampaignExperience(bytes, manifest, result);
    if (onPolicy) {
      currentChunks++;
      addCampaignAnalytics(rollup, episode);
    }
    const resolveTactical = tacticalDict.forEpisode(episode.dictionary);
    for (const { value, frames } of episode.tactical.slice(0, episode.summary.combats)) {
      const [win, hp] = numbers(value, 2);
      if (![0, 1].includes(win) || hp < 0 || hp > 1 || !Array.isArray(frames)) {
        throw new Error("Invalid campaign combat target");
      }
      for (const frame of frames) tacticalRefs.push(packTacticalExample(frame, value, resolveTactical));
    }
    if (!strategicTrainer || !onPolicy || episode.summary.truncated) continue;
    const resolveStrategic = strategicDict.forEpisode(episode.dictionary);
    const rows = [];
    const values = [];
    for (let i = 0; i < episode.strategic.length; i++) {
      const [frame, selected, behavior, progress, win, done] = episode.strategic[i];
      const packed = packFrame(frame, resolveStrategic);
      if (!Number.isInteger(selected) || selected < 0 || selected >= packed.actions ||
          !(behavior > 0 && behavior <= 1) || !(progress >= 0 && progress <= 1) ||
          ![0, 1].includes(win) || done !== (i === episode.strategic.length - 1) || (!done && win !== 0)) {
        throw new Error("Invalid campaign Strategic decision");
      }
      const inputs = materializeFrame(packed, strategicDict.entries);
      values.push(strategicTrainer.forward(inputs).predictions[0].value);
      rows.push({
        packed,
        selected,
        behavior,
        step_progress: progress,
        step_win: win,
        done,
      });
    }
    strategicRefs.push(...computeGAE(rows, values));
  }
  if (currentChunks !== current.chunk_count) throw new Error("Missing current-round campaign experience");
  return {
    strategic: strategicTrainer ? strategicDataset(strategicRefs, strategicDict.seal()) : strategicDataset([], []),
    tactical: tacticalDataset(tacticalRefs, tacticalDict.seal()),
    analyticsBytes: encodeCampaignRollup(rollup),
  };
}

export async function fitTacticalSchedule(trainer, examples, seed, {
  epochs, updates: requestedUpdates, budgetMs, batchSize = 16, diagnostics = true,
  budgetStartedAt, updateBatch, epochStep, onProgress = () => {},
} = {}) {
  if (!examples.length) throw new Error("No completed decisions for Tactical");
  const started = performance.now();
  const deadline = budgetMs === undefined ? Infinity : (budgetStartedAt ?? started) + budgetMs;
  const epochLimit = epochs ?? (requestedUpdates !== undefined || budgetMs !== undefined ? Infinity : 3);
  let updates = 0;
  let updatesDone = 0;
  let frames = 0;
  let updateMs = 0;
  let diagnosticMs = 0;
  const losses = [];
  const epochTimes = [];
  if (diagnostics) {
    const before = performance.now();
    losses.push(await trainer.meanLoss(examples));
    diagnosticMs += performance.now() - before;
  }
  for (let epoch = 1; epoch <= epochLimit; epoch++) {
    const before = performance.now();
    let loss;
    if (epochStep) {
      loss = await epochStep(trainer, examples, seed + epoch);
      updates += Math.ceil(examples.length / batchSize);
      frames += examples.length;
    } else {
      for (const batch of tacticalBatches(examples.length, seed + epoch, batchSize)) {
        if ((requestedUpdates !== undefined && updatesDone >= requestedUpdates) || performance.now() >= deadline) break;
        if (updateBatch) await updateBatch(trainer, examples, batch);
        else if (typeof trainer.updateBatch === "function") await trainer.updateBatch(examples, batch);
        else {
          trainer.accumulate(examples, batch);
          trainer.step(1 / batch.length);
        }
        updatesDone++;
        updates = updatesDone;
        frames += batch.length;
      }
    }
    if (!epochStep && trainer.sync) await trainer.sync();
    updateMs += performance.now() - before;
    if (diagnostics && !epochStep) {
      const diagnosticStart = performance.now();
      loss = await trainer.meanLoss(examples);
      losses.push(loss);
      diagnosticMs += performance.now() - diagnosticStart;
    } else if (diagnostics && epochStep) {
      losses.push(loss);
    }
    const epochMs = performance.now() - before;
    epochTimes.push(epochMs);
    onProgress({ epoch, loss, updates, frames });
    if ((requestedUpdates !== undefined && updatesDone >= requestedUpdates) || performance.now() >= deadline) break;
  }
  const checkpointStart = performance.now();
  const checkpoint = typeof trainer.checkpoint === "function" ? await trainer.checkpoint() : trainer;
  const readbackMs = performance.now() - checkpointStart;
  return { checkpoint, losses, epochTimes, updates, frames, updateMs, diagnosticMs, readbackMs,
    elapsedMs: performance.now() - started };
}

async function fit(trainer, examples, seed, brain, epochStep = (model, data, epochSeed) => model.epoch(data, epochSeed)) {
  if (!examples.length) throw new Error(`No completed decisions for ${brain}`);
  const initial_loss = await trainer.meanLoss(examples);
  const epochs = [];
  for (let epoch = 1; epoch <= 3; epoch++) {
    const start = performance.now();
    const loss = await epochStep(trainer, examples, seed + epoch);
    epochs.push([loss, performance.now() - start]);
    self.postMessage({ epoch, loss, brain });
  }
  return { initial_loss, epochs, examples: examples.length };
}

async function fitTactical(tactical, schema, examples, seed, learningRate, tacticalEpoch, remoteGradients) {
  if (!examples.length) throw new Error("No completed decisions for Tactical");
  const gpu = tacticalEpoch ? null : await openTacticalGpu().catch((error) => {
    throw new Error(`Tactical WebGPU setup failed: ${error.message}`);
  });
  if (!gpu) {
    const trainer = new TacticalTrainer(schema, tactical.weights, tactical.optimizer, learningRate);
    const schedule = await fitTacticalSchedule(trainer, examples, seed, {
      epochStep: tacticalEpoch ?? (remoteGradients ? gradientEpoch() : undefined),
      onProgress: ({ epoch, loss }) => self.postMessage({ epoch, loss, brain: "Tactical" }),
    });
    return { checkpoint: tactical, report: { initial_loss: schedule.losses[0],
      epochs: schedule.losses.slice(1).map((loss, index) => [loss, schedule.epochTimes[index]]), examples: examples.length } };
  }

  const filters = ["internal", "out-of-memory", "validation"];
  let trainer;
  try {
    for (const filter of filters) gpu.device.pushErrorScope(filter);
    trainer = new TacticalGpuTrainer(gpu, schema, tactical, learningRate);
    const schedule = await fitTacticalSchedule(trainer, examples, seed, {
      onProgress: ({ epoch, loss }) => self.postMessage({ epoch, loss, brain: "Tactical" }),
    });
    const { checkpoint } = schedule;
    const errors = await Promise.all(filters.map(() => gpu.device.popErrorScope()));
    const error = errors.find(Boolean);
    if (error) throw error;
    const report = { initial_loss: schedule.losses[0],
      epochs: schedule.losses.slice(1).map((loss, index) => [loss, schedule.epochTimes[index]]), examples: examples.length };
    return { checkpoint, report };
  } catch (error) {
    throw new Error(`Tactical WebGPU training failed: ${error.message}`);
  } finally {
    trainer?.destroy();
    gpu.device.destroy();
  }
}

function encodeGradientBatch(trainer, examples, batch) {
  const { width, heads, layers } = trainer.schema;
  const body = {
    architecture: { width, heads, layers },
    weights: trainer.weights,
    rows: Array.from(batch, (index) => examples.get(index)),
  };
  return new TextEncoder().encode(JSON.stringify(body, (_key, value) => {
    if (!(value instanceof Float32Array) && !(value instanceof Int32Array)) return value;
    const bytes = new Uint8Array(value.buffer, value.byteOffset, value.byteLength);
    return { f32: value instanceof Float32Array, binary: bytes.toBase64() };
  }));
}

async function computeGradientBatch(bytes, expectedEngineVersion) {
  try {
    await verifyPinnedEngine(expectedEngineVersion);
    const { architecture, weights, rows } = JSON.parse(new TextDecoder().decode(bytes), (_key, value) => {
      if (typeof value?.binary !== "string") return value;
      const buffer = Uint8Array.fromBase64(value.binary).buffer;
      return value.f32 ? new Float32Array(buffer) : new Int32Array(buffer);
    });
    const schema = campaignSchemaFor(architecture);
    const trainer = new TacticalTrainer(schema, weights);
    trainer.accumulate(rows, rows.keys());
    const result = trainer.gradient.buffer;
    self.postMessage({ bytes: result }, [result]);
  } catch (error) {
    self.postMessage({ error: error.message });
  }
}

function gradientEpoch() {
  let remoteAvailable = true;

  return async (trainer, examples, seed) => {
    for (const batch of tacticalBatches(examples.length, seed)) {
      const gradient = remoteAvailable && await requestGradient(trainer, examples, batch);
      if (gradient) trainer.gradient.set(gradient);
      else {
        remoteAvailable = false;
        trainer.accumulate(examples, batch);
      }
      trainer.step(1 / batch.length);
    }
    return trainer.meanLoss(examples);
  };
}

async function requestGradient(trainer, examples, batch) {
  const bytes = encodeGradientBatch(trainer, examples, batch);
  const { port1, port2 } = new MessageChannel();
  try {
    const receive = new Promise((resolve) => {
      port1.onmessage = ({ data }) => resolve(data);
      port1.onmessageerror = () => resolve(null);
    });
    self.postMessage({ gradientPort: port2, bytes: bytes.buffer }, [port2, bytes.buffer]);
    const result = await receive;
    if (result?.byteLength !== trainer.gradient.byteLength) return;
    const gradient = new Float32Array(result);
    if (gradient.every(Number.isFinite)) return gradient;
  } finally {
    port1.close();
  }
}

async function verifyPinnedEngine(expectedEngineVersion) {
  if (!expectedEngineVersion || !self.location?.href) return null;
  const url = new URL(self.location.href);
  const expectedPath = `/engine/${expectedEngineVersion}/train_worker.mjs`;
  if (url.pathname !== expectedPath) {
    throw new Error(`Pinned trainer URL mismatch: loaded ${url.pathname}, expected ${expectedPath}`);
  }
  const metaResponse = await fetch(new URL("./engine-version.json", url), { cache: "no-store" });
  if (!metaResponse.ok) {
    throw new Error(`Pinned trainer metadata returned HTTP ${metaResponse.status}`);
  }
  const meta = await metaResponse.json();
  if (meta?.engine_version !== expectedEngineVersion) {
    throw new Error(`Pinned trainer engine mismatch: got ${meta?.engine_version}, expected ${expectedEngineVersion}`);
  }
  return {
    trainerUrl: url.pathname,
    engineVersion: meta.engine_version,
    trainerSha256: meta.trainer_sha256 ?? null,
    schemaSha256: meta.schema_sha256 ?? null,
  };
}

export async function trainCampaign({ model, chunks, seed, manifest, expectedEngineVersion, remoteGradients }, tacticalEpoch) {
  try {
    const pinned = await verifyPinnedEngine(expectedEngineVersion);
    const { learning_rate: learningRate } = manifest;
    const schema = campaignSchemaFor(manifest);
    const { strategic, tactical } = decodeCampaignModel(model, schema);
    const strategicTrainer = new StrategicTrainer(schema.strategic, strategic.weights, strategic.optimizer, learningRate);
    const examples = await assembleCampaignExamples(chunks, manifest, schema, strategicTrainer);
    const runReport = examples.strategic.length
      ? await fit(strategicTrainer, examples.strategic, seed, "Strategic")
      : { initial_loss: 0, epochs: [], examples: 0 };
    examples.strategic = null;
    const { checkpoint, report } = await fitTactical(
      tactical, schema, examples.tactical, seed, learningRate, tacticalEpoch, remoteGradients,
    );
    examples.tactical = null;
    const bytes = encodeCampaignModel(
      encodeBrowserModel(strategic.weights, strategic.optimizer, schema.strategic),
      encodeBrowserModel(checkpoint.weights, checkpoint.optimizer, schema),
    );
    const strategicReport = Object.fromEntries(Object.entries(runReport).map(([key, value]) =>
      [`strategic_${key}`, value]));
    const { analyticsBytes } = examples;
    self.postMessage(
      { bytes, analyticsBytes, ...(pinned ? { __pinned: pinned } : {}), ...report, ...strategicReport,
        optimizer_steps: checkpoint.optimizer.step, strategic_optimizer_steps: strategic.optimizer.step },
      [bytes, analyticsBytes],
    );
  } catch (error) {
    self.postMessage({ error: error.message });
  }
}

if (typeof self !== "undefined" && typeof window === "undefined") {
  self.onmessage = ({ data }) => data.gradientBatch
    ? computeGradientBatch(data.gradientBatch, data.expectedEngineVersion)
    : trainCampaign(data);
}
