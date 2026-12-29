import { tacticalVocabulary } from "./vocabulary.mjs";

// Bias precedes kernel within a dense layer, and board blocks follow their
// numerical layer order.
export function modelWeights({ width, layers, vocab_size }, valueName) {
  const tokenWidth = Math.floor(width / 2);
  const parameter = (name, shape) => ({ name, shape });
  const dense = (name, input, output) => [
    parameter(name + ".bias", [output]),
    parameter(name + ".kernel", [input, output]),
  ];
  const blocks = [];
  for (let i = 1; i <= layers; i++) {
    const name = "board_" + i + "_";
    blocks.push(
      parameter(name + "attention_norm.gamma", [width]),
      ...["query", "key", "value", "output"].flatMap((part) => dense(name + part, width, width)),
      parameter(name + "ffn_norm.gamma", [width]),
      ...dense(name + "ffn", width, width),
    );
  }
  return [
    parameter("mechanics_tags.kernel", [vocab_size, 8]),
    ...dense("mechanics_tokens", 45, tokenWidth),
    ...dense("mechanics_scores", tokenWidth, 1),
    ...dense("entities", tokenWidth + 28, width),
    ...blocks,
    ...dense("actor_effects", width + 22, width),
    ...dense("action_features", 6 * width + tokenWidth + 24, width),
    ...dense("policy_logits", width, 1),
    ...dense(valueName + "_hidden", 2 * width, width),
    ...dense(valueName, width, 2),
  ];
}

export const defaultArchitecture = Object.freeze({ width: 16, heads: 2, layers: 1 });

const vocabulary = tacticalVocabulary;
const structure = {
  version: 3,
  vocab_size: Object.keys(vocabulary).length + 2,
  scales: {"block": 20, "count": 8, "damage": 8, "die_step": 6, "energy": 6, "gold": 70, "hp": 20, "max_hp": 20, "miracles": 5, "poison_delta": 8, "strength": 8, "turns": 8, "vulnerable": 4, "weak": 4},
  search: {"depth": 32, "exploration": 1.4, "simulations": 8},
  inputs: {
    action_joins: {"shape": ["batch", "actions", "entities", 3], "type": "float32"},
    action_owners: {"shape": ["batch", "actions"], "type": "int32"},
    action_scalars: {"shape": ["batch", "actions", 24], "type": "float32"},
    actor_affected: {"shape": ["batch", "actions", "actors"], "type": "float32"},
    actor_deltas: {"shape": ["batch", "actions", "actors", 22], "type": "float32"},
    actor_entity_idx: {"shape": ["batch", "actors"], "type": "int32"},
    actor_mask: {"shape": ["batch", "actors"], "type": "float32"},
    entity_fields: {"shape": ["batch", "entities", 28], "type": "float32"},
    entity_mask: {"shape": ["batch", "entities"], "type": "float32"},
    entity_owners: {"shape": ["batch", "entities"], "type": "int32"},
    legal_mask: {"shape": ["batch", "actions"], "type": "float32"},
    token_numbers: {"shape": ["tokens", 21], "type": "float32"},
    token_owners: {"shape": ["tokens", 1], "type": "int32"},
    tokens: {"shape": ["tokens", 3], "type": "int32"},
  },
  outputs: {
    combat_value: {"shape": ["batch", 2], "type": "float32"},
    policy_logits: {"shape": ["batch", "actions"], "type": "float32"},
  },
  vocabulary,
};
export function tacticalSchemaFor({ width, heads, layers }) {
  const schema = { ...structure, width, heads, layers };
  return { ...schema, weights: modelWeights(schema, "combat_value") };
}

export const tacticalSchema = tacticalSchemaFor(defaultArchitecture);
