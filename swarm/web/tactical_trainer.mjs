// The Tactical graph shares entity mechanics across action candidates, then
// contextualizes each candidate independently before the policy and value heads.
const f32 = Math.fround;
const size = (shape) => shape.reduce((a, b) => a * b, 1);

export function readWeights(bytes, schema) {
  const count = schema.weights.reduce((total, { shape }) => total + size(shape), 0);
  if (bytes.byteLength !== count * 4) throw new Error("Invalid Tactical weights length");
  const values = new Float32Array(bytes instanceof ArrayBuffer ? bytes : bytes.slice().buffer);
  if (!values.every(Number.isFinite)) throw new Error("Invalid Tactical weight");
  return values;
}

export function random(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6D2B79F5) | 0;
    let bits = Math.imul(state ^ (state >>> 15), state | 1);
    bits ^= bits + Math.imul(bits ^ (bits >>> 7), bits | 61);
    return ((bits ^ (bits >>> 14)) >>> 0) / 4294967296;
  };
}

export function freshWeights(schema, seed) {
  const next = random(seed);
  return Float32Array.from(schema.weights.flatMap(({ name, shape }) => {
    const bound = name === "mechanics_tags.kernel" ? 0.05 :
      shape.length === 2 ? Math.sqrt(6 / (shape[0] + shape[1])) : 0;
    return Array.from({ length: size(shape) }, () => bound ? (2 * next() - 1) * bound : 0);
  }));
}

export function prepareInputs(inputs, schema, packed = false) {
  const result = {};
  for (const [name, { type }] of Object.entries(schema.inputs)) {
    const input = inputs[name];
    const View = type === "int32" ? Int32Array : Float32Array;
    result[name] = packed ? new View(Uint8Array.fromBase64(input.data).buffer) :
      View.from(input.flat(Infinity));
  }
  const [batch, actions] = packed ? inputs.legal_mask.shape :
    [inputs.legal_mask.length, inputs.legal_mask[0].length];
  return { ...result, batch, actions, entities: result.entity_mask.length / (batch * actions) };
}

function dense(layer, input, tanh = false) {
  const { kernel, bias, outputWidth } = layer;
  const inputWidth = kernel.length / outputWidth;
  const result = new Float32Array(input.length / inputWidth * outputWidth);
  // Sum across the inner dimension, then add the bias as a separate operation.
  for (let x = 0, y = 0; x < input.length; x += inputWidth, y += outputWidth) {
    for (let i = 0; i < inputWidth; i++) {
      const value = input[x + i];
      for (let j = 0, k = i * outputWidth; j < outputWidth; j++, k++) {
        result[y + j] += value * kernel[k];
      }
    }
    for (let j = 0; j < outputWidth; j++) {
      const value = f32(result[y + j] + bias[j]);
      result[y + j] = tanh ? Math.tanh(value) : value;
    }
  }
  return result;
}

function denseBack(layer, input, upstream, activation) {
  const { kernel, outputWidth, kernelGrad, biasGrad } = layer;
  const inputWidth = kernel.length / outputWidth;
  const dx = new Float32Array(input.length);
  for (let x = 0, y = 0; x < input.length; x += inputWidth, y += outputWidth) {
    for (let j = 0; j < outputWidth; j++) {
      const output = activation?.[y + j];
      const grad = activation ? upstream[y + j] * (1 - output * output) : upstream[y + j];
      biasGrad[j] += grad;
      for (let i = 0, k = j; i < inputWidth; i++, k += outputWidth) {
        dx[x + i] += kernel[k] * grad;
        kernelGrad[k] += input[x + i] * grad;
      }
    }
  }
  return dx;
}

function add(a, b) {
  return a.map((value, i) => value + b[i]);
}

function softmax(scores) {
  let max = -Infinity;
  for (const score of scores) max = Math.max(max, score);
  let total = 0;
  const weights = scores.map((score) => {
    const weight = f32(Math.exp(score - max));
    total += weight;
    return weight;
  });
  return { weights: weights.map((weight) => weight / total), logTotal: max + Math.log(total) };
}

