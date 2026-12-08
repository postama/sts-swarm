use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::Value;

/// Canonical test-only JSON schema projecting `Spire.Consequence.preview/2` (`SPEC.md` §5.2).
///
/// Mirrors `serialize_consequence/1` in `rust/crates/spire_core/tests/elixir_oracle.exs`.
#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct ConsequenceJson {
    pub scope: String,
    pub status: String,
    pub boundary: Value,
    pub phase: PhaseTransitionJson,
    pub outcome: String,
    pub actors: BTreeMap<String, ActorConsequenceJson>,
    pub targets: BTreeMap<String, TargetConsequenceJson>,
    pub poison_pool_remaining_delta: i64,
    pub stance: StanceTransitionJson,
    pub shiv_delta: i64,
    pub shivs_gained: i64,
    pub shiv_overflow_count: i64,
    pub card_play_budget_delta: i64,
    pub card_play_budget_spent: i64,
    pub known_cards_drawn_count: i64,
    pub queued_reactions: QueuedReactionBatchesJson,
    pub queued_reaction_count: usize,
    pub end_turn: Option<EndTurnConsequenceJson>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct PhaseTransitionJson {
    pub before: String,
    pub after: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct StanceTransitionJson {
    pub before: String,
    pub after: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct ActorConsequenceJson {
    pub delta: Option<ActorResourceDeltaJson>,
    pub poison_delta: i64,
    pub alive: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct ActorResourceDeltaJson {
    pub hp: i64,
    pub max_hp: i64,
    pub block: i64,
    pub energy: i64,
    pub gold: i64,
    pub strength: i64,
    pub weak: i64,
    pub vulnerable: i64,
    pub miracles: i64,
}

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct TargetConsequenceJson {
    pub effective_damage: i64,
    pub hit_count: usize,
    pub block_consumed: i64,
    pub damage_hp_lost: i64,
    pub direct_hp_lost: i64,
    pub hp_healed: i64,
    pub block_gained: i64,
    pub block_discarded_from_grants: i64,
    pub energy_spent: i64,
    pub weak_consumed: i64,
    pub vulnerable_consumed: i64,
    pub defeated: bool,
    pub tokens_cleared: BTreeMap<String, i64>,
    pub events: OrderedEventsJson,
}

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct OrderedEventsJson {
    pub ordering: String,
    pub items: Vec<Value>,
}

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct QueuedReactionBatchesJson {
    pub ordering: String,
    pub items: Vec<QueuedReactionBatchJson>,
}

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct QueuedReactionBatchJson {
    pub ordering: String,
    pub multiplicities: Vec<MultiplicityEntryJson>,
}

#[derive(Debug, Clone, PartialEq, Deserialize, Serialize)]
pub struct MultiplicityEntryJson {
    pub key: Value,
    pub count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct EndTurnConsequenceJson {
    pub reached_end_of_enemy_turn: bool,
    pub prefix_hp_delta: i64,
    pub survives_enemy_turn: Option<bool>,
    pub net_hp_loss_if_end_turn: Option<i64>,
    pub ethereal_exhausts: usize,
}
