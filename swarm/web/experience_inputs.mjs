import { joinWords, sparseInputs } from "./tactical_trainer.mjs";

export function numbers(values, width) {
  if (!Array.isArray(values) || values.length !== width ||
      !values.every((value) => Number.isFinite(value) && Math.abs(value) <= 1e6)) {
    throw new Error("Invalid board-once feature");
  }
  return values;
}

export function createSharedDictionary(schema) {
  const entries = [null];
  let byKey = new Map();
  let vocab = schema.vocabulary;

  function intern(tokens) {
    if (!Array.isArray(tokens)) throw new Error("Invalid mechanics tokens");
    if (!tokens.length) return 0;
    const key = JSON.stringify(tokens);
    const existing = byKey.get(key);
    if (existing !== undefined) return existing;

    const count = tokens.length;
    const tags = new Int32Array(count * 3);
    const tokenNumbers = new Float32Array(count * 21);
    for (let t = 0; t < count; t++) {
      const [field, tag, scope, features] = tokens[t];
      const categories = [field, tag, scope];
      for (let c = 0; c < 3; c++) {
        const category = categories[c];
        if (typeof category !== "string") throw new Error("Invalid mechanics category");
        tags[t * 3 + c] = Object.hasOwn(vocab, category) ? vocab[category] : 1;
      }
      tokenNumbers.set(numbers(features, 21), t * 21);
    }
    const id = entries.length;
    entries.push({ count, tags, numbers: tokenNumbers });
    byKey.set(key, id);
    return id;
  }

  return {
    entries,
    forEpisode(dictionary) {
      const mapped = new Int32Array(dictionary.length).fill(-1);
      return (entry) => {
        if (!Number.isInteger(entry) || entry < 0 || entry >= dictionary.length) {
          throw new Error("Invalid mechanics token reference");
        }
        const cached = mapped[entry];
        if (cached !== -1) return cached;
        const id = intern(dictionary[entry]);
        mapped[entry] = id;
        return id;
      };
    },
    seal() {
      byKey = null;
      vocab = null;
      return entries;
    },
  };
}

export function packFrame([board, actorSlots, candidates], resolveToken) {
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
  let joinCount = 0;
  for (let action = 0; action < actions; action++) {
    const joins = candidates[action]?.[2];
    if (!Array.isArray(joins)) throw new Error("Invalid actor features or joins");
    joinCount += joins.length;
  }

  const totalWords =
    entities * 28 +
    entities +
    actors +
    actions +
    actions * 24 +
    actions * actors * 22 +
    actions * actors +
    joinCount * 4 +
    (actions + 1);
  const buffer = new ArrayBuffer(totalWords * 4);
  let byteOffset = 0;
  const take = (Type, count) => {
    const view = new Type(buffer, byteOffset, count);
    byteOffset += count * 4;
    return view;
  };

  const entity_fields = take(Float32Array, entities * 28);
  const entity_dict_ids = take(Int32Array, entities);
  const actor_entity_idx = take(Int32Array, actors);
  const action_dict_ids = take(Int32Array, actions);
  const action_scalars = take(Float32Array, actions * 24);
  const actor_deltas = take(Float32Array, actions * actors * 22);
  const actor_affected = take(Float32Array, actions * actors);
  const joinStart = byteOffset;
  const joinIndices = take(Int32Array, joinCount * 4);
  const joinValues = new Float32Array(buffer, joinStart, joinCount * 4);
  const joinOffsets = take(Int32Array, actions + 1);

  actor_entity_idx.set(actorSlots);

  for (let index = 0; index < entities; index++) {
    const [fields, tokens] = board[index];
    entity_fields.set(numbers(fields, 28), index * 28);
    entity_dict_ids[index] = resolveToken(tokens);
  }

  let joinPos = 0;
  for (let action = 0; action < actions; action++) {
    const [scalars, tokens, joins, deltas, affected] = candidates[action];
    action_scalars.set(numbers(scalars, 24), action * 24);
    action_dict_ids[action] = resolveToken(tokens);
    if (!Array.isArray(deltas) || deltas.length !== actors ||
        !numbers(affected, actors).every((flag) => flag === 0 || flag === 1)) {
      throw new Error("Invalid actor features or joins");
    }
    actor_affected.set(affected, action * actors);
    for (let actor = 0; actor < actors; actor++) {
      actor_deltas.set(numbers(deltas[actor], 22), (action * actors + actor) * 22);
    }

    joinOffsets[action] = joinPos;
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
      joinIndices[joinPos] = action;
      joinIndices[joinPos + 1] = entity;
      joinIndices[joinPos + 2] = channel;
      joinValues[joinPos + 3] = weight;
      joinPos += 4;
    }
    if (totals.some((total) => total > 0 && Math.abs(total - 1) >= 1e-6)) {
      throw new Error("Invalid action join weights");
    }
  }
  joinOffsets[actions] = joinPos;

  return {
    entities, actions, actors,
    entity_fields, entity_dict_ids, actor_entity_idx,
    action_dict_ids, action_scalars, actor_deltas, actor_affected,
    joinIndices, joinValues, joinOffsets,
  };
}

export function materializeFrame(packed, dictionaryEntries) {
  const { entities, actions, actors, entity_dict_ids, action_dict_ids } = packed;
  const entity_owners = new Int32Array(entities);
  const action_owners = new Int32Array(actions);
  const groups = new Map();
  const groupEntries = [];
  let totalTokens = 0;

  function addGroup(dictId) {
    if (!dictId) return 0;
    const existing = groups.get(dictId);
    if (existing !== undefined) return existing;
    const group = groupEntries.length + 1;
    groups.set(dictId, group);
    const compiled = dictionaryEntries[dictId];
    groupEntries.push(compiled);
    totalTokens += compiled.count;
    return group;
  }

  for (let i = 0; i < entities; i++) entity_owners[i] = addGroup(entity_dict_ids[i]);
  for (let i = 0; i < actions; i++) action_owners[i] = addGroup(action_dict_ids[i]);

  const tokens = new Int32Array(totalTokens * 3);
  const token_numbers = new Float32Array(totalTokens * 21);
  const token_owners = new Int32Array(totalTokens);
  let tokenOffset = 0;
  for (let g = 0; g < groupEntries.length; g++) {
    const { count, tags, numbers: entryNumbers } = groupEntries[g];
    tokens.set(tags, tokenOffset * 3);
    token_numbers.set(entryNumbers, tokenOffset * 21);
    token_owners.fill(g + 1, tokenOffset, tokenOffset + count);
    tokenOffset += count;
  }

  return {
    batch: 1, actions, entities, actors,
    legal_mask: new Float32Array(actions).fill(1),
    entity_fields: packed.entity_fields,
    entity_mask: new Float32Array(entities).fill(1),
    entity_owners,
    actor_entity_idx: packed.actor_entity_idx,
    actor_mask: new Float32Array(actors).fill(1),
    action_owners,
    action_scalars: packed.action_scalars,
    actor_deltas: packed.actor_deltas,
    actor_affected: packed.actor_affected,
    tokens,
    token_numbers,
    token_owners,
    joinIndices: packed.joinIndices,
    joinValues: packed.joinValues,
    joinOffsets: packed.joinOffsets,
  };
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