function attention(q, k, v, width, heads) {
  const count = q.length / width;
  const depth = width / heads;
  const scale = 1 / Math.sqrt(depth);
  const result = new Float32Array(q.length);
  const weights = new Float32Array(heads * count * count);
  const scores = new Float32Array(count);
  let offset = 0;
  for (let h = 0; h < width; h += depth) {
    for (let i = h; i < q.length; i += width) {
      for (let j = h, column = 0; j < k.length; j += width, column++) {
        let score = 0;
        for (let d = 0; d < depth; d++) score += q[i + d] * k[j + d];
        scores[column] = score * scale;
      }
      const probabilities = softmax(scores).weights;
      weights.set(probabilities, offset);
      offset += count;
      for (let j = h, column = 0; j < v.length; j += width, column++) {
        for (let d = 0; d < depth; d++) result[i + d] += probabilities[column] * v[j + d];
      }
    }
  }
  return { result, weights };
}

function attentionBack(q, k, v, weights, attended, upstream, width, heads) {
  const dq = new Float32Array(q.length);
  const dk = new Float32Array(k.length);
  const dv = new Float32Array(v.length);
  const depth = width / heads;
  const scale = 1 / Math.sqrt(depth);
  let offset = 0;
  for (let h = 0; h < width; h += depth) {
    for (let i = h; i < q.length; i += width) {
      for (let j = h; j < k.length; j += width) {
        const weight = weights[offset++];
        let dot = 0;
        for (let d = 0; d < depth; d++) {
          const grad = upstream[i + d];
          dv[j + d] += weight * grad;
          dot += grad * (v[j + d] - attended[i + d]);
        }
        const scoreGrad = weight * dot * scale;
        for (let d = 0; d < depth; d++) {
          dq[i + d] += scoreGrad * k[j + d];
          dk[j + d] += scoreGrad * q[i + d];
        }
      }
    }
  }
  return [dq, dk, dv];
}

function mechanics(inputs, layers) {
  const tagWidth = 8;
  const tokenWidth = layers.mechanics_tokens.outputWidth;
  const numberWidth = inputs.token_numbers.length / inputs.token_owners.length;
  const featureWidth = 3 * tagWidth + numberWidth;
  let count = 0;
  let owners = 0;
  for (const owner of inputs.token_owners) {
    if (owner) count++;
    owners = Math.max(owners, owner);
  }

  const features = new Float32Array(count * featureWidth);
  const tags = new Int32Array(count * 3);
  const groups = new Int32Array(count);
  for (let src = 0, row = 0; src < inputs.token_owners.length; src++) {
    if (!inputs.token_owners[src]) continue;
    groups[row] = inputs.token_owners[src];
    for (let i = 0; i < 3; i++) {
      const tag = inputs.tokens[src * 3 + i];
      tags[row * 3 + i] = tag;
      features.set(layers.mechanics_tags.kernel.subarray(tag * tagWidth, (tag + 1) * tagWidth),
        row * featureWidth + i * tagWidth);
    }
    features.set(inputs.token_numbers.subarray(src * numberWidth, (src + 1) * numberWidth),
      row * featureWidth + 3 * tagWidth);
    row++;
  }

  const tokens = dense(layers.mechanics_tokens, features, true);
  const scores = dense(layers.mechanics_scores, tokens);
  const weights = scores.map((score) => Math.exp(Math.max(-10, Math.min(10, score))));
  const pool = new Float32Array((owners + 1) * tokenWidth);
  const totals = new Float32Array(owners + 1);
  for (let i = 0; i < count; i++) {
    totals[groups[i]] += weights[i];
    for (let j = 0; j < tokenWidth; j++) {
      pool[groups[i] * tokenWidth + j] += f32(weights[i] * tokens[i * tokenWidth + j]);
    }
  }
  for (let i = 1; i <= owners; i++) {
    for (let j = 0; j < tokenWidth; j++) pool[i * tokenWidth + j] /= Math.max(totals[i], 1e-9);
  }

  function backward(upstream) {
    const dtokens = new Float32Array(tokens.length);
    const dscores = new Float32Array(scores.length);
    for (let i = 0; i < count; i++) {
      const weight = weights[i] / totals[groups[i]];
      for (let j = 0; j < tokenWidth; j++) {
        const group = groups[i] * tokenWidth + j;
        const token = i * tokenWidth + j;
        dtokens[token] = weight * upstream[group];
        if (scores[i] >= -10 && scores[i] <= 10) {
          dscores[i] += dtokens[token] * (tokens[token] - pool[group]);
        }
      }
    }
    const dfeatures = denseBack(layers.mechanics_tokens, features,
      add(dtokens, denseBack(layers.mechanics_scores, tokens, dscores)), tokens);
    for (let i = 0; i < count; i++) {
      for (let j = 0; j < 3 * tagWidth; j++) {
        const tag = tags[i * 3 + Math.floor(j / tagWidth)];
        layers.mechanics_tags.kernelGrad[tag * tagWidth + j % tagWidth] += dfeatures[i * featureWidth + j];
      }
    }
  }
  return { pool, backward, tokenWidth };
}

