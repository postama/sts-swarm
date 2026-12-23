const floatWord = new Float32Array(1);
const word = new Uint32Array(floatWord.buffer);
export function bits(value) {
  floatWord[0] = value;
  return word[0];
}

function product(shape) {
  return shape.reduce((a, b) => a * b, 1);
}

function concatenate(Type, parts) {
  const output = new Type(parts.reduce((size, part) => size + part.length, 0));
  let offset = 0;
  for (const part of parts) {
    output.set(part, offset);
    offset += part.length;
  }
  return output;
}

function prefixes(counts) {
  const offsets = new Uint32Array(counts.length + 1);
  for (let i = 0; i < counts.length; i++) offsets[i + 1] = offsets[i] + counts[i];
  return offsets;
}

class BatchProgram {
  constructor(schema, training) {
    this.training = training;
    this.weights = new Map();
    this.parameters = 0;
    for (const { name, shape } of schema.weights) {
      this.weights.set(name, { offset: this.parameters, length: product(shape), shape });
      this.parameters += product(shape);
    }
    this.clipScale = this.parameters * 3;
    this.lossTotal = this.clipScale + 1;
    this.size = this.lossTotal + 1;
    this.data = new Uint32Array(65536);
    this.dataLength = 0;
    this.forward = [];
    this.backward = [];
  }

  tensor(length) {
    const tensor = { offset: this.size, length };
    this.size += length;
    return tensor;
  }

  store(words) {
    const start = this.dataLength;
    this.dataLength += words.length;
    if (this.dataLength > this.data.length) {
      const expanded = new Uint32Array(Math.max(this.dataLength, this.data.length * 2));
      expanded.set(this.data);
      this.data = expanded;
    }
    this.data.set(words, start);
    return start;
  }

  constants(floats) {
    const tensor = { ...this.tensor(floats.length), constant: true };
    this.forward.push(["loadInput", tensor.length, [
      tensor.length, tensor.offset, this.store(new Uint32Array(floats.buffer, floats.byteOffset, floats.length)),
    ]]);
    return tensor;
  }

  // A link describes a contiguous span, allowing the same route operation to
  // encode sparse joins, concatenations, residuals, and gradient scatters.
  route(length, arrange) {
    const output = this.tensor(length);
    const forward = new Map();
    const backward = new Map();
    function addLink(groups, to, from, count, weight) {
      let group = groups.get(to);
      if (!group) {
        group = { count, links: [] };
        groups.set(to, group);
      }
      if (group.count !== count) throw new Error("Overlapping Tactical route spans");
      group.links.push(from, weight);
    }
    arrange((destination, source, index, count, scale = 1) => {
      const weight = bits(scale);
      addLink(forward, output.offset + destination, source.offset + index, count, weight);
      if (this.training && !source.constant) {
        addLink(backward, source.offset + index, output.offset + destination, count, weight);
      }
    });
    const forwardPass = this.routePass("routeForward", forward);
    const backwardPass = this.routePass("routeBackward", backward);
    if (forwardPass) this.forward.push(forwardPass);
    if (backwardPass) this.backward.push([backwardPass]);
    return output;
  }

  routePass(name, groups) {
    if (!groups.size) return null;
    let stride = 0;
    let linksLength = 0;
    const headers = new Uint32Array(groups.size * 4);
    let i = 0;
    for (const [target, { count, links }] of groups) {
      headers.set([target, count, linksLength, linksLength + links.length], i);
      i += 4;
      linksLength += links.length;
      stride = Math.max(stride, count);
    }
    const links = concatenate(Uint32Array, Array.from(groups.values(), (group) => group.links));
    const size = groups.size * stride;
    return [name, size, [size, stride, this.store(headers), this.store(links)]];
  }

  dense(name, input, activation = false) {
    const kernel = this.weights.get(name + ".kernel");
    const bias = this.weights.get(name + ".bias");
    const [inputWidth, outputWidth] = kernel.shape;
    const rows = input.length / inputWidth;
    const output = this.tensor(rows * outputWidth);
    const args = [rows, inputWidth, outputWidth, input.offset, kernel.offset, bias.offset, output.offset, Number(activation)];
    this.forward.push(["denseForward", output.length, args]);
    this.backward.push([
      ["denseInputGradient", input.length, args],
      ["denseParameterGradient", kernel.length + bias.length, args],
    ]);
    return output;
  }

  add(a, b) {
    return this.route(a.length, (link) => {
      link(0, a, 0, a.length);
      link(0, b, 0, b.length);
    });
  }

