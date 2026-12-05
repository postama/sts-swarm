import { bundledTacticalSchema } from "./blobs.mjs";
import { decodeBrowserModel, encodeBrowserModel } from "./browser_model.mjs";
import { TacticalTrainer } from "./tactical_trainer.mjs";

const decoder = new TextDecoder();

function numbers(values, width) {
  if (!Array.isArray(values) || values.length !== width ||
      !values.every((value) => Number.isFinite(value) && Math.abs(value) <= 1e6)) {
    throw new Error("Invalid Tactical feature");
  }
  return values;
}

function example([[candidates, table], policy], value, schema) {
  const actions = candidates.length;
  if (!actions || policy.length !== actions ||
      !policy.every((p) => Number.isFinite(p) && p >= 0 && p <= 1) ||
      Math.abs(policy.reduce((sum, p) => sum + p, 0) - 1) >= 1e-6) {
    throw new Error("Invalid Tactical visit policy");
  }
  const entities = Math.max(0, ...candidates.map(([, owners]) => owners.length));
  const fieldWidth = schema.inputs.entity_fields.shape[2];
  const numberWidth = schema.inputs.token_numbers.shape[1];
  const inputs = {
    batch: 1, actions, entities, legal_mask: new Float32Array(actions).fill(1),
    action: new Float32Array(actions * 3),
    entity_fields: new Float32Array(actions * entities * fieldWidth),
    entity_mask: new Float32Array(actions * entities),
    entity_owners: new Int32Array(actions * entities),
    joins: new Float32Array(actions * entities * 2),
  };

  const tags = [];
  const tokenNumbers = [];
  const tokenOwners = [];
  const groups = new Map();
  for (const [row, [action, owners]] of candidates.entries()) {
    inputs.action.set(numbers(action, 3), row * 3);
    for (const [index, owner] of owners.entries()) {
      const slot = row * entities + index;
      const [fields, joins, tokens] = table[owner];
      inputs.entity_fields.set(numbers(fields, fieldWidth), slot * fieldWidth);
      inputs.joins.set(numbers(joins, 2), slot * 2);
      inputs.entity_mask[slot] = 1;
      if (!tokens.length) continue;
      if (!groups.has(owner)) {
        groups.set(owner, groups.size + 1);
        for (const [field, tag, scope, features] of tokens) {
          for (const key of [field, tag, scope]) {
            if (typeof key !== "string") throw new Error("Invalid Tactical category");
            tags.push(Object.hasOwn(schema.vocabulary, key) ? schema.vocabulary[key] : 1);
          }
          for (const feature of numbers(features, numberWidth)) tokenNumbers.push(feature);
          tokenOwners.push(groups.get(owner));
        }
      }
      inputs.entity_owners[slot] = groups.get(owner);
    }
  }

  inputs.tokens = Int32Array.from(tags);
  inputs.token_numbers = Float32Array.from(tokenNumbers);
  inputs.token_owners = Int32Array.from(tokenOwners);
  return { inputs, labels: [Float32Array.from([...policy, ...value])] };
}

function collect({ bytes, manifest, result }, schema) {
  const [version, id, revision, index, episodes] = JSON.parse(decoder.decode(bytes));
  const { chunk_size: count } = manifest;
  if (version !== 1 || id !== manifest.id || revision !== manifest.model_revision ||
      index !== result.chunk_index || !Array.isArray(episodes) || episodes.length !== count) {
    throw new Error("Tactical experience does not match the completed chunk");
  }
  const examples = [];
  const summary = { count, wins: 0, losses: 0, truncated: 0, hp: 0, decisions: 0, act_ii: 0, act_iii: 0 };
  for (const [offset, [seed, hp, decisions, value, frames]] of episodes.entries()) {
    if (seed !== manifest.start_seed + index * count + offset || !Number.isSafeInteger(hp) || hp < 0 ||
        !Number.isInteger(decisions) || decisions < 0 || decisions > 120 || !Array.isArray(frames)) {
      throw new Error("Invalid Tactical episode");
    }
    summary.hp += hp;
    summary.decisions += decisions;
    if (value === null && frames.length === 0) {
      summary.truncated++;
      continue;
    }
    const [win, hpFraction] = numbers(value, 2);
    if (![0, 1].includes(win) || hpFraction < 0 || hpFraction > 1 || !decisions || frames.length !== decisions) {
      throw new Error("Invalid Tactical terminal outcome");
    }
    summary[win ? "wins" : "losses"]++;
    for (const frame of frames) examples.push(example(frame, value, schema));
  }
  if (!Object.entries(summary).every(([key, value]) => value === result.summary[key])) {
    throw new Error("Tactical experience does not match the reported summary");
  }
  return examples;
}

self.onmessage = async ({ data: { model, chunks, seed } }) => {
  try {
    const schema = await bundledTacticalSchema(location.origin);
    const { weights, optimizer } = decodeBrowserModel(model, schema);
    const trainer = new TacticalTrainer(schema, weights, optimizer);
    const examples = chunks.flatMap((chunk) => collect(chunk, schema));
    if (!examples.length) throw new Error("No completed episodes in the Tactical replay window");
    const initial_loss = trainer.meanLoss(examples);
    const epochs = [];
    for (let epoch = 1; epoch <= 3; epoch++) {
      const start = performance.now();
      const loss = trainer.epoch(examples, seed + epoch);
      const ms = performance.now() - start;
      epochs.push([loss, ms]);
      self.postMessage({ epoch, loss });
    }
    const bytes = encodeBrowserModel(weights, optimizer);
    self.postMessage({ bytes, initial_loss, epochs, examples: examples.length, optimizer_steps: optimizer.step }, [bytes]);
  } catch (error) {
    self.postMessage({ error: error.message });
  }
};