function candidate(inputs, row, layers, pooled, width, heads, valueLayer) {
  const { pool, tokenWidth } = pooled;
  const fieldsWidth = layers.entities.kernel.length / width - tokenWidth - 2;
  const entityWidth = tokenWidth + fieldsWidth + 2;
  const live = [];
  const first = row * inputs.entities;
  for (let i = first; i < first + inputs.entities; i++) {
    if (inputs.entity_mask[i]) live.push(i);
  }
  const features = new Float32Array(live.length * entityWidth);
  for (const [i, entity] of live.entries()) {
    const owner = inputs.entity_owners[entity] * tokenWidth;
    features.set(pool.subarray(owner, owner + tokenWidth), i * entityWidth);
    features.set(inputs.entity_fields.subarray(entity * fieldsWidth, (entity + 1) * fieldsWidth),
      i * entityWidth + tokenWidth);
    features.set(inputs.joins.subarray(entity * 2, entity * 2 + 2), (i + 1) * entityWidth - 2);
  }
  const initial = dense(layers.entities, features, true);
  const q = dense(layers.query, initial);
  const k = dense(layers.key, initial);
  const v = dense(layers.value, initial);
  const { result: attended, weights } = attention(q, k, v, width, heads);
  const residual = add(initial, dense(layers.attention_output, attended));
  const feed = dense(layers.feed_forward, residual, true);
  const context = add(residual, feed);
  const state = new Float32Array(3 * width + 3);
  for (const [i, entity] of live.entries()) {
    for (let j = 0; j < width; j++) {
      const feature = context[i * width + j];
      state[j] += feature;
      state[width + j] += feature * inputs.joins[entity * 2];
      state[2 * width + j] += feature * inputs.joins[entity * 2 + 1];
    }
  }
  for (let j = 0; j < width; j++) state[j] /= Math.max(1, live.length);
  state.set(inputs.action.subarray(row * 3, row * 3 + 3), 3 * width);
  const prediction = dense(layers.prediction_features, state, true);
  const logit = dense(layers.policy_logits, prediction)[0];
  const value = dense(valueLayer, prediction);

  function backward(policyGrad, valueGrad, poolGrad) {
    const dp = add(denseBack(layers.policy_logits, prediction, [policyGrad]),
      denseBack(valueLayer, prediction, valueGrad));
    const ds = denseBack(layers.prediction_features, state, dp, prediction);
    const dc = new Float32Array(context.length);
    for (const [i, entity] of live.entries()) {
      for (let j = 0; j < width; j++) {
        dc[i * width + j] = ds[j] / live.length +
          ds[width + j] * inputs.joins[entity * 2] + ds[2 * width + j] * inputs.joins[entity * 2 + 1];
      }
    }
    const dr = add(dc, denseBack(layers.feed_forward, residual, dc, feed));
    const da = denseBack(layers.attention_output, attended, dr);
    const [dq, dk, dv] = attentionBack(q, k, v, weights, attended, da, width, heads);
    const di = add(add(dr, denseBack(layers.query, initial, dq)),
      add(denseBack(layers.key, initial, dk), denseBack(layers.value, initial, dv)));
    const df = denseBack(layers.entities, features, di, initial);
    for (const [i, entity] of live.entries()) {
      const owner = inputs.entity_owners[entity];
      if (!owner) continue;
      for (let j = 0; j < tokenWidth; j++) poolGrad[owner * tokenWidth + j] += df[i * entityWidth + j];
    }
  }
  return { logit, value, backward };
}

function imitation(target, indices, logits, weights, logTotal) {
  const mass = indices.reduce((sum, i) => sum + target[i], 0);
  let loss = 0;
  const gradient = weights.map((weight, i) => {
    const probability = target[indices[i]];
    loss += probability * (logTotal - logits[i]);
    return weight * mass - probability;
  });
  return { loss, gradient };
}