  rmsNorm(name, input, width) {
    const gamma = this.weights.get(name + ".gamma");
    const output = this.tensor(input.length);
    const inverse = this.tensor(input.length / width);
    const args = [inverse.length, width, input.offset, gamma.offset, output.offset, inverse.offset];
    this.forward.push(["rmsInverse", inverse.length, args], ["rmsForward", output.length, args]);
    this.backward.push([["rmsInputGradient", input.length, args], ["rmsParameterGradient", width, args]]);
    return output;
  }

  attention(q, k, v, { frames, width, heads, entityCounts, entityStarts, entityFrames }) {
    const maxEntities = Math.max(...entityCounts);
    const pairs = frames.length * heads * maxEntities ** 2;
    const scores = this.tensor(pairs);
    const weights = this.tensor(pairs);
    const output = this.tensor(q.length);
    const args = [frames.length, width, heads, maxEntities, entityStarts, entityFrames,
      q.offset, k.offset, v.offset, scores.offset, weights.offset, output.offset];
    this.forward.push(["attentionScores", pairs, args], ["attentionWeights", pairs, args],
      ["attentionMix", output.length, args]);
    this.backward.push([["attentionScoreGradient", pairs, args], ["attentionGradient", output.length, args]]);
    return output;
  }

  mechanics(frames, tokenWidth) {
    const tokenStarts = prefixes(frames.map(({ inputs }) => inputs.token_owners.length));
    const tokenCount = tokenStarts.at(-1);
    const owners = new Uint32Array(tokenCount);
    const groupStarts = new Uint32Array(frames.length + 1);
    const ranges = [0];
    for (const [frame, { inputs }] of frames.entries()) {
      const start = tokenStarts[frame];
      let previous = 0;
      for (const [i, group] of inputs.token_owners.entries()) {
        if (group !== previous) ranges.push(start + i);
        owners[start + i] = ranges.length - 1;
        previous = group;
      }
      ranges.push(tokenStarts[frame + 1]);
      groupStarts[frame + 1] = ranges.length - 1;
    }

    const numbers = this.constants(concatenate(Float32Array, frames.map(({ inputs }) => inputs.token_numbers)));
    const tagWeights = this.weights.get("mechanics_tags.kernel");
    const features = this.route(tokenCount * 45, (link) => {
      for (const [frame, { inputs }] of frames.entries()) {
        const start = tokenStarts[frame];
        for (let row = 0; row < inputs.token_owners.length; row++) {
          const token = start + row;
          const offset = token * 45;
          for (let i = 0; i < 3; i++) link(offset + i * 8, tagWeights, inputs.tokens[row * 3 + i] * 8, 8);
          link(offset + 24, numbers, token * 21, 21);
        }
      }
    });
    const tokens = this.dense("mechanics_tokens", features, true);
    const scores = this.dense("mechanics_scores", tokens);
    const groups = ranges.length - 1;
    const pooled = this.tensor(groups * tokenWidth);
    const totals = this.tensor(groups);
    const args = [groups, tokenCount, tokenWidth, tokens.offset, scores.offset, this.store(ranges),
      this.store(owners), pooled.offset, totals.offset];
    this.forward.push(["mechanicsPool", pooled.length, args]);
    this.backward.push([["mechanicsGradient", tokenCount, args]]);
    return { pooled, groupStarts };
  }
}

