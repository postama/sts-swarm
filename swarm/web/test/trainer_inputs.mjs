function sparseInputs(inputs, words, values) {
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

function joinWords(entries) {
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

export function prepareTestInputs(inputs, schema) {
  const result = {};
  for (const [name, { type }] of Object.entries(schema.inputs)) {
    if (name !== "action_joins") result[name] = (type === "int32" ? Int32Array : Float32Array).from(inputs[name].flat(Infinity));
  }
  const batch = inputs.legal_mask.length;
  const actions = inputs.legal_mask[0].length;
  const entries = [];
  for (const [frame, rows] of inputs.action_joins.entries()) {
    for (const [action, slots] of rows.entries()) {
      for (const [entity, channels] of slots.entries()) {
        for (const [channel, weight] of channels.entries()) {
          if (weight) entries.push(frame * actions + action, entity, channel, weight);
        }
      }
    }
  }
  return sparseInputs({ ...result, batch, actions, entities: inputs.entity_mask[0].length,
    actors: inputs.actor_mask[0].length }, ...joinWords(entries));
}
