// Shared Float32 model for public combat and run decisions.
const f32 = Math.fround;
const size = (shape) => shape.reduce((a, b) => a * b, 1);

export function readWeights(bytes, schema) {
  const count = schema.weights.reduce((total, { shape }) => total + size(shape), 0);
  if (bytes.byteLength !== count * 4) throw new Error("Invalid Tactical weights length");
  const values = new Float32Array(bytes instanceof ArrayBuffer ? bytes : new Uint8Array(bytes).buffer);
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

export function shuffledIndices(length, seed) {
  const order = Int32Array.from({ length }, (_, i) => i);
  const next = random(seed);
  for (let i = length - 1; i > 0; i--) {
    const j = Math.floor(next() * (i + 1));
    const swap = order[i];
    order[i] = order[j];
    order[j] = swap;
  }
  return order;
}

export function* tacticalBatches(length, seed, batchSize = 16) {
  const order = shuffledIndices(length, seed);
  for (let start = 0; start < order.length; start += batchSize) {
    yield order.subarray(start, start + batchSize);
  }
}

export function exampleAt(examples, index) {
  return typeof examples.get === "function" ? examples.get(index) : examples[index];
}

export function freshWeights(schema, seed) {
  const next = random(seed);
  return Float32Array.from(schema.weights.flatMap(({ name, shape }) => {
    if (name === "policy_logits.kernel") return Array(size(shape)).fill(0);
    if (name.endsWith(".gamma")) return Array(size(shape)).fill(1);
    const bound = name === "mechanics_tags.kernel" ? 0.05 :
      shape.length === 2 ? Math.sqrt(6 / (shape[0] + shape[1])) : 0;
    return Array.from({ length: size(shape) }, () => bound ? (2 * next() - 1) * bound : 0);
  }));
}

const inputMagic = 0x32495453; // STI2

export function sparseInputs(inputs, words, values) {
  const rows = inputs.batch * inputs.actions;
  const offsets = new Int32Array(rows + 1);
  let offset = 0;
  for (let row = 0; row < rows; row++) {
    offsets[row] = offset;
    while (offset < words.length && words[offset] === row) offset += 4;
  }
  if (offset !== words.length) throw new Error("Invalid sparse action join rows");
  offsets[rows] = offset;
  return Object.assign(inputs, { joinIndices: words, joinValues: values, joinOffsets: offsets });
}

export function joinWords(entries) {
  const values = new Float32Array(entries.length);
  const words = new Int32Array(values.buffer);
  for (let i = 0; i < entries.length; i += 4) {
    words[i] = entries[i];
    words[i + 1] = entries[i + 1];
    words[i + 2] = entries[i + 2];
    values[i + 3] = entries[i + 3];
  }
  return [words, values];
}

function binaryInputs(base64) {
  const bytes = Uint8Array.fromBase64(base64).buffer;
  if (bytes.byteLength < 28) throw new Error("Invalid board-once inputs");
  const [magic, batch, entities, actions, actors, tokens, joins] = new Uint32Array(bytes, 0, 7);
  if (magic !== inputMagic || !batch || !entities || !actions || actors > 8) {
    throw new Error("Invalid board-once input header");
  }
  let offset = 28;
  const take = (Type, count) => {
    const values = new Type(bytes, offset, count);
    offset += count * 4;
    return values;
  };
  const board = batch * entities;
  const choices = batch * actions;
  const actorCount = batch * actors;
  const deltas = choices * actors;
  const inputs = {
    batch, entities, actions, actors,
    tokens: take(Int32Array, tokens * 3),
    token_owners: take(Int32Array, tokens),
    entity_owners: take(Int32Array, board),
    entity_fields: take(Float32Array, board * 28),
    entity_mask: take(Float32Array, board),
    actor_entity_idx: take(Int32Array, actorCount),
    actor_mask: take(Float32Array, actorCount),
    action_owners: take(Int32Array, choices),
    action_scalars: take(Float32Array, choices * 24),
    actor_deltas: take(Float32Array, deltas * 22),
    actor_affected: take(Float32Array, deltas),
    legal_mask: take(Float32Array, choices),
  };
  const start = offset;
  const words = take(Int32Array, joins * 4);
  const numbers = new Float32Array(tokens * 21);
  const source = new Float32Array(bytes, offset);
  let cursor = 0;
  for (let token = 0; token < tokens; token++) {
    const tail = Math.round(source[cursor + 2] * 16);
    if (!(tail >= 0 && tail <= 16) || cursor + 5 + tail > source.length) {
      throw new Error("Invalid mechanics token path");
    }
    numbers.set(source.subarray(cursor, cursor + 5 + tail), token * 21);
    cursor += 5 + tail;
  }
  if (cursor !== source.length) throw new Error("Invalid board-once input length");
  inputs.token_numbers = numbers;
  return sparseInputs(inputs, words, new Float32Array(bytes, start, words.length));
}

export function prepareInputs(inputs, schema, packed = false) {
  if (packed) return binaryInputs(inputs);

  const result = {};
  for (const [name, { type }] of Object.entries(schema.inputs)) {
    if (name === "action_joins") continue;
    const View = type === "int32" ? Int32Array : Float32Array;
    result[name] = View.from(inputs[name].flat(Infinity));
  }
  const batch = inputs.legal_mask.length;
  const actions = inputs.legal_mask[0].length;
  const entities = inputs.entity_mask[0].length;
  const actors = inputs.actor_mask[0].length;
  const sparse = [];
  for (const [frame, rows] of inputs.action_joins.entries()) {
    for (const [action, slots] of rows.entries()) {
      for (const [entity, channels] of slots.entries()) {
        for (const [channel, weight] of channels.entries()) {
          if (weight) sparse.push(frame * actions + action, entity, channel, weight);
        }
      }
    }
  }
  return sparseInputs({ ...result, batch, actions, entities, actors }, ...joinWords(sparse));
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
  const numberWidth = 21;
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

function rmsNorm(layer, input, width) {
  const result = new Float32Array(input.length);
  const inverse = new Float32Array(input.length / width);
  for (let base = 0, row = 0; base < input.length; base += width, row++) {
    let squares = 0;
    for (let j = 0; j < width; j++) squares += input[base + j] ** 2;
    const scale = inverse[row] = 1 / Math.sqrt(squares / width + 1e-6);
    for (let j = 0; j < width; j++) result[base + j] = input[base + j] * scale * layer.gamma[j];
  }
  return { result, inverse };
}

function rmsNormBack(layer, input, inverse, gradient, width) {
  const result = new Float32Array(input.length);
  for (let base = 0, row = 0; base < input.length; base += width, row++) {
    const scale = inverse[row];
    let dot = 0;
    for (let j = 0; j < width; j++) {
      dot += gradient[base + j] * layer.gamma[j] * input[base + j];
      layer.gammaGrad[j] += gradient[base + j] * input[base + j] * scale;
    }
    const correction = dot * scale ** 2 / width;
    for (let j = 0; j < width; j++) {
      result[base + j] = scale * (gradient[base + j] * layer.gamma[j] - input[base + j] * correction);
    }
  }
  return result;
}

function boardBlock(input, layers, index, width, heads) {
  const prefix = "board_" + index + "_";
  const norm = layers[prefix + "attention_norm"];
  const query = layers[prefix + "query"];
  const key = layers[prefix + "key"];
  const value = layers[prefix + "value"];
  const output = layers[prefix + "output"];
  const ffnNorm = layers[prefix + "ffn_norm"];
  const ffn = layers[prefix + "ffn"];
  const { result: normalized, inverse } = rmsNorm(norm, input, width);
  const q = dense(query, normalized);
  const k = dense(key, normalized);
  const v = dense(value, normalized);
  const { result: attended, weights } = attention(q, k, v, width, heads);
  const residual = add(input, dense(output, attended));
  const { result: normalizedResidual, inverse: ffInverse } = rmsNorm(ffnNorm, residual, width);
  const feed = dense(ffn, normalizedResidual, true);

  return {
    hidden: add(residual, feed),
    backward(upstream) {
      const dr = add(upstream, rmsNormBack(ffnNorm, residual, ffInverse,
        denseBack(ffn, normalizedResidual, upstream, feed), width));
      const da = denseBack(output, attended, dr);
      const [dq, dk, dv] = attentionBack(q, k, v, weights, attended, da, width, heads);
      const dn = add(add(denseBack(query, normalized, dq), denseBack(key, normalized, dk)),
        denseBack(value, normalized, dv));
      return add(dr, rmsNormBack(norm, input, inverse, dn, width));
    },
  };
}

function frameModel(inputs, frame, layers, pooled, width, heads, layerCount, valueName) {
  const { pool, tokenWidth } = pooled;
  const boardOffset = frame * inputs.entities;
  const actionOffset = frame * inputs.actions;
  const actorOffset = frame * inputs.actors;
  const entityCount = liveCount(inputs.entity_mask, boardOffset, inputs.entities);
  const actionCount = liveCount(inputs.legal_mask, actionOffset, inputs.actions);
  const actorCount = liveCount(inputs.actor_mask, actorOffset, inputs.actors);
  const fieldWidth = 28;
  const entityWidth = tokenWidth + fieldWidth;
  const actorWidth = width + 22;
  const actionWidth = 6 * width + tokenWidth + 24;

  const fields = new Float32Array(entityCount * entityWidth);
  for (let entity = 0; entity < entityCount; entity++) {
    const boardRow = boardOffset + entity;
    const owner = inputs.entity_owners[boardRow] * tokenWidth;
    fields.set(pool.subarray(owner, owner + tokenWidth), entity * entityWidth);
    fields.set(inputs.entity_fields.subarray(boardRow * fieldWidth, (boardRow + 1) * fieldWidth),
      entity * entityWidth + tokenWidth);
  }

  const initial = dense(layers.entities, fields, true);
  const blocks = [];
  let hidden = initial;
  for (let i = 1; i <= layerCount; i++) {
    const block = boardBlock(hidden, layers, i, width, heads);
    blocks.push(block);
    hidden = block.hidden;
  }
  const board = new Float32Array(2 * width);
  for (let entity = 0; entity < entityCount; entity++) {
    for (let j = 0; j < width; j++) board[j] += hidden[entity * width + j];
  }
  for (let j = 0; j < width; j++) board[j] /= Math.max(1, entityCount);
  board.set(hidden.subarray(0, width), width);
  const valueHidden = dense(layers[valueName + "_hidden"], board, true);
  const value = dense(layers[valueName], valueHidden).map((x) => 1 / (1 + Math.exp(-x)));

  const features = new Float32Array(actionCount * actionWidth);
  const effectRows = [];
  const effectSlots = [];
  const joinStart = inputs.joinOffsets[actionOffset];
  const joinEnd = inputs.joinOffsets[actionOffset + actionCount];
  for (let action = 0; action < actionCount; action++) {
    const row = actionOffset + action;
    const offset = action * actionWidth;
    features.set(board, offset);
    const owner = inputs.action_owners[row] * tokenWidth;
    features.set(pool.subarray(owner, owner + tokenWidth), offset + 6 * width);
    features.set(inputs.action_scalars.subarray(row * 24, (row + 1) * 24),
      offset + 6 * width + tokenWidth);

    for (let actor = 0; actor < actorCount; actor++) {
      if (!inputs.actor_affected[row * inputs.actors + actor]) continue;
      effectRows.push(row * inputs.actors + actor);
      effectSlots.push(inputs.actor_entity_idx[actorOffset + actor]);
    }
  }

  for (let i = joinStart; i < joinEnd; i += 4) {
    const action = inputs.joinIndices[i] - actionOffset;
    const slot = inputs.joinIndices[i + 1] * width;
    const to = action * actionWidth + (2 + inputs.joinIndices[i + 2]) * width;
    const weight = inputs.joinValues[i + 3];
    for (let j = 0; j < width; j++) features[to + j] += hidden[slot + j] * weight;
  }

  const actorInputs = new Float32Array(effectRows.length * actorWidth);
  for (let i = 0; i < effectRows.length; i++) {
    const slot = effectSlots[i] * width;
    actorInputs.set(hidden.subarray(slot, slot + width), i * actorWidth);
    const start = effectRows[i] * 22;
    actorInputs.set(inputs.actor_deltas.subarray(start, start + 22), i * actorWidth + width);
  }
  const effects = dense(layers.actor_effects, actorInputs, true);
  for (let i = 0; i < effectRows.length; i++) {
    const action = Math.floor(effectRows[i] / inputs.actors) - actionOffset;
    const offset = action * actionWidth + 5 * width;
    for (let j = 0; j < width; j++) features[offset + j] += effects[i * width + j];
  }

  const queries = dense(layers.action_features, features, true);
  const logits = dense(layers.policy_logits, queries);

  return {
    logits, value,
    backward(policyGrad, valueGrad, poolGrad) {
      const dq = denseBack(layers.policy_logits, queries, policyGrad);
      const df = denseBack(layers.action_features, features, dq, queries);
      const dValueHidden = denseBack(layers[valueName], valueHidden, valueGrad);
      const dBoard = denseBack(layers[valueName + "_hidden"], board, dValueHidden, valueHidden);
      for (let action = 0; action < actionCount; action++) {
        const offset = action * actionWidth;
        for (let j = 0; j < 2 * width; j++) dBoard[j] += df[offset + j];
        const owner = inputs.action_owners[actionOffset + action];
        if (!owner) continue;
        for (let j = 0; j < tokenWidth; j++) {
          poolGrad[owner * tokenWidth + j] += df[offset + 6 * width + j];
        }
      }

      let dHidden = new Float32Array(hidden.length);
      for (let entity = 0; entity < entityCount; entity++) {
        for (let j = 0; j < width; j++) dHidden[entity * width + j] = dBoard[j] / entityCount;
      }
      for (let j = 0; j < width; j++) dHidden[j] += dBoard[width + j];

      for (let i = joinStart; i < joinEnd; i += 4) {
        const action = inputs.joinIndices[i] - actionOffset;
        const slot = inputs.joinIndices[i + 1] * width;
        const from = action * actionWidth + (2 + inputs.joinIndices[i + 2]) * width;
        const weight = inputs.joinValues[i + 3];
        for (let j = 0; j < width; j++) dHidden[slot + j] += df[from + j] * weight;
      }
      const dEffects = new Float32Array(effects.length);
      for (let i = 0; i < effectRows.length; i++) {
        const action = Math.floor(effectRows[i] / inputs.actors) - actionOffset;
        const offset = action * actionWidth + 5 * width;
        dEffects.set(df.subarray(offset, offset + width), i * width);
      }
      const dActor = denseBack(layers.actor_effects, actorInputs, dEffects, effects);
      for (let i = 0; i < effectSlots.length; i++) {
        const slot = effectSlots[i] * width;
        for (let j = 0; j < width; j++) dHidden[slot + j] += dActor[i * actorWidth + j];
      }

      for (let i = blocks.length - 1; i >= 0; i--) dHidden = blocks[i].backward(dHidden);
      const dFields = denseBack(layers.entities, fields, dHidden, initial);
      for (let entity = 0; entity < entityCount; entity++) {
        const owner = inputs.entity_owners[boardOffset + entity];
        if (!owner) continue;
        for (let j = 0; j < tokenWidth; j++) {
          poolGrad[owner * tokenWidth + j] += dFields[entity * entityWidth + j];
        }
      }
    },
  };
}

function liveCount(mask, offset, capacity) {
  let live = 0;
  while (live < capacity && mask[offset + live]) live++;
  return live;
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
  constructor(schema, weights, optimizer, learningRate = 0.003, objective) {
    this.learningRate = learningRate;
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
    const { layers, schema: { width, heads, layers: depth } } = this;
    const { batch, actions } = inputs;
    const valueName = layers.run_value ? "run_value" : "combat_value";
    const valueWeight = this.objective ? 1 : 4;
    const pooled = mechanics(inputs, layers);
    const poolGrad = gradients ? new Float32Array(pooled.pool.length) : undefined;
    const predictions = [];
    let loss = 0;
    for (let frame = 0; frame < batch; frame++) {
      const result = frameModel(inputs, frame, layers, pooled, width, heads, depth, valueName);
      const { logits, value } = result;
      const { weights, logTotal } = softmax(logits);
      predictions.push({ policy: Array.from(weights), value: Array.from(value) });
      if (!labels) continue;

      const indices = Array.from(logits.keys());
      const target = labels[frame];
      const policy = this.objective
        ? this.objective(target, actions, indices, logits, weights, logTotal)
        : imitation(target, indices, logits, weights, logTotal);
      loss += policy.loss;
      const targetOffset = actions + (this.objective ? 1 : 0);
      const valueGrad = value.map((v, j) => {
        const delta = v - target[targetOffset + j];
        loss += valueWeight * delta * delta / 2;
        return valueWeight * delta * v * (1 - v) / batch;
      });
      if (gradients) result.backward(policy.gradient.map((g) => g / batch), valueGrad, poolGrad);
    }

    if (gradients) pooled.backward(poolGrad);
    return { predictions, loss: loss / batch };
  }

  step(scale = 1) {
    const { optimizer, weights, gradient } = this;
    const { first, second, step } = optimizer;
    const maxNorm = 5;
    let squaredNorm = 0;
    for (const grad of gradient) squaredNorm += grad * grad;
    const norm = Math.sqrt(squaredNorm) * Math.abs(scale);
    if (!Number.isFinite(norm)) throw new Error("Non-finite training gradient");
    if (norm > maxNorm) scale *= maxNorm / norm;

    const b1 = 0.9, b2 = 0.999;
    const firstCorrection = 1 - b1 ** (step + 1);
    const secondCorrection = 1 - b2 ** (step + 1);
    // Stage the whole update so a non-finite value cannot partially mutate Adam.
    const nextWeights = new Float32Array(weights.length);
    const nextFirst = new Float32Array(weights.length);
    const nextSecond = new Float32Array(weights.length);
    for (let i = 0; i < weights.length; i++) {
      const grad = gradient[i] * scale;
      nextFirst[i] = b1 * first[i] + (1 - b1) * grad;
      nextSecond[i] = b2 * second[i] + (1 - b2) * grad * grad;
      nextWeights[i] = weights[i] - this.learningRate * (nextFirst[i] / firstCorrection) /
        (Math.sqrt(nextSecond[i] / secondCorrection) + 1e-8);
      if (!(Number.isFinite(nextWeights[i]) && Number.isFinite(nextFirst[i]) && Number.isFinite(nextSecond[i]))) {
        throw new Error("Non-finite Adam update");
      }
    }
    weights.set(nextWeights);
    first.set(nextFirst);
    second.set(nextSecond);
    optimizer.step++;
    gradient.fill(0);
  }

  // Partition frames into minibatches, accumulating gradients across differently
  // sized frames without padding every candidate to the largest frame.
  epoch(examples, seed, batchSize) {
    for (const batch of tacticalBatches(examples.length, seed, batchSize)) {
      this.accumulate(examples, batch);
      this.step(1 / batch.length);
    }
    return this.meanLoss(examples);
  }

  accumulate(examples, batch) {
    for (const index of batch) {
      const { inputs, labels } = exampleAt(examples, index);
      this.forward(inputs, labels, true);
    }
  }

  meanLoss(examples) {
    let sum = 0;
    for (let i = 0; i < examples.length; i++) {
      const { inputs, labels } = exampleAt(examples, i);
      sum += this.forward(inputs, labels).loss;
    }
    return sum / examples.length;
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