export function tacticalProgram(schema, frames, { training, adamStep, learningRate, loss }) {
  const program = new BatchProgram(schema, training);
  const { width, heads, layers } = schema;
  const tokenWidth = Math.floor(width / 2);
  const entityWidth = tokenWidth + 28;
  const actorWidth = width + 22;
  const actionWidth = 6 * width + tokenWidth + 24;
  const entityCounts = frames.map(({ inputs }) => inputs.entities);
  const actionCounts = frames.map(({ inputs }) => inputs.actions);
  const entityOffsets = prefixes(entityCounts);
  const actionOffsets = prefixes(actionCounts);
  const entities = entityOffsets.at(-1);
  const actions = actionOffsets.at(-1);
  const entityFrames = new Uint32Array(entities);
  for (let i = 0; i < frames.length; i++) entityFrames.fill(i, entityOffsets[i], entityOffsets[i + 1]);
  const layout = { frames, width, heads, entityCounts,
    entityStarts: program.store(entityOffsets), entityFrames: program.store(entityFrames) };

  const { pooled, groupStarts } = program.mechanics(frames, tokenWidth);
  const fields = program.constants(concatenate(Float32Array, frames.map(({ inputs }) => inputs.entity_fields)));
  const boardInput = program.route(entities * entityWidth, (link) => {
    for (const [frame, { inputs }] of frames.entries()) {
      for (let i = 0; i < inputs.entities; i++) {
        const row = entityOffsets[frame] + i;
        const owner = groupStarts[frame] + inputs.entity_owners[i];
        link(row * entityWidth, pooled, owner * tokenWidth, tokenWidth);
        link(row * entityWidth + tokenWidth, fields, row * 28, 28);
      }
    }
  });
  let hidden = program.dense("entities", boardInput, true);
  for (let layer = 1; layer <= layers; layer++) {
    const prefix = "board_" + layer + "_";
    const norm = program.rmsNorm(prefix + "attention_norm", hidden, width);
    const q = program.dense(prefix + "query", norm);
    const k = program.dense(prefix + "key", norm);
    const v = program.dense(prefix + "value", norm);
    const attended = program.attention(q, k, v, layout);
    const residual = program.add(hidden, program.dense(prefix + "output", attended));
    const ffInput = program.rmsNorm(prefix + "ffn_norm", residual, width);
    hidden = program.add(residual, program.dense(prefix + "ffn", ffInput, true));
  }

  const board = program.route(frames.length * 2 * width, (link) => {
    for (let frame = 0; frame < frames.length; frame++) {
      const first = entityOffsets[frame] * width;
      const to = frame * 2 * width;
      for (let i = 0; i < entityCounts[frame]; i++) {
        link(to, hidden, first + i * width, width, 1 / entityCounts[frame]);
      }
      link(to + width, hidden, first, width);
    }
  });
  const value = program.dense("combat_value", program.dense("combat_value_hidden", board, true));

  const effects = [];
  for (const [frame, { inputs }] of frames.entries()) {
    for (let row = 0; row < inputs.actor_affected.length; row++) {
      if (inputs.actor_affected[row]) {
        effects.push({
          entity: entityOffsets[frame] + inputs.actor_entity_idx[row % inputs.actors],
          action: actionOffsets[frame] + Math.floor(row / inputs.actors),
          scalars: inputs.actor_deltas.subarray(row * 22, (row + 1) * 22),
        });
      }
    }
  }
  const deltas = program.constants(concatenate(Float32Array, effects.map(({ scalars }) => scalars)));
  const effectInputs = program.route(effects.length * actorWidth, (link) => {
    for (const [i, { entity }] of effects.entries()) {
      link(i * actorWidth, hidden, entity * width, width);
      link(i * actorWidth + width, deltas, i * 22, 22);
    }
  });
  const encodedEffects = program.dense("actor_effects", effectInputs, true);

  const scalars = program.constants(concatenate(Float32Array, frames.map(({ inputs }) => inputs.action_scalars)));
  const actionInput = program.route(actions * actionWidth, (link) => {
    for (const [frame, { inputs }] of frames.entries()) {
      const start = actionOffsets[frame];
      for (let i = 0; i < inputs.actions; i++) {
        const row = start + i;
        const to = row * actionWidth;
        const owner = groupStarts[frame] + inputs.action_owners[i];
        link(to, board, frame * 2 * width, 2 * width);
        link(to + 6 * width, pooled, owner * tokenWidth, tokenWidth);
        link(to + 6 * width + tokenWidth, scalars, row * 24, 24);
      }
      for (let i = 0; i < inputs.joinIndices.length; i += 4) {
        const to = (start + inputs.joinIndices[i]) * actionWidth + (2 + inputs.joinIndices[i + 2]) * width;
        link(to, hidden, (entityOffsets[frame] + inputs.joinIndices[i + 1]) * width, width, inputs.joinValues[i + 3]);
      }
    }
    for (const [i, { action }] of effects.entries()) {
      link(action * actionWidth + 5 * width, encodedEffects, i * width, width);
    }
  });
  const policy = program.dense("policy_logits", program.dense("action_features", actionInput, true));
  const labels = concatenate(Float32Array, frames.map(({ label }) => label));
  const lossValues = program.tensor(frames.length);
  program.forward.push(["objective", frames.length, [
    frames.length, program.store(actionOffsets), program.store(new Uint32Array(labels.buffer)),
    policy.offset, value.offset, lossValues.offset, Number(training),
  ]]);
  if (loss) program.forward.push(["accumulateLoss", 1, [frames.length, lossValues.offset, program.lossTotal]]);
  const commands = program.forward;
  if (training) {
    for (const pass of program.backward.reverse()) commands.push(...pass);
    if (adamStep) {
      const { parameters, clipScale } = program;
      commands.push(["clipGradient", 1, [parameters, bits(1 / frames.length), clipScale]],
        ["adam", parameters, [parameters, 0, clipScale, bits(learningRate), bits(1 - 0.9 ** adamStep),
          bits(1 - 0.999 ** adamStep)]]);
    }
  }

  return { commands, size: program.size, data: program.data.subarray(0, program.dataLength) };
}
