import { exampleAt, shuffledIndices, TacticalTrainer } from "./tactical_trainer.mjs";

export function computeGAE(rows, values, gamma = 1, lambda = 0.95) {
  if (rows.length !== values.length) throw new Error("GAE requires one value per decision");
  let next = [0, 0];
  let future = [0, 0];
  const targets = new Array(rows.length);
  for (let i = rows.length - 1; i >= 0; i--) {
    const { done, step_progress, step_win } = rows[i];
    const rewards = [step_progress, step_win];
    const value = values[i];
    future = value.map((v, j) => rewards[j] - v + (done ? 0 : gamma * (next[j] + lambda * future[j])));
    next = value;
    targets[i] = {
      ...rows[i],
      value: value.map((v, j) => Math.max(0, Math.min(1, v + future[j]))),
      advantage: 0.75 * future[0] + 0.25 * future[1],
    };
  }
  return targets;
}

export function standardizeAdvantages(advantages) {
  const mean = advantages.reduce((sum, value) => sum + value, 0) / advantages.length;
  const centered = advantages.map((value) => value - mean);
  const scale = Math.sqrt(centered.reduce((sum, value) => sum + value ** 2, 0) / centered.length + 1e-8);
  return centered.map((value) => value / scale);
}

function ppo(target, actions, indices, logits, policy, logTotal) {
  const selected = indices.findIndex((index) => target[index] === 1);
  const behavior = Math.max(target[actions], 1e-8);
  const advantage = target[actions + 3];
  const logRatio = logits[selected] - logTotal - Math.log(behavior);
  const maxLogRatio = Math.log(10);
  const ratio = Math.exp(Math.min(logRatio, maxLogRatio));
  const clipped = Math.min(1.2, Math.max(0.8, ratio));
  const logPolicy = Array.from(logits, (logit) => logit - logTotal);
  const meanLog = logPolicy.reduce((sum, log, i) => sum + policy[i] * log, 0);
  const active = logRatio <= maxLogRatio && ratio * advantage <= clipped * advantage;
  const gradient = policy.map((p, i) =>
    (active ? -advantage * ratio * ((i === selected ? 1 : 0) - p) : 0) +
    0.01 * p * (logPolicy[i] - meanLog));
  return { loss: -Math.min(ratio * advantage, clipped * advantage) + 0.01 * meanLog, gradient };
}

export class StrategicTrainer extends TacticalTrainer {
  constructor(schema, weights, optimizer, learningRate) {
    super(schema, weights, optimizer, learningRate, ppo);
  }

  forward(inputs, labels, gradients = false) {
    if (!labels) return super.forward(inputs);
    const advantages = standardizeAdvantages(labels.map((label) => label[inputs.actions + 3]));
    return super.forward(inputs, labels.map((label, i) => {
      const standardized = Float32Array.from(label);
      standardized[inputs.actions + 3] = advantages[i];
      return standardized;
    }), gradients);
  }

  #minibatch(examples, indices, gradients) {
    const rawAdvantages = new Array(indices.length);
    const hasAdvantage = typeof examples.advantage === "function";
    for (let i = 0; i < indices.length; i++) {
      rawAdvantages[i] = hasAdvantage ? examples.advantage(indices[i]) : examples[indices[i]].advantage;
    }
    const advantages = standardizeAdvantages(rawAdvantages);
    let loss = 0;
    for (let i = 0; i < indices.length; i++) {
      const { inputs, selected, behavior, value } = exampleAt(examples, indices[i]);
      const selection = new Float32Array(inputs.actions);
      selection[selected] = 1;
      const labels = [Float32Array.from([...selection, behavior, ...value, advantages[i]])];
      loss += super.forward(inputs, labels, gradients).loss;
    }
    return loss;
  }

  epoch(examples, seed, batchSize = 16) {
    const order = shuffledIndices(examples.length, seed);
    const mergeTail = order.length > 1 && order.length % batchSize === 1;
    for (let i = 0; i < order.length;) {
      const end = Math.min(order.length, i + batchSize);
      const batchEnd = mergeTail && end === order.length - 1 ? end + 1 : end;
      const batch = order.subarray(i, batchEnd);
      this.#minibatch(examples, batch, true);
      this.step(1 / batch.length);
      i = batchEnd;
    }
    return this.meanLoss(examples, batchSize);
  }

  meanLoss(examples, batchSize = 16) {
    let loss = 0;
    for (let i = 0; i < examples.length; i += batchSize) {
      const end = Math.min(examples.length, i + batchSize);
      const indices = new Int32Array(end - i);
      for (let k = 0; k < indices.length; k++) indices[k] = i + k;
      loss += this.#minibatch(examples, indices, false);
    }
    return loss / examples.length;
  }
}
