import { frameInputs, numbers } from "./experience_inputs.mjs";
import { addCampaignAnalytics, encodeCampaignRollup, readCampaignExperience, validActionIndex } from "./campaign_experience.mjs";
import { campaignSchemaFor, decodeCampaignModel, encodeCampaignModel } from "./campaign_model.mjs";
import { computeGAE, StrategicTrainer } from "./strategic_trainer.mjs";
import { encodeBrowserModel } from "./browser_model.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

function example([frame, policy, selected], value, schema, dictionary) {
  if (!validActionIndex(selected, frame)) throw new Error("Invalid Tactical action index");
  if (policy.length !== frame[2].length ||
      !policy.every((p) => Number.isFinite(p) && p >= 0 && p <= 1) ||
      Math.abs(policy.reduce((sum, p) => sum + p, 0) - 1) >= 1e-6) {
    throw new Error("Invalid Tactical visit policy");
  }
  return { inputs: frameInputs(frame, schema, dictionary), labels: [Float32Array.from([...policy, ...value])] };
}

async function campaignExamples(chunks, current, schema, strategicTrainer) {
  const strategic = [];
  const tactical = [];
  const rollup = { version: 1, by_character: {} };
  const seen = new Set();
  let currentChunks = 0;
  for (const { bytes, manifest, result } of chunks) {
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
    for (const { value, frames } of episode.tactical.slice(0, episode.summary.combats)) {
      const [win, hp] = numbers(value, 2);
      if (![0, 1].includes(win) || hp < 0 || hp > 1 || !Array.isArray(frames)) {
        throw new Error("Invalid campaign combat target");
      }
      for (const frame of frames) tactical.push(example(frame, value, schema, episode.dictionary));
    }
    if (!onPolicy || episode.summary.truncated) continue;
    const rows = episode.strategic.map(([frame, selected, behavior, progress, win, done], i, frames) => {
      const inputs = frameInputs(frame, schema.strategic, episode.dictionary);
      if (!Number.isInteger(selected) || selected < 0 || selected >= inputs.actions ||
          !(behavior > 0 && behavior <= 1) || !(progress >= 0 && progress <= 1) ||
          ![0, 1].includes(win) || done !== (i === frames.length - 1) || (!done && win !== 0)) {
        throw new Error("Invalid campaign Strategic decision");
      }
      return { inputs, selected, behavior, step_progress: progress, step_win: win, done };
    });
    const values = rows.map(({ inputs }) => strategicTrainer.forward(inputs).predictions[0].value);
    strategic.push(...computeGAE(rows, values));
  }
  if (currentChunks !== current.chunk_count) throw new Error("Missing current-round campaign experience");
  return { strategic, tactical, analyticsBytes: encodeCampaignRollup(rollup) };
}

function fit(trainer, examples, seed, brain) {
  if (!examples.length) throw new Error(`No completed decisions for ${brain}`);
  const initial_loss = trainer.meanLoss(examples);
  const epochs = [];
  for (let epoch = 1; epoch <= 3; epoch++) {
    const start = performance.now();
    const loss = trainer.epoch(examples, seed + epoch);
    epochs.push([loss, performance.now() - start]);
    self.postMessage({ epoch, loss, brain });
  }
  return { initial_loss, epochs, examples: examples.length, optimizer_steps: trainer.optimizer.step };
}

self.onmessage = async ({ data: { model, chunks, seed, manifest } }) => {
  try {
    if (manifest.phase !== "train" || chunks.some((chunk) => chunk.manifest.phase !== "train")) {
      throw new Error("Training requires train-phase experience");
    }
    const { learning_rate: learningRate } = manifest;
    const schema = campaignSchemaFor(manifest);
    const { strategic, tactical } = decodeCampaignModel(model, schema);
    const strategicTrainer = new StrategicTrainer(schema.strategic, strategic.weights, strategic.optimizer, learningRate);
    const tacticalTrainer = new TacticalTrainer(schema, tactical.weights, tactical.optimizer, learningRate);
    const examples = await campaignExamples(chunks, manifest, schema, strategicTrainer);
    const runReport = examples.strategic.length
      ? fit(strategicTrainer, examples.strategic, seed, "Strategic")
      : { initial_loss: 0, epochs: [], examples: 0, optimizer_steps: strategic.optimizer.step };
    const combatReport = fit(tacticalTrainer, examples.tactical, seed, "Tactical");
    const bytes = encodeCampaignModel(
      encodeBrowserModel(strategic.weights, strategic.optimizer, schema.strategic),
      encodeBrowserModel(tactical.weights, tactical.optimizer, schema),
    );
    const strategicReport = Object.fromEntries(Object.entries(runReport).map(([key, value]) =>
      [`strategic_${key}`, value]));
    const { analyticsBytes } = examples;
    self.postMessage({ bytes, analyticsBytes, ...combatReport, ...strategicReport }, [bytes, analyticsBytes]);
  } catch (error) {
    self.postMessage({ error: error.message });
  }
};
