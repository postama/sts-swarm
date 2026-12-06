import { playableVocabulary } from "./playable_categories.mjs";

// Keep the CPU EXLA Tactical reference indices. 0 is padding and 1 is unknown.
const categories = [
  "atom/bag", "atom/number", "atom/probability", "atom/sequence",
  "atom/set", "actor_ref/self", "enum/actor", "enum/add",
  "enum/all_players", "enum/attack", "enum/attack_or_skip", "enum/before_evaluation",
  "enum/block", "enum/board_game_status", "enum/calm", "enum/cancel",
  "enum/card_block_bonus", "enum/chosen", "enum/chosen_enemy", "enum/chosen_player",
  "enum/combat", "enum/combat_end", "enum/combat_start", "enum/count",
  "enum/damage", "enum/dark", "enum/defect", "enum/die",
  "enum/die_face", "enum/die_locked", "enum/discard", "enum/draw_top",
  "enum/end_turn", "enum/enemy", "enum/enemy_reset", "enum/enemy_turn_end",
  "enum/exhaust", "enum/false", "enum/frost", "enum/hand",
  "enum/hp", "enum/hp_lost", "enum/immutable_mechanics", "enum/lightning",
  "enum/living_players", "enum/manual_discard", "enum/neutral", "enum/none",
  "enum/on_queue", "enum/once_per_hit_group", "enum/ordinary", "enum/owned_noncopier_die_abilities",
  "enum/play", "enum/player", "enum/power", "enum/power_count",
  "enum/reaction", "enum/relic", "enum/requires_chance", "enum/requires_choice",
  "enum/requires_reaction", "enum/resolved", "enum/scaled", "enum/script",
  "enum/self", "enum/sequential", "enum/shared_physical_supply", "enum/skill",
  "enum/skill_played", "enum/sleeping", "enum/source", "enum/stacks",
  "enum/start_turn", "enum/starter_defend", "enum/starter_strike", "enum/status",
  "enum/strength", "enum/supply", "enum/take_available", "enum/target",
  "enum/true", "enum/wrath", "field/action", "field/action_detail",
  "field/action_kind", "field/action_number", "field/action_source", "field/actor",
  "field/actor_role", "field/acts_last", "field/additive_bonuses_before_status", "field/after",
  "field/after_selection", "field/amount", "field/amounts", "field/arguments",
  "field/auto_single", "field/before", "field/binding", "field/block",
  "field/block_after_damage", "field/block_reset", "field/blocked_gains", "field/body",
  "field/boundary", "field/branches", "field/capacity", "field/card",
  "field/card_bonuses", "field/card_play_budget_delta", "field/card_play_budget_spent", "field/card_rules",
  "field/condition", "field/contains_strike", "field/copyable", "field/copyable_by_history",
  "field/cost", "field/cost_discount", "field/count", "field/counts",
  "field/definition", "field/destination", "field/die", "field/die_moves",
  "field/draw_blocked", "field/draw_count", "field/duration", "field/effects",
  "field/end_protected", "field/end_turn", "field/end_turn_damage", "field/enemy",
  "field/enemy_traits", "field/energy", "field/entity", "field/ethereal",
  "field/event", "field/event_binding", "field/evoke", "field/exhaust_destination",
  "field/exit_energy", "field/face", "field/face_probability", "field/faces",
  "field/fallback", "field/field", "field/filter", "field/free_cost",
  "field/from", "field/gold", "field/hit_bonus", "field/hit_bonuses",
  "field/hits", "field/hp", "field/hp_lost_this_turn", "field/idle_status",
  "field/index", "field/initial", "field/input", "field/installed",
  "field/insufficient_supply", "field/intent", "field/intrinsic", "field/item",
  "field/kind", "field/left", "field/locked", "field/loop_start",
  "field/matching", "field/max_stacks", "field/maximum", "field/member",
  "field/minimum", "field/miracles", "field/orb", "field/orb_board",
  "field/orb_effects", "field/orb_modifiers", "field/orb_slots", "field/orb_supply",
  "field/orbs", "field/order_by", "field/overflow", "field/owner",
  "field/owner_role", "field/pattern", "field/phase", "field/play_condition",
  "field/playable", "field/player", "field/player_block_cap", "field/poison_pool_remaining_delta",
  "field/position", "field/power", "field/purgeable", "field/queued_reactions",
  "field/reason", "field/recoverable_from_exhaust", "field/remaining", "field/replayable",
  "field/reset_retention", "field/resolution_condition", "field/resource", "field/resource_caps",
  "field/retain", "field/retain_granted", "field/retained", "field/right",
  "field/role", "field/rules", "field/scope", "field/script",
  "field/selection", "field/setup", "field/shiv_delta", "field/shiv_overflow_count",
  "field/shivs", "field/shivs_gained", "field/sleep_until", "field/source",
  "field/source_kind", "field/stacking", "field/stacks", "field/stance",
  "field/strength", "field/tags", "field/target", "field/targets",
  "field/template", "field/timing", "field/to", "field/together",
  "field/token_consumption", "field/tokens_cleared", "field/track", "field/trigger_resolution",
  "field/trigger_usage", "field/trigger_window_stats", "field/triggers", "field/turn",
  "field/turn_bonuses", "field/turns_taken", "field/unit", "field/unknown_draws_remaining",
  "field/unplayable_destination", "field/vulnerable", "field/vulnerable_multiplier", "field/weak",
  "field/weak_penalty", "field/zero_hit_declaration_consumes_tokens", "field/zone", "field/zone_details",
  "node/add", "node/all", "node/any", "node/apply_poison",
  "node/apply_power", "node/apply_vulnerable", "node/apply_weak", "node/as",
  "node/change_stance", "node/channel_orb", "node/choose_cards", "node/choose_player",
  "node/combat_stat", "node/copy_die_relic_ability", "node/damage", "node/discard",
  "node/draw", "node/eq", "node/event_amount", "node/evoke_orb",
  "node/gain_block", "node/gain_card_from_supply", "node/gain_miracles", "node/gain_shivs",
  "node/gain_strength", "node/gt", "node/heal", "node/hits",
  "node/move_card", "node/multiply", "node/power", "node/reaction",
  "node/record", "node/repeat", "node/resource", "node/sequence",
  "quantity/block", "quantity/count", "quantity/damage", "quantity/die_face",
  "quantity/energy", "quantity/hp", "quantity/poison", "quantity/strength",
  "quantity/vulnerable", "quantity/weak", "scope/action", "scope/action_detail",
  "scope/action_source", "scope/actor", "scope/after_selection", "scope/amount",
  "scope/block_reset", "scope/body", "scope/boundary", "scope/card",
  "scope/condition", "scope/count", "scope/counts", "scope/definition",
  "scope/die", "scope/end_turn", "scope/entity", "scope/evoke",
  "scope/fallback", "scope/filter", "scope/hits", "scope/input",
  "scope/installed", "scope/intent", "scope/item", "scope/member",
  "scope/nil", "scope/orb_effects", "scope/orb_supply", "scope/owner",
  "scope/pattern", "scope/phase", "scope/play_condition", "scope/power",
  "scope/resolution_condition", "scope/resource_caps", "scope/right", "scope/rules",
  "scope/selection", "scope/setup", "scope/sleep_until", "scope/source",
  "scope/stance", "scope/target", "scope/template", "scope/track",
  "scope/zone_details",
];

// Match SpireML.Export.Graph.parameters/2. Bias precedes kernel within a
// dense layer, and board blocks follow their numerical layer order.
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

const vocabulary = playableVocabulary(categories);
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
