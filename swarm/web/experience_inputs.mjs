import { joinWords, sparseInputs } from "./tactical_trainer.mjs";

export function numbers(values, width) {
  if (!Array.isArray(values) || values.length !== width ||
      !values.every((value) => Number.isFinite(value) && Math.abs(value) <= 1e6)) {
    throw new Error("Invalid board-once feature");
  }
  return values;
}

export function frameInputs([board, actorSlots, candidates], schema, dictionary) {
  if (!Array.isArray(board) || !board.length ||
      !Array.isArray(candidates) || !candidates.length ||
      !Array.isArray(actorSlots) || !actorSlots.length || actorSlots.length > 8 ||
      new Set(actorSlots).size !== actorSlots.length ||
      !actorSlots.every((slot) => Number.isInteger(slot) && slot > 0 && slot < board.length)) {
    throw new Error("Invalid board-once frame");
  }

  const entities = board.length;
  const actions = candidates.length;
  const actors = actorSlots.length;
  const inputs = {
    batch: 1, actions, entities, actors,
    legal_mask: new Float32Array(actions).fill(1),
    entity_fields: new Float32Array(entities * 28),
    entity_mask: new Float32Array(entities).fill(1),
    entity_owners: new Int32Array(entities),
    actor_entity_idx: Int32Array.from(actorSlots),
    actor_mask: new Float32Array(actors).fill(1),
    action_owners: new Int32Array(actions),
    action_scalars: new Float32Array(actions * 24),
    actor_deltas: new Float32Array(actions * actors * 22),
    actor_affected: new Float32Array(actions * actors),
  };

  const tags = [];
  const tokenNumbers = [];
  const tokenOwners = [];
  const groups = new Map();
  const sparse = [];

  function addTokens(entry) {
    if (dictionary && (!Number.isInteger(entry) || entry < 0 || entry >= dictionary.length)) {
      throw new Error("Invalid mechanics token reference");
    }
    const tokens = dictionary ? dictionary[entry] : entry;
    if (!Array.isArray(tokens)) throw new Error("Invalid mechanics tokens");
    if (!tokens.length) return 0;
    const key = dictionary ? entry : JSON.stringify(tokens);
    if (groups.has(key)) return groups.get(key);

    const group = groups.size + 1;
    groups.set(key, group);
    for (const [field, tag, scope, features] of tokens) {
      for (const category of [field, tag, scope]) {
        if (typeof category !== "string") throw new Error("Invalid mechanics category");
        tags.push(Object.hasOwn(schema.vocabulary, category) ? schema.vocabulary[category] : 1);
      }
      for (const feature of numbers(features, 21)) tokenNumbers.push(feature);
      tokenOwners.push(group);
    }
    return group;
  }

  for (const [index, [fields, tokens]] of board.entries()) {
    inputs.entity_fields.set(numbers(fields, 28), index * 28);
    inputs.entity_owners[index] = addTokens(tokens);
  }
  for (const [action, [scalars, tokens, joins, deltas, affected]] of candidates.entries()) {
    inputs.action_scalars.set(numbers(scalars, 24), action * 24);
    inputs.action_owners[action] = addTokens(tokens);
    if (!Array.isArray(deltas) || deltas.length !== actors || !Array.isArray(joins) ||
        !numbers(affected, actors).every((flag) => flag === 0 || flag === 1)) {
      throw new Error("Invalid actor features or joins");
    }
    inputs.actor_affected.set(affected, action * actors);
    for (const [actor, delta] of deltas.entries()) {
      inputs.actor_deltas.set(numbers(delta, 22), (action * actors + actor) * 22);
    }

    const seen = new Set();
    const totals = [0, 0, 0];
    for (const [entity, channel, weight] of joins) {
      const key = entity * 3 + channel;
      if (!Number.isInteger(entity) || entity < 0 || entity >= entities ||
          !Number.isInteger(channel) || channel < 0 || channel > 2 ||
          !Number.isFinite(weight) || weight <= 0 || weight > 1 || seen.has(key)) {
        throw new Error("Invalid action join");
      }
      seen.add(key);
      totals[channel] += weight;
      sparse.push(action, entity, channel, weight);
    }
    if (totals.some((total) => total > 0 && Math.abs(total - 1) >= 1e-6)) {
      throw new Error("Invalid action join weights");
    }
  }

  inputs.tokens = Int32Array.from(tags);
  inputs.token_numbers = Float32Array.from(tokenNumbers);
  inputs.token_owners = Int32Array.from(tokenOwners);
  return sparseInputs(inputs, ...joinWords(sparse));
}