export class TacticalTrainer {
  constructor(schema, weights, optimizer, objective) {
    this.schema = schema;
    this.objective = objective;
    this.weights = weights;
    this.gradient = new Float32Array(weights.length);
    this.optimizer = optimizer ?? {
      step: 0, first: new Float32Array(weights.length), second: new Float32Array(weights.length),
    };
    this.layers = {};
    let offset = 0;
    for (const { name, shape } of schema.weights) {
      const [layer, parameter] = name.split(".");
      const entry = this.layers[layer] ??= {};
      const end = offset + size(shape);
      entry[parameter] = weights.subarray(offset, end);
      entry[parameter + "Grad"] = this.gradient.subarray(offset, end);
      entry.outputWidth = shape.at(-1);
      offset = end;
    }
  }

  forward(inputs, labels, gradients = false) {
    const { layers, schema: { width, heads } } = this;
    const { batch, actions } = inputs;
    const valueLayer = layers.run_value ?? layers.combat_value;
    const pooled = mechanics(inputs, layers);
    const poolGrad = gradients ? new Float32Array(pooled.pool.length) : undefined;
    const predictions = [];
    let loss = 0;
    for (let frame = 0; frame < batch; frame++) {
      const candidates = [];
      const indices = [];
      const value = new Float32Array(2);
      for (let i = 0; i < actions; i++) {
        const row = frame * actions + i;
        if (!inputs.legal_mask[row]) continue;
        const result = candidate(inputs, row, layers, pooled, width, heads, valueLayer);
        candidates.push(result);
        indices.push(i);
        value[0] += result.value[0];
        value[1] += result.value[1];
      }
      const count = Math.max(1, candidates.length);
      for (let j = 0; j < 2; j++) value[j] = 1 / (1 + Math.exp(-f32(value[j] / count)));
      const logits = Float32Array.from(candidates, ({ logit }) => logit);
      const { weights, logTotal } = softmax(logits);
      predictions.push({ policy: Array.from(weights), value: Array.from(value) });
      if (!labels) continue;

      const target = labels[frame];
      const policy = this.objective
        ? this.objective(target, actions, indices, logits, weights, logTotal)
        : imitation(target, indices, logits, weights, logTotal);
      loss += policy.loss;
      const targetOffset = actions + (this.objective ? 1 : 0);
      const valueGrad = value.map((v, j) => {
        const delta = v - target[targetOffset + j];
        loss += delta * delta / 2;
        return delta * v * (1 - v) / (batch * count);
      });
      if (gradients) {
        for (const [i, result] of candidates.entries()) {
          result.backward(policy.gradient[i] / batch, valueGrad, poolGrad);
        }
      }
    }

    if (gradients) pooled.backward(poolGrad);
    return { predictions, loss: loss / batch };
  }

  step(scale = 1) {
    const { optimizer, weights, gradient } = this;
    const { first, second, step } = optimizer;
    const b1 = 0.9, b2 = 0.999;
    const firstCorrection = 1 - b1 ** (step + 1);
    const secondCorrection = 1 - b2 ** (step + 1);
    for (let i = 0; i < weights.length; i++) {
      const grad = gradient[i] * scale;
      first[i] = b1 * first[i] + (1 - b1) * grad;
      second[i] = b2 * second[i] + (1 - b2) * grad * grad;
      weights[i] -= 0.003 * (first[i] / firstCorrection) / (Math.sqrt(second[i] / secondCorrection) + 1e-8);
    }
    optimizer.step++;
    gradient.fill(0);
  }

  // Partition frames into minibatches, accumulating gradients across differently
  // sized frames without padding every candidate to the largest frame.
  epoch(examples, seed, batchSize = 16) {
    const order = examples.slice();
    const next = random(seed);
    for (let i = order.length - 1; i > 0; i--) {
      const j = Math.floor(next() * (i + 1));
      [order[i], order[j]] = [order[j], order[i]];
    }
    for (let i = 0; i < order.length; i += batchSize) {
      const batch = order.slice(i, i + batchSize);
      for (const { inputs, labels } of batch) this.forward(inputs, labels, true);
      this.step(1 / batch.length);
    }
    return this.meanLoss(examples);
  }

  meanLoss(examples) {
    return examples.reduce((sum, { inputs, labels }) => sum + this.forward(inputs, labels).loss, 0) / examples.length;
  }
}

export function createArrayTacticalModel(weights, schema) {
  const trainer = new TacticalTrainer(schema, weights);
  return {
    predict(raw, packed = false) {
      const start = performance.now();
      const inputs = prepareInputs(raw, schema, packed);
      const ready = performance.now();
      const { predictions } = trainer.forward(inputs);
      return { predictions, inferenceMs: performance.now() - ready, encodingMs: ready - start };
    },
  };
}
