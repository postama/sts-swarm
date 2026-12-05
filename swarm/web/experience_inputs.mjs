export function numbers(values, width) {
  if (!Array.isArray(values) || values.length !== width ||
      !values.every((value) => Number.isFinite(value) && Math.abs(value) <= 1e6)) {
    throw new Error("Invalid Tactical feature");
  }
  return values;
}

export function frameInputs([candidates, table], schema) {
  const actions = candidates.length;
  if (!actions) throw new Error("Empty self-play frame");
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
  return inputs;
}
