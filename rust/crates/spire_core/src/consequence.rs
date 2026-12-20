//! Single-step deterministic `Consequence` previews matching Elixir `Spire.Consequence`
//! (`sim/lib/spire/consequence.ex`) and `Spire.ModelObservation.mechanics_with_history/2`
//! (`sim/lib/spire/model_observation.ex`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::{
    AttackRetaliation, CardBonus, CardCostSpec, CardFilter, CardPlayRule, CardPlayRuleConsume,
    CardPlayRuleCost, CardRef, Condition, DieControl, Effect, EffectTarget, EnemyRecovery,
    EnemyRegrowth, EnemySelection, HitBonus, HitTargets, HpLossCap, OrbModifier, PowerRestriction,
    Program, Quantity, QuantityExpr, Rule, RunItemEffect, Target, Trigger,
};
use crate::card_play::{history_copy_eligible_filter, CardOps};
use crate::catalog::{
    Card, EnemyDefinition, EnemyMove, EnemyPattern, Potion, Power, Relic, ResetRetention,
};
use crate::combat::CombatTransition;
use crate::resolver::{BlockedEffect, DieOps, TraceEvent};
use crate::run::{Run, RunAction, RunTransition};
use crate::state::State;
use crate::types::{
    Actor, Combat, CombatAction, CombatPhase, PendingReaction, RuntimeRule, Stance,
};

const ACTOR_BLOCK_CAP: i64 = Actor::PLAYER_BLOCK_CAP;
const POISON_CAPACITY: i64 = 30;
const SHIV_CAPACITY: i64 = 5;

/// Complete single-step combat consequence preview matching `Spire.Consequence.preview/2`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Consequence {
    pub scope: String,
    pub status: String,
    pub boundary: Value,
    pub phase: PhaseTransition,
    pub outcome: String,
    pub actors: BTreeMap<String, ActorConsequence>,
    pub targets: BTreeMap<String, TargetConsequence>,
    pub poison_pool_remaining_delta: i64,
    pub stance: StanceTransition,
    pub shiv_delta: i64,
    pub shivs_gained: i64,
    pub shiv_overflow_count: i64,
    pub card_play_budget_delta: i64,
    pub card_play_budget_spent: i64,
    pub known_cards_drawn_count: i64,
    pub queued_reactions: QueuedReactionBatches,
    pub queued_reaction_count: usize,
    pub end_turn: Option<EndTurnConsequence>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PhaseTransition {
    pub before: String,
    pub after: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StanceTransition {
    pub before: String,
    pub after: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActorConsequence {
    pub delta: Option<ActorResourceDelta>,
    pub poison_delta: i64,
    pub alive: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActorResourceDelta {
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

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TargetConsequence {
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
    pub events: OrderedEvents,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OrderedEvents {
    pub ordering: String,
    pub items: Vec<Value>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QueuedReactionBatches {
    pub ordering: String,
    pub items: Vec<QueuedReactionBatch>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QueuedReactionBatch {
    pub ordering: String,
    pub multiplicities: Vec<MultiplicityEntry>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MultiplicityEntry {
    pub key: Value,
    pub count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EndTurnConsequence {
    pub reached_end_of_enemy_turn: bool,
    pub prefix_hp_delta: i64,
    pub survives_enemy_turn: Option<bool>,
    pub net_hp_loss_if_end_turn: Option<i64>,
    pub ethereal_exhausts: usize,
}

/// Single-step run consequence preview matching `Spire.Consequence.preview(%Run{}, action)`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RunConsequence {
    pub scope: String,
    pub status: String,
    pub boundary: Value,
    pub phase: PhaseTransition,
    pub actors: BTreeMap<String, ActorConsequence>,
    pub carried_deck_size_delta: i64,
    pub relic_count_delta: i64,
    pub keys_gained: Value,
}

/// Result returned by `Consequence::preview_run`: either combat-scoped consequences for
/// `RunAction::Combat`, or run-scoped consequences for all other `RunAction` variants.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum RunOrCombatConsequence {
    Combat(Box<Consequence>),
    Run(RunConsequence),
}

impl Consequence {
    /// Previews the single-step consequences of `action` on `combat` (`Spire.Consequence.preview/2`).
    pub fn preview(combat: &Combat, action: &CombatAction) -> Result<Self, String> {
        let (consequence, _) = Self::preview_with_transition(combat, action)?;
        Ok(consequence)
    }

    /// Previews `action` and returns both the public `Consequence` and private `CombatTransition`
    /// (`Spire.Consequence.preview_with_transition/2`).
    pub fn preview_with_transition(
        combat: &Combat,
        action: &CombatAction,
    ) -> Result<(Self, CombatTransition), String> {
        let transition = combat.clone().preview_transition(action)?;
        let consequence = combat_features(combat, &transition, action)?;
        Ok((consequence, transition))
    }

    /// Extracts public `Consequence` features from an already-computed `CombatTransition`.
    pub fn from_transition(
        before: &Combat,
        transition: &CombatTransition,
        action: &CombatAction,
    ) -> Result<Self, String> {
        combat_features(before, transition, action)
    }

    /// Previews a single-step `RunAction` on a `Run` (`Spire.Consequence.preview(%Run{}, action)`).
    /// Delegates `RunAction::Combat` directly to combat feature extraction.
    #[inline(never)]
    pub fn preview_run(run: &Run, action: &RunAction) -> Result<RunOrCombatConsequence, String> {
        if let RunAction::Combat(ca) = action {
            let combat = run
                .combat
                .as_ref()
                .ok_or_else(|| "combat action requires active combat".to_owned())?;
            return Ok(RunOrCombatConsequence::Combat(Box::new(Self::preview(
                combat, ca,
            )?)));
        }
        let transition = run.clone().preview_transition(action)?;
        let (status, boundary, next) = match transition {
            RunTransition::RunResolved { run: next, .. } => {
                ("resolved".to_owned(), json!({ "kind": "resolved" }), next)
            }
            RunTransition::RunBlocked {
                run: next,
                boundary,
                ..
            } => (
                "requires_resolution".to_owned(),
                json!({ "kind": "requires_resolution", "op": boundary }),
                next,
            ),
            RunTransition::Combat { .. } => {
                return Err("unexpected combat transition for non-combat action".to_owned());
            }
        };
        let keys_gained = unordered_values(
            next.act_keys
                .iter()
                .filter(|k| !run.act_keys.contains(k))
                .map(|k| json!(k.as_str()))
                .collect(),
        );
        Ok(RunOrCombatConsequence::Run(RunConsequence {
            scope: "run".to_owned(),
            status,
            boundary,
            phase: PhaseTransition {
                before: run.phase.as_str().to_owned(),
                after: next.phase.as_str().to_owned(),
            },
            actors: actor_changes(&run.items.state, &next.items.state),
            carried_deck_size_delta: (next.items.deck.len() as i64) - (run.items.deck.len() as i64),
            relic_count_delta: (next.items.order.len() as i64) - (run.items.order.len() as i64),
            keys_gained,
        }))
    }
}

/// Top-level convenience wrapper matching `Consequence::preview`.
pub fn preview(combat: &Combat, action: &CombatAction) -> Result<Consequence, String> {
    Consequence::preview(combat, action)
}

/// Top-level convenience wrapper matching `Consequence::preview_run`.
pub fn preview_run(run: &Run, action: &RunAction) -> Result<RunOrCombatConsequence, String> {
    Consequence::preview_run(run, action)
}

/// Top-level convenience wrapper matching `Consequence::preview_with_transition`.
pub fn preview_with_transition(
    combat: &Combat,
    action: &CombatAction,
) -> Result<(Consequence, CombatTransition), String> {
    Consequence::preview_with_transition(combat, action)
}

fn combat_features(
    before: &Combat,
    transition: &CombatTransition,
    action: &CombatAction,
) -> Result<Consequence, String> {
    let (next, raw_trace) = match transition {
        CombatTransition::Resolved { combat, trace }
        | CombatTransition::RequiresChoice { combat, trace }
        | CombatTransition::RequiresRunChoice { combat, trace }
        | CombatTransition::RequiresChance { combat, trace, .. } => (combat, trace),
    };

    let trace = expand_responses(raw_trace);
    let boundary = combat_boundary(transition, next)?;
    let status = boundary
        .get("kind")
        .and_then(Value::as_str)
        .ok_or_else(|| "boundary missing kind".to_owned())?
        .to_owned();

    let old_ids: BTreeSet<u64> = before
        .state
        .reactions
        .pending
        .iter()
        .map(|r| r.id)
        .collect();
    let new_reactions: Vec<&PendingReaction> = next
        .state
        .reactions
        .pending
        .iter()
        .filter(|r| !old_ids.contains(&r.id))
        .collect();

    let history_slots = build_history_slots(&next.state.card_history);
    let mut queued_batches = Vec::new();
    let mut idx = 0;
    while idx < new_reactions.len() {
        let batch_id = new_reactions[idx].batch;
        let start = idx;
        while idx < new_reactions.len() && new_reactions[idx].batch == batch_id {
            idx += 1;
        }
        let mut projected = Vec::with_capacity(idx - start);
        for reaction in &new_reactions[start..idx] {
            projected.push(project_pending_reaction(reaction, &history_slots)?);
        }
        let multiplicities = build_multiplicities(projected)?;
        queued_batches.push(QueuedReactionBatch {
            ordering: "unordered".to_owned(),
            multiplicities,
        });
    }

    let poison_before: i64 = before.state.poison.values().sum();
    let poison_after: i64 = next.state.poison.values().sum();

    let stance_before = before
        .state
        .stances
        .get(&before.player)
        .copied()
        .ok_or_else(|| "missing before player stance".to_owned())?;
    let stance_after = next
        .state
        .stances
        .get(&next.player)
        .copied()
        .ok_or_else(|| "missing after player stance".to_owned())?;

    let shiv_before = before.state.shivs.get(&before.player).copied().unwrap_or(0);
    let shiv_after = next.state.shivs.get(&next.player).copied().unwrap_or(0);

    let shivs_gained: i64 = trace
        .iter()
        .filter(|t| t.op == "gain_shivs")
        .map(|t| t.after_count.unwrap_or(0) - t.before_count.unwrap_or(0))
        .sum();
    let shiv_overflow_count: i64 = trace
        .iter()
        .filter(|t| t.op == "gain_shivs")
        .map(|t| t.overflow.unwrap_or(0))
        .sum();

    let budget_delta =
        card_budget(&next.state, &next.player) - card_budget(&before.state, &before.player);
    let budget_spent: i64 = trace
        .iter()
        .filter(|t| t.op == "card_play_budget_spent")
        .map(|t| t.amount.unwrap_or(0))
        .sum();
    let known_cards_drawn_count: i64 = trace
        .iter()
        .filter(|t| t.op == "draw")
        .map(|t| t.drawn.unwrap_or(0) as i64)
        .sum();

    Ok(Consequence {
        scope: "combat".to_owned(),
        status,
        boundary,
        phase: PhaseTransition {
            before: phase_to_str(before.phase).to_owned(),
            after: phase_to_str(next.phase).to_owned(),
        },
        outcome: outcome_str(next).to_owned(),
        actors: actor_changes(&before.state, &next.state),
        targets: target_changes(&trace)?,
        poison_pool_remaining_delta: poison_before - poison_after,
        stance: StanceTransition {
            before: stance_to_str(stance_before).to_owned(),
            after: stance_to_str(stance_after).to_owned(),
        },
        shiv_delta: shiv_after - shiv_before,
        shivs_gained,
        shiv_overflow_count,
        card_play_budget_delta: budget_delta,
        card_play_budget_spent: budget_spent,
        known_cards_drawn_count,
        queued_reactions: QueuedReactionBatches {
            ordering: "ordered".to_owned(),
            items: queued_batches,
        },
        queued_reaction_count: new_reactions.len(),
        end_turn: end_turn_summary(action, before, next, &trace)?,
    })
}

fn expand_responses(trace: &[TraceEvent]) -> Vec<TraceEvent> {
    let mut out = Vec::new();
    for event in trace {
        out.push(event.clone());
        for cb in &event.callbacks {
            out.extend(expand_responses(&cb.effects));
        }
        for resp in &event.damage_responses {
            out.push((*resp.block).clone());
        }
    }
    out
}

fn actor_changes(before: &State, next: &State) -> BTreeMap<String, ActorConsequence> {
    next.actors
        .iter()
        .map(|(id, actor)| {
            let delta = before.actors.get(id).map(|old| ActorResourceDelta {
                hp: actor.hp - old.hp,
                max_hp: actor.max_hp - old.max_hp,
                block: actor.block - old.block,
                energy: actor.energy - old.energy,
                gold: actor.gold - old.gold,
                strength: actor.strength - old.strength,
                weak: actor.weak - old.weak,
                vulnerable: actor.vulnerable - old.vulnerable,
                miracles: actor.miracles - old.miracles,
            });
            let poison_delta = next.poison.get(id).copied().unwrap_or(0)
                - before.poison.get(id).copied().unwrap_or(0);
            (
                id.clone(),
                ActorConsequence {
                    delta,
                    poison_delta,
                    alive: actor.hp > 0,
                },
            )
        })
        .collect()
}

fn is_target_op(op: &str) -> bool {
    matches!(
        op,
        "damage"
            | "hit"
            | "gain_strength"
            | "lose_strength"
            | "apply_weak"
            | "remove_weak"
            | "apply_vulnerable"
            | "remove_vulnerable"
            | "apply_poison"
            | "gain_block"
            | "lose_block"
            | "lose_hp"
            | "heal"
            | "defeat_if_hp_at_most"
            | "gain_energy"
            | "lose_energy"
            | "spend_energy"
            | "gain_miracles"
            | "spend_miracles"
            | "gain_gold"
            | "lose_gold"
    )
}

fn target_changes(trace: &[TraceEvent]) -> Result<BTreeMap<String, TargetConsequence>, String> {
    let mut grouped: BTreeMap<String, Vec<Value>> = BTreeMap::new();
    for event in trace {
        if !is_target_op(&event.op) {
            continue;
        }
        let target = event
            .target
            .as_ref()
            .ok_or_else(|| format!("target op {} missing target", event.op))?;
        let projected = project_target_event(event)?;
        grouped.entry(target.clone()).or_default().push(projected);
    }

    let mut out = BTreeMap::new();
    for (target, events) in grouped {
        out.insert(target, summarize_target_events(events));
    }
    Ok(out)
}

fn project_target_event(event: &TraceEvent) -> Result<Value, String> {
    let mut map = Map::new();
    map.insert("op".to_owned(), json!(event.op));

    match event.op.as_str() {
        "damage" => {
            if let Some(src) = &event.source {
                map.insert("source".to_owned(), json!(src));
            }
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert(
                "block_consumed".to_owned(),
                json!(event.block_consumed.unwrap_or(0)),
            );
            map.insert("tokens_cleared".to_owned(), json!(event.tokens_cleared));
            map.insert("hp_lost".to_owned(), json!(event.hp_lost.unwrap_or(0)));
            map.insert(
                "defeated".to_owned(),
                json!(event.defeated.unwrap_or(false)),
            );
        }
        "hit" => {
            map.insert(
                "kind".to_owned(),
                json!(event.kind.as_deref().unwrap_or("ordinary")),
            );
            if let Some(src) = &event.source {
                map.insert("source".to_owned(), json!(src));
            }
            map.insert(
                "base_amount".to_owned(),
                json!(event.base_amount.unwrap_or(0)),
            );
            map.insert(
                "strength_bonus".to_owned(),
                json!(event.strength_bonus.unwrap_or(0)),
            );
            map.insert(
                "stance_bonus".to_owned(),
                json!(event.stance_bonus.unwrap_or(0)),
            );
            map.insert(
                "power_bonus".to_owned(),
                json!(event.power_bonus.unwrap_or(0)),
            );
            map.insert(
                "attacker_weak".to_owned(),
                json!(event.attacker_weak.unwrap_or(false)),
            );
            map.insert(
                "target_vulnerable".to_owned(),
                json!(event.target_vulnerable.unwrap_or(false)),
            );
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert(
                "block_consumed".to_owned(),
                json!(event.block_consumed.unwrap_or(0)),
            );
            map.insert("tokens_cleared".to_owned(), json!(event.tokens_cleared));
            map.insert("hp_lost".to_owned(), json!(event.hp_lost.unwrap_or(0)));
            map.insert(
                "defeated".to_owned(),
                json!(event.defeated.unwrap_or(false)),
            );
            if let Some(reason) = &event.reason {
                map.insert("reason".to_owned(), json!(reason));
            }
        }
        "gain_strength" | "lose_strength" | "apply_weak" | "remove_weak" | "apply_vulnerable"
        | "remove_vulnerable" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert("change".to_owned(), json!(event.change.unwrap_or(0)));
            map.insert(
                "ignored_defeated_target".to_owned(),
                json!(event.ignored_defeated_target.unwrap_or(false)),
            );
            if let Some(reason) = &event.reason {
                map.insert("reason".to_owned(), json!(reason));
            }
        }
        "apply_poison" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert("change".to_owned(), json!(event.change.unwrap_or(0)));
            map.insert(
                "ignored_defeated_target".to_owned(),
                json!(event.ignored_defeated_target.unwrap_or(false)),
            );
        }
        "gain_block" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert(
                "block_gained".to_owned(),
                json!(event.block_gained.unwrap_or(0)),
            );
            map.insert(
                "ignored_defeated_target".to_owned(),
                json!(event.ignored_defeated_target.unwrap_or(false)),
            );
        }
        "lose_block" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert(
                "block_lost".to_owned(),
                json!(event.block_lost.unwrap_or(0)),
            );
        }
        "lose_hp" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert("hp_lost".to_owned(), json!(event.hp_lost.unwrap_or(0)));
            map.insert(
                "block_consumed".to_owned(),
                json!(event.block_consumed.unwrap_or(0)),
            );
            map.insert("tokens_cleared".to_owned(), json!(event.tokens_cleared));
            map.insert(
                "defeated".to_owned(),
                json!(event.defeated.unwrap_or(false)),
            );
        }
        "heal" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert("hp_gained".to_owned(), json!(event.hp_gained.unwrap_or(0)));
        }
        "defeat_if_hp_at_most" => {
            map.insert(
                "defeated".to_owned(),
                json!(event.defeated.unwrap_or(false)),
            );
            map.insert(
                "hp_removed".to_owned(),
                json!(event.hp_removed.unwrap_or(0)),
            );
            map.insert("hp_lost".to_owned(), json!(event.hp_lost.unwrap_or(0)));
            map.insert(
                "block_consumed".to_owned(),
                json!(event.block_consumed.unwrap_or(0)),
            );
            map.insert("tokens_cleared".to_owned(), json!(event.tokens_cleared));
        }
        "gain_energy" | "lose_energy" | "spend_energy" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert(
                "energy_change".to_owned(),
                json!(event.energy_change.unwrap_or(0)),
            );
        }
        "gain_miracles" | "spend_miracles" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
            map.insert("change".to_owned(), json!(event.change.unwrap_or(0)));
        }
        "gain_gold" | "lose_gold" => {
            map.insert("amount".to_owned(), json!(event.amount.unwrap_or(0)));
        }
        other => return Err(format!("unexpected target op: {other}")),
    }

    Ok(Value::Object(map))
}

fn summarize_target_events(events: Vec<Value>) -> TargetConsequence {
    let mut effective_damage = 0i64;
    let mut hit_count = 0usize;
    let mut block_consumed = 0i64;
    let mut damage_hp_lost = 0i64;
    let mut direct_hp_lost = 0i64;
    let mut hp_healed = 0i64;
    let mut block_gained = 0i64;
    let mut capped_block_amount = 0i64;
    let mut capped_block_gained = 0i64;
    let mut energy_spent = 0i64;
    let mut weak_consumed = 0i64;
    let mut vulnerable_consumed = 0i64;
    let mut defeated = false;
    let mut tokens_cleared: BTreeMap<String, i64> = BTreeMap::new();

    for ev in &events {
        let op = ev.get("op").and_then(Value::as_str).unwrap_or("");
        let field_i64 = |k: &str| ev.get(k).and_then(Value::as_i64).unwrap_or(0);

        if matches!(op, "damage" | "hit") {
            effective_damage += field_i64("amount");
            if op == "hit" {
                hit_count += 1;
            }
            block_consumed += field_i64("block_consumed");
            damage_hp_lost += field_i64("hp_lost");
        }
        if op == "lose_hp" {
            direct_hp_lost += field_i64("hp_lost");
        }
        hp_healed += field_i64("hp_gained");
        if op == "gain_block" {
            let gained = field_i64("block_gained");
            block_gained += gained;
            let ignored = ev
                .get("ignored_defeated_target")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if !ignored {
                capped_block_amount += field_i64("amount");
                capped_block_gained += gained;
            }
        }
        if op == "spend_energy" {
            energy_spent -= field_i64("energy_change");
        }
        if op == "remove_weak" && ev.get("reason").and_then(Value::as_str) == Some("hit_group") {
            weak_consumed -= field_i64("change");
        }
        if op == "remove_vulnerable"
            && ev.get("reason").and_then(Value::as_str) == Some("hit_group")
        {
            vulnerable_consumed -= field_i64("change");
        }
        if ev.get("defeated").and_then(Value::as_bool) == Some(true) {
            defeated = true;
        }
        if let Some(cleared) = ev.get("tokens_cleared").and_then(Value::as_object) {
            for (k, v) in cleared {
                if let Some(n) = v.as_i64() {
                    *tokens_cleared.entry(k.clone()).or_insert(0) += n;
                }
            }
        }
    }

    TargetConsequence {
        effective_damage,
        hit_count,
        block_consumed,
        damage_hp_lost,
        direct_hp_lost,
        hp_healed,
        block_gained,
        block_discarded_from_grants: capped_block_amount - capped_block_gained,
        energy_spent,
        weak_consumed,
        vulnerable_consumed,
        defeated,
        tokens_cleared,
        events: OrderedEvents {
            ordering: "ordered".to_owned(),
            items: events,
        },
    }
}

fn card_budget(state: &State, owner: &str) -> i64 {
    state
        .powers
        .get(owner)
        .map(|powers| {
            powers
                .values()
                .filter(|entry| {
                    entry
                        .definition
                        .restriction
                        .as_ref()
                        .is_some_and(|r| r.op == "card_play_budget")
                })
                .map(|entry| entry.stacks)
                .sum()
        })
        .unwrap_or(0)
}

fn combat_boundary(transition: &CombatTransition, next: &Combat) -> Result<Value, String> {
    match transition {
        CombatTransition::RequiresChance {
            combat,
            blocked_effect,
            ..
        } => {
            let draw = if blocked_effect.op == "draw" {
                Some(blocked_effect)
            } else {
                blocked_effect.pending_draw.as_deref()
            };
            let remaining = draw_remaining(draw, &combat.state)?;
            let mut map = Map::new();
            map.insert("kind".to_owned(), json!("requires_chance"));
            map.insert("op".to_owned(), json!(blocked_effect.op));
            map.insert("unknown_draws_remaining".to_owned(), json!(remaining));

            if matches!(blocked_effect.op.as_str(), "roll_die" | "reroll_enemy_die") {
                let outcomes = blocked_effect
                    .outcomes
                    .clone()
                    .unwrap_or_else(DieOps::outcomes);
                map.insert(
                    "outcomes".to_owned(),
                    serde_json::to_value(outcomes).unwrap(),
                );
            } else if blocked_effect.op == "apply_poison" {
                if let Some(alloc) = &blocked_effect.allocation {
                    let targets: Vec<Value> = alloc.targets.iter().map(|t| json!(t)).collect();
                    map.insert(
                        "allocation".to_owned(),
                        json!({
                            "pool_remaining": alloc.pool_remaining,
                            "amount_per_target": alloc.amount_per_target,
                            "targets": unordered_values(targets),
                        }),
                    );
                }
            }
            Ok(Value::Object(map))
        }
        CombatTransition::RequiresChoice { combat, .. } => match &combat.state.pending_choice {
            None => Ok(json!({ "kind": "requires_choice", "op": "face_row" })),
            Some(choice) => {
                let spec_op = runtime_rule_op(&choice.spec)?;
                Ok(json!({
                    "kind": "requires_choice",
                    "op": spec_op,
                    "minimum": choice.minimum,
                    "maximum": choice.maximum,
                }))
            }
        },
        CombatTransition::RequiresRunChoice { .. } => {
            Ok(json!({ "kind": "requires_run_choice", "op": "run_item" }))
        }
        CombatTransition::Resolved { .. } => {
            let actions = if matches!(next.phase, CombatPhase::Discard | CombatPhase::DieModify)
                || !next.state.reactions.pending.is_empty()
            {
                next.legal_actions()?
            } else {
                Vec::new()
            };
            match actions.first() {
                Some(CombatAction::Reaction(_)) => {
                    Ok(json!({ "kind": "requires_reaction", "op": "reaction" }))
                }
                Some(CombatAction::Discard(_)) => Ok(json!({
                    "kind": "requires_choice",
                    "op": "discard",
                    "minimum": 1,
                    "maximum": 1,
                })),
                Some(CombatAction::DieControl { .. }) => {
                    Ok(json!({ "kind": "requires_choice", "op": "die_control" }))
                }
                _ => Ok(json!({ "kind": "resolved" })),
            }
        }
    }
}

fn draw_remaining(draw: Option<&BlockedEffect>, state: &State) -> Result<Option<i64>, String> {
    let Some(effect) = draw else {
        return Ok(None);
    };
    if effect.op != "draw" {
        return Ok(None);
    }
    let (Some(target), Some(requested)) = (effect.target.as_deref(), effect.amount) else {
        return Ok(None);
    };
    let zones = state.zones(target)?;
    let total = (zones.draw.len() + zones.discard.len()) as i64;
    Ok(Some(requested.min(total)))
}

fn end_turn_summary(
    action: &CombatAction,
    before: &Combat,
    next: &Combat,
    trace: &[TraceEvent],
) -> Result<Option<EndTurnConsequence>, String> {
    if !matches!(action, CombatAction::EndTurn) {
        return Ok(None);
    }
    let player = &before.player;
    let hp_before = before.state.actor(player)?.hp;
    let hp_after = next.state.actor(player)?.hp;
    let reset = trace.iter().find(|t| t.op == "turn_reset");
    let finished = reset.is_some() || outcome_str(next) != "ongoing";
    let hp_after_enemy_turn = match reset {
        Some(r) => {
            r.before_actor
                .as_ref()
                .ok_or_else(|| "turn_reset missing before_actor".to_owned())?
                .hp
        }
        None => hp_after,
    };
    let ethereal_exhausts = trace
        .iter()
        .filter(|t| t.op == "move_card" && t.reason.as_deref() == Some("ethereal"))
        .count();

    Ok(Some(EndTurnConsequence {
        reached_end_of_enemy_turn: finished,
        prefix_hp_delta: hp_after - hp_before,
        survives_enemy_turn: finished.then_some(hp_after_enemy_turn > 0),
        net_hp_loss_if_end_turn: finished.then_some(hp_before - hp_after_enemy_turn),
        ethereal_exhausts,
    }))
}

fn phase_to_str(phase: CombatPhase) -> &'static str {
    match phase {
        CombatPhase::Setup => "setup",
        CombatPhase::StartTurn => "start_turn",
        CombatPhase::Draw => "draw",
        CombatPhase::Roll => "roll",
        CombatPhase::DieModify => "die_modify",
        CombatPhase::DieLock => "die_lock",
        CombatPhase::IntentEffects => "intent_effects",
        CombatPhase::StartWindow => "start_window",
        CombatPhase::Facing => "facing",
        CombatPhase::ChooseFacing => "choose_facing",
        CombatPhase::Play => "play",
        CombatPhase::Discard => "discard",
        CombatPhase::EnemyReset => "enemy_reset",
        CombatPhase::EnemyNext => "enemy_next",
        CombatPhase::EnemyBody => "enemy_body",
        CombatPhase::EnemyAfter => "enemy_after",
        CombatPhase::EnemyExpiry => "enemy_expiry",
        CombatPhase::CombatEnd => "combat_end",
        CombatPhase::Won => "won",
        CombatPhase::Lost => "lost",
    }
}

fn stance_to_str(stance: Stance) -> &'static str {
    match stance {
        Stance::Neutral => "neutral",
        Stance::Calm => "calm",
        Stance::Wrath => "wrath",
    }
}

fn outcome_str(combat: &Combat) -> &'static str {
    match combat.phase {
        CombatPhase::Lost => "lost",
        CombatPhase::CombatEnd | CombatPhase::Won => "won",
        _ => "ongoing",
    }
}

fn runtime_rule_op(rule: &RuntimeRule) -> Result<&str, String> {
    match rule {
        RuntimeRule::Ast(r) => match r {
            Rule::Runtime(inner) => runtime_rule_op(inner),
            Rule::Program(p) => Ok(match p {
                Program::Sequence(_) => "sequence",
                Program::Conditional { .. } => "conditional",
                Program::EachEnemy { .. } => "each_enemy",
                Program::Repeat { .. } => "repeat",
                Program::Snapshot { .. } => "snapshot",
                Program::TransferAll { .. } => "transfer_all",
                Program::ReactionCheckpoint => "reaction_checkpoint",
                Program::Hits { .. } => "hits",
            }),
            Rule::Effect(e) => Ok(e.op.as_str()),
            Rule::Autoplay(_) => Ok("autoplay_card"),
            Rule::CardAttachment(a) => Ok(a.op.as_str()),
            Rule::CardCostGrant(g) => Ok(if g.amount.is_some() {
                "discount_card_cost"
            } else {
                "waive_card_cost"
            }),
            Rule::CardEconomy(e) => Ok(e.op.as_str()),
            Rule::CardMove(_) => Ok("move_card"),
            Rule::CardRetention(_) => Ok("retain_card"),
            Rule::CardSupply(_) => Ok("gain_card_from_supply"),
            Rule::ChooseCards(_) => Ok("choose_cards"),
            Rule::ChooseEnemy(_) => Ok("choose_enemy"),
            Rule::ChooseOption(_) => Ok("choose_option"),
            Rule::ChoosePlayer(cp) => Ok(if cp.all {
                "each_player"
            } else {
                "choose_player"
            }),
            Rule::DefeatBonus(_) => Ok("on_hit_defeat"),
            Rule::Deferred(_) => Ok("defer"),
            Rule::DieAbilityCopy(_) => Ok("copy_die_relic_ability"),
            Rule::DrawAndPlay(_) => Ok("draw_and_play"),
            Rule::DrawBranch(_) => Ok("draw_branch"),
            Rule::DrawControl(_) => Ok("set_draw_blocked"),
            Rule::EnemyEscape(_) => Ok("enemy_escape"),
            Rule::HistoryCopy(_) => Ok("copy_last_matching_history"),
            Rule::HpLossGuard(_) => Ok("guard_hp_loss"),
            Rule::Orbs(o) => Ok(o.op.as_str()),
            Rule::PotionReward(_) => Ok("offer_potions"),
            Rule::PowerChange(p) => Ok(p.op.as_str()),
            Rule::RunItemEffect(e) => Ok(e.op.as_str()),
            Rule::RunItemHandoff(_) => Ok("run_item_handoff"),
            Rule::Scry(_) => Ok("scry"),
            Rule::SelectedHits(s) => Ok(s.op.as_str()),
            Rule::Shivs(s) => Ok(s.op.as_str()),
            Rule::Shuffle(_) => Ok("shuffle_draw_pile"),
            Rule::StanceChange(_) => Ok("change_stance"),
            Rule::Summon(_) => Ok("summon_enemy"),
            Rule::TimedPower(_) => Ok("timed_power"),
            Rule::VirtualAttack(v) => Ok(v.op.as_str()),
        },
        RuntimeRule::Poison(_) => Ok("proc_poison"),
        RuntimeRule::CardCopy(c) => Ok(c.op.as_str()),
        RuntimeRule::CardHistory(_) => Ok("record_card_body_start"),
        RuntimeRule::CardReplay(_) => Ok("resume_original_card"),
        RuntimeRule::FinishScry(_) => Ok("finish_scry_discards"),
        RuntimeRule::FinishCard(_) => Ok("finish_card"),
    }
}

// ---------------------------------------------------------------------------
// Self-contained `Spire.*.mechanics` + `ModelObservation.mechanics_with_history`
// ---------------------------------------------------------------------------

fn build_history_slots(history: &[crate::types::CardHistoryEntry]) -> BTreeMap<i64, usize> {
    history
        .iter()
        .enumerate()
        .map(|(slot, entry)| (entry.id, slot))
        .collect()
}

fn project_pending_reaction(
    reaction: &PendingReaction,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    Ok(json!({
        "body": project_runtime_rule(&reaction.body, history_slots)?,
        "condition": project_condition(&reaction.condition),
    }))
}

fn canonical_json_string(value: &Value) -> String {
    serde_json::to_string(&canonicalize_value(value)).unwrap_or_default()
}

fn canonicalize_value(value: &Value) -> Value {
    match value {
        Value::Object(map) => {
            let mut sorted = Map::new();
            let mut entries: Vec<(&String, &Value)> = map.iter().collect();
            entries.sort_by(|(a, _), (b, _)| a.cmp(b));
            for (k, v) in entries {
                sorted.insert(k.clone(), canonicalize_value(v));
            }
            Value::Object(sorted)
        }
        Value::Array(items) => Value::Array(items.iter().map(canonicalize_value).collect()),
        other => other.clone(),
    }
}

fn ordered_values(items: Vec<Value>) -> Value {
    json!({
        "ordering": "ordered",
        "items": items,
    })
}

fn unordered_values(items: Vec<Value>) -> Value {
    let mut keyed: BTreeMap<String, Value> = BTreeMap::new();
    for item in items {
        let canon = canonical_json_string(&item);
        keyed.entry(canon).or_insert(item);
    }
    let sorted_items: Vec<Value> = keyed.into_values().collect();
    json!({
        "ordering": "unordered",
        "items": sorted_items,
    })
}

fn bag_values(items: Vec<Value>) -> Value {
    let mut counts: BTreeMap<String, (Value, usize)> = BTreeMap::new();
    for item in items {
        let canon = canonical_json_string(&item);
        counts
            .entry(canon)
            .and_modify(|(_, count)| *count += 1)
            .or_insert((item, 1));
    }
    let entries: Vec<Value> = counts
        .into_values()
        .map(|(key, count)| json!({ "key": key, "count": count }))
        .collect();
    json!({
        "ordering": "unordered",
        "multiplicities": entries,
    })
}

fn build_multiplicities(items: Vec<Value>) -> Result<Vec<MultiplicityEntry>, String> {
    let mut counts: BTreeMap<String, (Value, usize)> = BTreeMap::new();
    for item in items {
        let canon = canonical_json_string(&item);
        counts
            .entry(canon)
            .and_modify(|(_, count)| *count += 1)
            .or_insert((item, 1));
    }
    Ok(counts
        .into_values()
        .map(|(key, count)| MultiplicityEntry { key, count })
        .collect())
}

fn literal_q(unit: &str, value: i64) -> Value {
    json!({
        "op": "literal",
        "unit": unit,
        "value": value,
    })
}

fn project_target(t: &Target) -> Value {
    match t {
        Target::Id(id) => Value::String(id.clone()),
        Target::Binding(name) => json!({ "binding": name }),
        Target::Event(name) => json!({ "event_binding": name }),
    }
}

fn project_card_ref(c: &CardRef) -> Value {
    match c {
        CardRef::Copy(copy) => Value::String(copy.clone()),
        CardRef::Binding(name) => json!({ "binding": name }),
    }
}

fn project_card_filter(f: &CardFilter) -> Value {
    match f {
        CardFilter::Flag(flag, value) => json!({
            "op": "flag",
            "flag": flag,
            "value": value,
        }),
        CardFilter::Kind(kind) => json!({ "op": "kind", "kind": kind }),
        CardFilter::Rarity(rarity) => json!({ "op": "rarity", "rarity": rarity }),
        CardFilter::Tag(tag) => json!({ "op": "tag", "tag": tag }),
        CardFilter::All(args) => json!({
            "op": "all",
            "arguments": args.iter().map(project_card_filter).collect::<Vec<_>>(),
        }),
        CardFilter::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(project_card_filter).collect::<Vec<_>>(),
        }),
        CardFilter::Not(inner) => json!({
            "op": "not",
            "arguments": [project_card_filter(inner)],
        }),
    }
}

fn project_enemy_selection(sel: &EnemySelection) -> Value {
    match sel.scope.as_str() {
        "all_enemies" => json!({ "scope": "all_enemies" }),
        "ally_in_row" => json!({
            "scope": "ally_in_row",
            "anchor": sel.anchor.as_ref().map(project_target),
            "trait": sel.trait_name,
        }),
        _ => json!({
            "scope": sel.scope,
            "anchor": sel.anchor.as_ref().map(project_target),
        }),
    }
}

fn project_quantity(q: &Quantity) -> Value {
    let mut map = Map::new();
    map.insert("unit".to_owned(), Value::String(q.unit.clone()));
    match &q.expression {
        QuantityExpr::Literal(v) => {
            map.insert("op".to_owned(), json!("literal"));
            map.insert("value".to_owned(), json!(v));
        }
        QuantityExpr::Conditional(cond, yes, no) => {
            map.insert("op".to_owned(), json!("conditional"));
            map.insert("condition".to_owned(), project_condition(cond));
            map.insert("yes".to_owned(), project_quantity(yes));
            map.insert("no".to_owned(), project_quantity(no));
        }
        QuantityExpr::CardCount(owner, zone, filter) => {
            map.insert("op".to_owned(), json!("card_count"));
            map.insert("owner".to_owned(), project_target(owner));
            map.insert("zone".to_owned(), json!(zone));
            map.insert("filter".to_owned(), project_card_filter(filter));
        }
        QuantityExpr::Resource(actor, resource) => {
            map.insert("op".to_owned(), json!("resource"));
            map.insert("actor".to_owned(), project_target(actor));
            map.insert("resource".to_owned(), json!(resource));
        }
        QuantityExpr::CardBonus(owner, traits, fixed_zero) => {
            map.insert("op".to_owned(), json!("card_bonus"));
            map.insert("owner".to_owned(), project_target(owner));
            map.insert("traits".to_owned(), traits.clone());
            map.insert("fixed_zero".to_owned(), json!(fixed_zero));
        }
        QuantityExpr::TurnStat(actor, field) => {
            map.insert("op".to_owned(), json!("turn_stat"));
            map.insert("actor".to_owned(), project_target(actor));
            map.insert("field".to_owned(), json!(field));
        }
        QuantityExpr::CombatStat(actor, field) => {
            map.insert("op".to_owned(), json!("combat_stat"));
            map.insert("actor".to_owned(), project_target(actor));
            map.insert("field".to_owned(), json!(field));
        }
        QuantityExpr::As(input) => {
            map.insert("op".to_owned(), json!("as"));
            map.insert("input".to_owned(), project_quantity(input));
        }
        QuantityExpr::Add(left, right) => {
            map.insert("op".to_owned(), json!("add"));
            map.insert("left".to_owned(), project_quantity(left));
            map.insert("right".to_owned(), project_quantity(right));
        }
        QuantityExpr::Subtract(left, right) => {
            map.insert("op".to_owned(), json!("subtract"));
            map.insert("floor".to_owned(), literal_q(&q.unit, 0));
            map.insert("left".to_owned(), project_quantity(left));
            map.insert("right".to_owned(), project_quantity(right));
        }
        QuantityExpr::Multiply(input, count) => {
            map.insert("op".to_owned(), json!("multiply"));
            map.insert("input".to_owned(), project_quantity(input));
            map.insert("count".to_owned(), project_quantity(count));
        }
        QuantityExpr::Scale(input, factor) => {
            if let QuantityExpr::As(inner) = &input.expression {
                let inner_scale = Quantity {
                    struct_tag: Default::default(),
                    unit: inner.unit.clone(),
                    expression: QuantityExpr::Scale(inner.clone(), *factor),
                };
                map.insert("op".to_owned(), json!("as"));
                map.insert("input".to_owned(), project_quantity(&inner_scale));
            } else {
                map.insert("op".to_owned(), json!("scale"));
                map.insert("input".to_owned(), project_quantity(input));
                map.insert("factor".to_owned(), literal_q("count", *factor));
            }
        }
        QuantityExpr::EventAmount => {
            map.insert("op".to_owned(), json!("event_amount"));
        }
        QuantityExpr::Saved => {
            map.insert("op".to_owned(), json!("saved"));
        }
        QuantityExpr::SelectionCount => {
            map.insert("op".to_owned(), json!("selection_count"));
        }
        QuantityExpr::IntendedHits(actor) => {
            map.insert("op".to_owned(), json!("intended_hits"));
            map.insert("actor".to_owned(), project_target(actor));
        }
        QuantityExpr::LivingSummons(actor) => {
            map.insert("op".to_owned(), json!("living_summons"));
            map.insert("actor".to_owned(), project_target(actor));
        }
        QuantityExpr::Shared(resource) => {
            map.insert("op".to_owned(), json!("shared"));
            map.insert("resource".to_owned(), json!(resource));
        }
        QuantityExpr::PlayedCard(resource) => {
            map.insert("op".to_owned(), json!("played_card"));
            map.insert("resource".to_owned(), json!(resource));
        }
        QuantityExpr::Power(resource) => {
            map.insert("op".to_owned(), json!("power"));
            map.insert("resource".to_owned(), json!(resource));
        }
    }
    Value::Object(map)
}

fn project_condition(cond: &Condition) -> Value {
    match cond {
        Condition::CardRetentionGranted(owner, card) => json!({
            "op": "card_retention_granted",
            "owner": project_target(owner),
            "card": project_card_ref(card),
        }),
        Condition::HistoryMatch(owner, cost, card) => json!({
            "op": "history_match",
            "owner": project_target(owner),
            "cost": project_quantity(cost),
            "current_card": card.as_ref().map(project_card_ref),
            "scope": "any_player_this_turn",
            "cost_rules": "copying_player_current_cost",
        }),
        Condition::CardIn(owner, card, zone) => json!({
            "op": "card_in",
            "owner": project_target(owner),
            "card": project_card_ref(card),
            "zone": zone,
        }),
        Condition::StanceIs(owner, stance) => json!({
            "op": "stance_is",
            "owner": project_target(owner),
            "stance": stance,
        }),
        Condition::DefeatedAlly(sel) => json!({
            "op": "defeated_ally",
            "selection": project_enemy_selection(sel),
        }),
        Condition::DieRolled => json!({ "op": "die_rolled", "arguments": [] }),
        Condition::All(args) => json!({
            "op": "all",
            "arguments": args.iter().map(project_condition).collect::<Vec<_>>(),
        }),
        Condition::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(project_condition).collect::<Vec<_>>(),
        }),
        Condition::Not(inner) => json!({
            "op": "not",
            "arguments": [project_condition(inner)],
        }),
        Condition::Eq(l, r) => json!({
            "op": "eq",
            "arguments": [project_quantity(l), project_quantity(r)],
        }),
        Condition::Lt(l, r) => json!({
            "op": "lt",
            "arguments": [project_quantity(l), project_quantity(r)],
        }),
        Condition::Lte(l, r) => json!({
            "op": "lte",
            "arguments": [project_quantity(l), project_quantity(r)],
        }),
        Condition::Gt(l, r) => {
            if matches!(
                (&l.expression, &r.expression),
                (QuantityExpr::PlayedCard(res), QuantityExpr::Literal(0)) if res == "retained_last_turn"
            ) {
                json!({ "op": "played_card_retained" })
            } else {
                json!({
                    "op": "gt",
                    "arguments": [project_quantity(l), project_quantity(r)],
                })
            }
        }
        Condition::Gte(l, r) => json!({
            "op": "gte",
            "arguments": [project_quantity(l), project_quantity(r)],
        }),
    }
}

fn project_trigger(t: &Trigger, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    Ok(json!({
        "event": t.event,
        "actor": t.actor.as_ref().map(project_target),
        "actor_role": t.actor_role,
        "card": t.card.as_ref().map(project_card_ref),
        "card_filter": t.card_filter.as_ref().map(project_card_filter),
        "body": project_rule(&t.body, history_slots)?,
        "condition": project_condition(&t.condition),
        "resolution_condition": project_condition(&t.resolution_condition),
        "max_per_turn": t.max_per_turn.map(|n| literal_q("count", n)),
        "max_per_combat": t.max_per_combat.map(|n| literal_q("count", n)),
    }))
}

fn project_card_cost_spec(cost: &CardCostSpec) -> Value {
    match cost {
        CardCostSpec::Fixed(q) => project_quantity(q),
        CardCostSpec::XCost(c) => json!({
            "op": "x_cost",
            "unit": "energy",
            "waived": c.waived,
            "minimum": project_quantity(&c.minimum),
            "maximum": "available_energy_and_miracles",
            "free_play_x": literal_q("energy", 0),
            "discard_order": {
                "op": "fixed_sort_key",
                "key": literal_q("count", 11),
            }
        }),
    }
}

fn project_card(card: &Card, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    let mut intrinsic_items = Vec::new();
    for trigger in &card.intrinsic {
        let mut obj = match project_trigger(trigger, history_slots)? {
            Value::Object(m) => m,
            _ => unreachable!(),
        };
        obj.insert("timing".to_owned(), json!("queued"));
        intrinsic_items.push(Value::Object(obj));
    }
    if let Some(scry) = &card.on_scry_discard {
        intrinsic_items.push(json!({
            "event": "scry_discard",
            "timing": "inline",
            "body": project_rule(scry, history_slots)?,
        }));
    }
    if let Some(draw) = &card.on_draw {
        intrinsic_items.push(json!({
            "event": "card_drawn",
            "timing": "inline",
            "body": project_rule(draw, history_slots)?,
        }));
    }

    let tags: Vec<Value> = card.tags.iter().map(|t| json!(t)).collect();

    Ok(json!({
        "cost": project_card_cost_spec(&card.cost),
        "printed_cost": card.printed_cost.as_ref().map(project_card_cost_spec),
        "kind": card.kind,
        "body": project_rule(&card.body, history_slots)?,
        "target": card.target,
        "destination": card.destination,
        "playable": card.playable,
        "copyable": card.copyable,
        "replayable": card.replayable,
        "copyable_by_history": card.copyable_by_history,
        "unplayable_destination": card.unplayable_destination,
        "play_condition": project_condition(&card.play_condition),
        "retain": card.retain,
        "ethereal": card.ethereal,
        "exhaust_destination": card.exhaust_destination,
        "intrinsic": bag_values(intrinsic_items),
        "rarity": card.rarity,
        "character": card.character,
        "tags": unordered_values(tags),
        "contains_strike": card.contains_strike,
        "recoverable_from_exhaust": card.recoverable_from_exhaust,
        "purgeable": card.purgeable,
        "on_master_deck_remove": card.on_master_deck_remove.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
        "upgrade": card.upgrade.as_ref().map(|c| project_card(c, history_slots)).transpose()?,
    }))
}

fn project_reset_retention(r: &ResetRetention) -> Value {
    let (resource, amount) = match r {
        ResetRetention::Resource(res) => (
            res.as_str(),
            Quantity {
                struct_tag: Default::default(),
                unit: res.clone(),
                expression: QuantityExpr::Resource(Target::Binding("self".to_owned()), res.clone()),
            },
        ),
        ResetRetention::Quantity(q) => (q.unit.as_str(), q.clone()),
    };
    json!({
        "at": "turn_reset",
        "resource": resource,
        "amount": project_quantity(&amount),
    })
}

fn project_card_play_rule(r: &CardPlayRule) -> Value {
    let cost = match &r.cost {
        CardPlayRuleCost::Keyword(k) => json!(k),
        CardPlayRuleCost::Quantity(q) => project_quantity(q),
    };
    let consume = match &r.consume {
        CardPlayRuleConsume::Keyword(k) => json!(k),
        CardPlayRuleConsume::Count(n) => literal_q("count", *n),
    };
    json!({
        "filter": project_card_filter(&r.filter),
        "cost": cost,
        "destination": r.destination,
        "consume": consume,
        "copies": literal_q("count", r.copies),
        "consume_at": "card_start",
    })
}

fn project_card_bonus(b: &CardBonus) -> Value {
    json!({
        "filter": project_card_filter(&b.filter),
        "amount": project_quantity(&b.amount),
        "cost_requirement": b.cost_requirement,
    })
}

fn project_hit_bonus(b: &HitBonus) -> Value {
    let mut map = Map::new();
    map.insert("op".to_owned(), json!("hit_bonus"));
    map.insert("applies_to".to_owned(), json!(b.applies_to));
    map.insert("condition".to_owned(), project_condition(&b.condition));
    map.insert("amount".to_owned(), project_quantity(&b.amount));
    if b.binding != "owner" {
        map.insert("binding".to_owned(), json!(b.binding));
    }
    Value::Object(map)
}

fn project_orb_modifier(m: &OrbModifier) -> Value {
    json!({
        "orb": m.orb,
        "timing": m.timing,
        "op": m.op,
        "amount": m.amount.as_ref().map(project_quantity),
    })
}

fn project_hp_loss_cap(cap: &HpLossCap) -> Value {
    json!({
        "op": "hp_loss_cap",
        "limit": project_quantity(&cap.limit),
        "scope": "until_next_turn",
        "accounts_for": "hp_lost_this_turn",
        "reapplication": "tighten_remaining",
        "protects": ["damage", "direct_hp_loss"],
    })
}

fn project_attack_retaliation(ret: &AttackRetaliation) -> Value {
    json!({
        "damage": project_quantity(&ret.damage),
        "timing": "attack_played",
        "scope": "targeted_once",
        "requires_ongoing_combat": true,
    })
}

fn project_enemy_recovery(rec: &EnemyRecovery) -> Value {
    let clear: Vec<Value> = rec.clear.iter().map(|s| json!(s)).collect();
    json!({
        "heal": project_quantity(&rec.heal),
        "next_index": rec.next_index,
        "strength": rec.strength.as_ref().map(project_quantity),
        "clear": unordered_values(clear),
    })
}

fn project_enemy_regrowth(reg: &EnemyRegrowth) -> Value {
    json!({
        "hp": project_quantity(&reg.hp),
        "condition": "living_same_group",
        "timing": "round_start",
    })
}

fn project_power_restriction(r: &PowerRestriction) -> Value {
    if r.op == "block_card_play" {
        json!({ "op": "block_card_play" })
    } else {
        let exempt: Vec<Value> = r.exempt_tags.iter().map(|t| json!(t)).collect();
        json!({
            "op": "card_play_budget",
            "resource": "card_plays_remaining",
            "spend": literal_q("count", r.spend),
            "minimum_to_play": literal_q("count", r.minimum_to_play),
            "consume_at": "card_start",
            "exempt_tags": unordered_values(exempt),
            "persists_at_zero": true,
        })
    }
}

fn project_power(p: &Power, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    let mut map = Map::new();
    let triggers = p
        .triggers
        .iter()
        .map(|t| project_trigger(t, history_slots))
        .collect::<Result<Vec<_>, _>>()?;
    map.insert("triggers".to_owned(), bag_values(triggers));
    map.insert(
        "active".to_owned(),
        match &p.active {
            Some(t) => project_trigger(t, history_slots)?,
            None => Value::Null,
        },
    );
    map.insert(
        "hp_loss_cap".to_owned(),
        match &p.hp_loss_cap {
            Some(cap) => project_hp_loss_cap(cap),
            None => Value::Null,
        },
    );
    map.insert(
        "turn_bonuses".to_owned(),
        bag_values(p.turn_bonuses.iter().map(project_quantity).collect()),
    );
    map.insert(
        "blocked_gains".to_owned(),
        unordered_values(p.blocked_gains.iter().map(|g| json!(g)).collect()),
    );
    map.insert(
        "reset_retention".to_owned(),
        bag_values(
            p.reset_retention
                .iter()
                .map(project_reset_retention)
                .collect(),
        ),
    );
    map.insert(
        "card_rules".to_owned(),
        ordered_values(p.card_rules.iter().map(project_card_play_rule).collect()),
    );
    map.insert(
        "card_bonuses".to_owned(),
        bag_values(p.card_bonuses.iter().map(project_card_bonus).collect()),
    );
    map.insert(
        "hit_bonuses".to_owned(),
        bag_values(p.hit_bonuses.iter().map(project_hit_bonus).collect()),
    );
    map.insert(
        "orb_modifiers".to_owned(),
        bag_values(p.orb_modifiers.iter().map(project_orb_modifier).collect()),
    );
    map.insert(
        "card_block_bonus".to_owned(),
        match &p.card_block_bonus {
            Some(q) => project_quantity(q),
            None => Value::Null,
        },
    );
    map.insert("stacking".to_owned(), json!(p.stacking));
    map.insert("trigger_resolution".to_owned(), json!(p.trigger_resolution));
    map.insert("duration".to_owned(), json!(p.duration));
    map.insert(
        "restriction".to_owned(),
        match &p.restriction {
            Some(r) => project_power_restriction(r),
            None => Value::Null,
        },
    );
    map.insert(
        "max_stacks".to_owned(),
        match p.max_stacks {
            Some(n) => literal_q("count", n),
            None => Value::Null,
        },
    );

    if p.skip_end_turn_discard {
        map.insert("skip_end_turn_discard".to_owned(), json!(true));
    }
    if let Some(q) = &p.hp_floor {
        map.insert("hp_floor".to_owned(), project_quantity(q));
    }
    if let Some(rec) = &p.enemy_recovery {
        map.insert("enemy_recovery".to_owned(), project_enemy_recovery(rec));
    }
    if let Some(reg) = &p.regrowth {
        map.insert("regrowth".to_owned(), project_enemy_regrowth(reg));
    }
    if let Some(q) = &p.escape_gold_cost {
        map.insert("escape_gold_cost".to_owned(), project_quantity(q));
    }
    if let Some(ret) = &p.attack_retaliation {
        map.insert(
            "attack_retaliation".to_owned(),
            project_attack_retaliation(ret),
        );
    }
    if let Some(fr) = &p.facing_role {
        map.insert("facing_role".to_owned(), json!(fr));
    }
    if let Some(exp) = &p.expiry {
        map.insert("expiry".to_owned(), project_rule(exp, history_slots)?);
    }
    if !p.death_arrival.is_empty() {
        let items = p
            .death_arrival
            .iter()
            .map(|r| project_rule(r, history_slots))
            .collect::<Result<Vec<_>, _>>()?;
        map.insert("death_arrival".to_owned(), ordered_values(items));
    }
    if let Some(q) = &p.incoming_hit_cap {
        map.insert("incoming_hit_cap".to_owned(), project_quantity(q));
    }
    if let Some(q) = &p.outgoing_damage_cap {
        map.insert("outgoing_damage_cap".to_owned(), project_quantity(q));
    }
    if let Some(q) = &p.incoming_hit_bonus {
        map.insert("incoming_hit_bonus".to_owned(), project_quantity(q));
    }
    if let Some(q) = &p.block_after_damage {
        map.insert("block_after_damage".to_owned(), project_quantity(q));
    }
    if let Some(q) = &p.lethal_revival {
        map.insert("lethal_revival".to_owned(), project_quantity(q));
    }

    Ok(Value::Object(map))
}

#[allow(dead_code)]
fn project_die_control(c: &DieControl) -> Value {
    json!({
        "mode": c.mode,
        "delta": literal_q("die_step", c.delta),
        "max_uses": literal_q("count", c.max_uses),
        "condition": project_condition(&c.condition),
    })
}

#[allow(dead_code)]
fn project_potion(p: &Potion, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    Ok(json!({
        "body": p.body.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
        "outside_combat": p.outside_combat,
        "price": p.price.as_ref().map(project_quantity),
        "lethal_revival": p.lethal_revival.as_ref().map(project_quantity),
        "die_control": p.die_control.as_ref().map(project_die_control),
    }))
}

#[allow(dead_code)]
fn project_relic(r: &Relic, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    let hooks = r
        .run_hooks
        .iter()
        .map(|h| {
            let effects = h
                .effects
                .iter()
                .map(|e| project_rule(e, history_slots))
                .collect::<Result<Vec<_>, _>>()?;
            Ok::<_, String>(json!({
                "event": h.event,
                "effects": ordered_values(effects),
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;

    let stored_resource = match r.stored_resource.as_deref() {
        None => Value::Null,
        Some("miracles") => json!({
            "capacity": literal_q("count", Actor::MIRACLE_CAP),
            "use": {
                "tokens_spent": literal_q("count", 1),
                "energy_gained": literal_q("energy", 1),
            },
            "ordinary_energy_cap": literal_q("energy", Actor::ENERGY_CAP),
            "direct_card_payment": "energy_first_then_miracles",
            "token_lifetime": "combat",
        }),
        Some("shivs") => json!({
            "resource": "shivs",
            "capacity": literal_q("count", SHIV_CAPACITY),
        }),
        Some(other) => return Err(format!("unknown stored_resource: {other}")),
    };

    Ok(json!({
        "abilities": project_power(&r.abilities, history_slots)?,
        "run_hooks": ordered_values(hooks),
        "price": r.price.as_ref().map(project_quantity),
        "charges": r.charges.as_ref().map(project_quantity),
        "consume_on": r.consume_on,
        "payment": r.payment,
        "inventory_marker": r.inventory_marker,
        "orb_board": r.orb_board,
        "stored_resource": stored_resource,
        "die_control": r.die_control.as_ref().map(project_die_control),
    }))
}

fn project_enemy_move(
    m: &EnemyMove,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    let faces: Vec<bool> = (1..=6).map(|face| m.faces.contains(&face)).collect();
    let branches = m
        .branches
        .iter()
        .map(|b| {
            json!({
                "condition": project_condition(&b.items.0),
                "next_index": b.items.1,
            })
        })
        .collect::<Vec<_>>();

    Ok(json!({
        "body": project_rule(&m.body, history_slots)?,
        "faces": faces,
        "face_probability": {
            "favorable": m.faces.len(),
            "total": 6,
        },
        "intent": project_rule(&m.intent, history_slots)?,
        "facing": m.facing.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
        "sleep_until": m.sleep_until.as_ref().map(project_condition),
        "next_index": m.next_index,
        "acts_last": m.acts_last,
        "branches": ordered_values(branches),
    }))
}

fn project_enemy_pattern(
    p: &EnemyPattern,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    let script = p
        .script
        .iter()
        .map(|m| project_enemy_move(m, history_slots))
        .collect::<Result<Vec<_>, _>>()?;
    let die_moves = p
        .die_moves
        .iter()
        .map(|m| project_enemy_move(m, history_slots))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "script": ordered_values(script),
        "die_moves": ordered_values(die_moves),
        "loop_start": p.loop_start,
        "setup": project_rule(&p.setup, history_slots)?,
    }))
}

fn project_enemy_definition(
    def: &EnemyDefinition,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    let traits: Vec<Value> = def.traits.iter().map(|t| json!(t)).collect();
    Ok(json!({
        "starting_hp": literal_q("hp", def.hp),
        "traits": unordered_values(traits),
        "pattern": project_enemy_pattern(&def.pattern, history_slots)?,
    }))
}

fn project_run_item_effect(e: &RunItemEffect) -> Value {
    json!({
        "op": e.op,
        "amount": e.amount.as_ref().map(project_quantity),
        "filter": e.filter.as_ref().map(project_card_filter),
        "minimum": literal_q("count", e.minimum),
    })
}

fn project_rule(rule: &Rule, history_slots: &BTreeMap<i64, usize>) -> Result<Value, String> {
    match rule {
        Rule::Runtime(r) => project_runtime_rule(r, history_slots),
        Rule::Program(p) => match p {
            Program::Sequence(rules) => {
                let items = rules
                    .iter()
                    .map(|r| project_rule(r, history_slots))
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(json!({
                    "op": "sequence",
                    "effects": ordered_values(items),
                }))
            }
            Program::Conditional { condition, yes, no } => Ok(json!({
                "op": "conditional",
                "condition": project_condition(condition),
                "yes": project_rule(yes, history_slots)?,
                "no": project_rule(no, history_slots)?,
            })),
            Program::EachEnemy { selection, body } => Ok(json!({
                "op": "each_enemy",
                "selection": project_enemy_selection(selection),
                "body": project_rule(body, history_slots)?,
                "order": "actor_id",
                "candidates": "living_on_entry",
                "skip_defeated": true,
            })),
            Program::Repeat { count, body } => Ok(json!({
                "op": "repeat",
                "count": project_quantity(count),
                "body": project_rule(body, history_slots)?,
            })),
            Program::Snapshot { quantity, body } => Ok(json!({
                "op": "snapshot",
                "quantity": project_quantity(quantity),
                "body": project_rule(body, history_slots)?,
            })),
            Program::TransferAll {
                owner,
                from,
                to,
                reason,
                filter,
                order_by,
            } => Ok(json!({
                "op": "transfer_all",
                "order_by": order_by,
                "owner": project_target(owner),
                "from": from,
                "to": to,
                "reason": reason,
                "timing": "simultaneous",
                "filter": project_card_filter(filter),
            })),
            Program::ReactionCheckpoint => Ok(json!({
                "op": "reaction_checkpoint",
                "wait_for": "all_pending_reactions",
            })),
            Program::Hits {
                source,
                targets,
                amounts,
                count,
                kind,
            } => Ok(json!({
                "op": "hits",
                "kind": kind,
                "source": project_target(source),
                "targets": match targets {
                    HitTargets::Selection(sel) => project_enemy_selection(sel),
                    HitTargets::Targets(ts) => Value::Array(ts.iter().map(project_target).collect()),
                },
                "amounts": amounts.iter().map(project_quantity).collect::<Vec<_>>(),
                "count": project_quantity(count),
            })),
        },
        Rule::Effect(e) => Ok(project_effect(e)),
        Rule::Orbs(o) => Ok(json!({
            "op": o.op,
            "owner": project_target(&o.owner),
            "orb": o.orb_type,
            "count": project_quantity(&o.count),
        })),
        Rule::CardEconomy(e) => Ok(json!({
            "op": e.op,
            "owner": project_target(&e.owner),
            "cost": e.cost.as_ref().map(project_quantity),
            "card": e.card.as_ref().map(project_card_ref),
            "body": e.body.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
            "otherwise": e.otherwise.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
        })),
        Rule::HpLossGuard(g) => Ok(json!({
            "op": "guard_hp_loss",
            "owner": project_target(&g.owner),
            "card": project_card_ref(&g.card),
            "count": project_quantity(&g.count),
            "scope": "any_hp_loss",
            "on_depletion": "exhaust_source",
        })),
        Rule::StanceChange(s) => {
            let (hit_b, exit_e, end_d) = match s.stance.as_str() {
                "neutral" => (0, 0, 0),
                "calm" => (0, 2, 0),
                "wrath" => (1, 0, 1),
                other => return Err(format!("unknown stance: {other}")),
            };
            Ok(json!({
                "op": "change_stance",
                "owner": project_target(&s.owner),
                "stance": {
                    "stance": s.stance,
                    "hit_bonus": literal_q("damage", hit_b),
                    "exit_energy": literal_q("energy", exit_e),
                    "end_turn_damage": literal_q("damage", end_d),
                }
            }))
        }
        Rule::Deferred(d) => Ok(json!({
            "op": "defer",
            "lifetime": "once",
            "trigger": project_trigger(&d.trigger, history_slots)?,
        })),
        Rule::SelectedHits(s) => {
            let mut map = Map::new();
            map.insert("op".to_owned(), json!(s.op));
            map.insert("source".to_owned(), project_target(&s.source));
            map.insert(
                "target".to_owned(),
                s.target.as_ref().map(project_target).unwrap_or(Value::Null),
            );
            map.insert(
                "amounts".to_owned(),
                Value::Array(s.amounts.iter().map(project_quantity).collect()),
            );
            map.insert(
                "modifiers".to_owned(),
                match &s.modifiers {
                    None => Value::Null,
                    Some(m) => json!({
                        "strength": literal_q("strength", m.strength),
                        "weak": m.weak,
                        "stance_bonus": literal_q("damage", m.stance_bonus),
                        "power_bonus": literal_q("damage", m.power_bonus),
                    }),
                },
            );
            map.insert("vulnerability".to_owned(), json!(s.vulnerability));
            map.insert("cleanup".to_owned(), json!("once_per_attack"));
            if !s.damage_totals.is_empty() {
                let mut totals = Map::new();
                for (k, v) in &s.damage_totals {
                    totals.insert(k.clone(), literal_q("hp", *v));
                }
                map.insert("damage_totals".to_owned(), Value::Object(totals));
            }
            Ok(Value::Object(map))
        }
        Rule::DefeatBonus(d) => Ok(json!({
            "op": "on_hit_defeat",
            "hit": project_rule(&d.hit, history_slots)?,
            "bonus": project_rule(&d.bonus, history_slots)?,
            "eligibility": project_condition(&d.condition),
            "eligibility_timing": "before_hit",
            "reward_timing": "same_hit",
        })),
        Rule::RunItemEffect(e) => Ok(project_run_item_effect(e)),
        Rule::RunItemHandoff(h) => Ok(json!({
            "op": "run_item_handoff",
            "owner": project_target(&h.owner),
            "effect": project_run_item_effect(&h.effect),
        })),
        Rule::PotionReward(p) => Ok(json!({
            "op": "offer_potions",
            "owner": project_target(&p.owner),
            "count": project_quantity(&p.count),
            "from": "hidden_potion_deck",
        })),
        Rule::DieAbilityCopy(d) => Ok(json!({
            "op": "copy_die_relic_ability",
            "owner": project_target(&d.owner),
            "faces": d.faces.iter().map(|f| literal_q("die_face", *f)).collect::<Vec<_>>(),
            "fallback": project_rule(&d.fallback, history_slots)?,
            "scope": "owned_noncopier_die_abilities",
        })),
        Rule::DrawAndPlay(d) => Ok(json!({
            "op": "draw_and_play",
            "owner": project_target(&d.owner),
            "count": project_quantity(&d.count),
            "drawn": d.drawn,
            "timing": "choose_each_after_previous_play",
            "energy": literal_q("energy", 0),
        })),
        Rule::DrawBranch(d) => Ok(json!({
            "op": "draw_branch",
            "owner": project_target(&d.owner),
            "count": literal_q("count", 1),
            "filter": project_card_filter(&d.filter),
            "matched": project_rule(&d.matched, history_slots)?,
            "unmatched": project_rule(&d.unmatched, history_slots)?,
            "examines": "actually_drawn_card",
            "matched_card_binding": "drawn",
            "timing": "after_mandatory_draw_callback",
        })),
        Rule::TimedPower(t) => Ok(json!({
            "op": "timed_power",
            "owner": project_target(&t.owner),
            "power": project_power(&t.power, history_slots)?,
            "remaining": project_quantity(&t.remaining),
            "unit": "rounds",
            "activation": t.activation,
            "expiry": t.expiry.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
            "instances": "independent",
            "tick": "chosen_ability_resolution",
        })),
        Rule::VirtualAttack(v) => {
            if v.op == "finish_virtual_attack" {
                Ok(json!({
                    "op": "finish_virtual_attack",
                    "owner": project_target(&v.owner),
                }))
            } else {
                Ok(json!({
                    "op": "virtual_attack",
                    "owner": project_target(&v.owner),
                    "body": project_rule(&v.body, history_slots)?,
                    "history": v.history.as_ref().map(|c| project_card(c, history_slots)).transpose()?,
                    "attack_plays": literal_q("count", 1),
                    "card_plays": literal_q("count", 0),
                    "spends_card_budget": false,
                }))
            }
        }
        Rule::Shivs(s) => project_shivs(s, history_slots),
        Rule::CardAttachment(a) => {
            if a.op == "release_card_attachment" {
                Ok(json!({
                    "op": "release_card_attachment",
                    "owner": project_target(&a.owner),
                    "card": project_card_ref(&a.card),
                    "destination": "discard",
                }))
            } else {
                Ok(json!({
                    "op": "attach_card",
                    "owner": project_target(&a.owner),
                    "card": project_card_ref(&a.card),
                    "target": a.target.as_ref().map(project_target),
                    "power": a.power.as_ref().map(|p| project_power(p, history_slots)).transpose()?,
                    "damage": a.damage.as_ref().map(project_quantity),
                    "uniqueness": "combat_per_definition",
                    "copy_marker": "physical_source",
                    "terminal_cleanup": "discard_without_damage",
                }))
            }
        }
        Rule::CardSupply(s) => {
            let shared_face = s.template.kind == "status"
                && !s.template.ethereal
                && s.template.tags.iter().any(|t| t == "board_game_status");
            Ok(json!({
                "op": "gain_card_from_supply",
                "owner": project_target(&s.owner),
                "template": project_card(&s.template, history_slots)?,
                "count": project_quantity(&s.count),
                "source": "shared_physical_supply",
                "destination": s.destination,
                "matching": if shared_face { "status_face_or_mechanics" } else { "immutable_mechanics" },
                "insufficient_supply": "take_available",
            }))
        }
        Rule::EnemyEscape(e) => Ok(json!({
            "op": "enemy_escape",
            "owner": project_target(&e.owner),
            "row_player": project_target(&e.row_player),
            "defeat": false,
        })),
        Rule::Summon(s) => {
            let roster_items = if s.hidden_roster {
                Vec::new()
            } else {
                s.roster
                    .iter()
                    .map(|d| project_enemy_definition(d, history_slots))
                    .collect::<Result<Vec<_>, _>>()?
            };
            let selection = if s.pool.is_some() {
                "draw_without_replacement"
            } else {
                "ordered"
            };
            let roster = if selection == "ordered" {
                ordered_values(roster_items)
            } else {
                bag_values(roster_items)
            };
            Ok(json!({
                "op": "summon_enemy",
                "owner": project_target(&s.owner),
                "roster": roster,
                "hidden_roster": s.hidden_roster,
                "inherit_boss": s.inherit_boss,
                "on_arrival": s.on_arrival.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
                "count": project_quantity(&s.count),
                "limit": s.limit.map(|l| literal_q("count", l)),
                "placement": s.placement,
                "selection": selection,
            }))
        }
        Rule::HistoryCopy(h) => {
            let elig = history_copy_eligible_filter();
            Ok(json!({
                "op": "copy_last_matching_history",
                "owner": project_target(&h.owner),
                "cost": project_quantity(&h.cost),
                "target": h.target.as_ref().map(project_target),
                "scope": "any_player_this_turn",
                "cost_rules": "copying_player_current_cost",
                "eligibility": project_card_filter(&elig),
            }))
        }
        Rule::Autoplay(a) => Ok(json!({
            "op": "autoplay_card",
            "owner": project_target(&a.owner),
            "card": project_card_ref(&a.card),
            "from": a.from,
            "target": a.target.as_ref().map(project_target),
            "body": a.body.as_ref().map(|r| project_rule(r, history_slots)).transpose()?,
            "energy_cost": "free",
            "cleanup": a.cleanup,
            "copies": literal_q("count", a.copies),
            "on_skip": a.on_skip,
        })),
        Rule::Scry(s) => Ok(json!({
            "op": "scry",
            "owner": project_target(&s.owner),
            "count": project_quantity(&s.count),
            "reshuffle": false,
            "remainder_order": "preserve",
            "discard_limit": "any_revealed",
        })),
        Rule::CardCostGrant(g) => {
            let mut map = Map::new();
            map.insert(
                "op".to_owned(),
                json!(if g.amount.is_some() {
                    "discount_card_cost"
                } else {
                    "waive_card_cost"
                }),
            );
            map.insert("owner".to_owned(), project_target(&g.owner));
            map.insert("scope".to_owned(), json!(g.scope));
            map.insert(
                "card".to_owned(),
                g.card.as_ref().map(project_card_ref).unwrap_or(Value::Null),
            );
            map.insert("expires".to_owned(), json!("leaving_hand_or_end_turn"));
            if let Some(amt) = &g.amount {
                map.insert("amount".to_owned(), project_quantity(amt));
                map.insert("applies_to".to_owned(), json!("fixed_costs"));
            }
            Ok(Value::Object(map))
        }
        Rule::CardRetention(r) => Ok(json!({
            "op": "retain_card",
            "owner": project_target(&r.owner),
            "card": project_card_ref(&r.card),
            "expires": "end_turn_discard",
        })),
        Rule::DrawControl(d) => Ok(json!({
            "op": "set_draw_blocked",
            "owner": project_target(&d.owner),
            "blocked": d.blocked,
            "expires": "next_turn_reset",
        })),
        Rule::CardMove(m) => Ok(json!({
            "op": "move_card",
            "owner": project_target(&m.owner),
            "card": project_card_ref(&m.card),
            "from": m.from,
            "to": m.to,
            "reason": m.reason,
        })),
        Rule::PowerChange(p) => Ok(json!({
            "op": p.op,
            "owner": project_target(&p.owner),
            "power": project_power(&p.power, history_slots)?,
            "amount": project_quantity(&p.amount),
        })),
        Rule::Shuffle(s) => Ok(json!({
            "op": "shuffle_draw_pile",
            "owner": project_target(&s.owner),
            "preserve_known_contents": true,
            "reveal_order": false,
        })),
        Rule::ChooseCards(c) => {
            let timing = if matches!(c.maximum.expression, QuantityExpr::Literal(1)) {
                "sequential"
            } else {
                c.timing.as_str()
            };
            let after_selection = match &c.after_selection {
                Some(r) => project_rule(r, history_slots)?,
                None => project_rule(&Rule::empty_sequence(), history_slots)?,
            };
            Ok(json!({
                "op": "choose_cards",
                "owner": project_target(&c.owner),
                "zone": c.zone,
                "minimum": project_quantity(&c.minimum),
                "maximum": project_quantity(&c.maximum),
                "body": project_rule(&c.body, history_slots)?,
                "filter": project_card_filter(&c.filter),
                "condition": project_condition(&c.condition),
                "timing": timing,
                "order_by": c.order_by,
                "after_selection": after_selection,
            }))
        }
        Rule::ChooseOption(c) => {
            let options = c
                .options
                .iter()
                .map(|r| project_rule(r, history_slots))
                .collect::<Result<Vec<_>, _>>()?;
            Ok(json!({
                "op": "choose_option",
                "owner": project_target(&c.owner),
                "options": options,
            }))
        }
        Rule::ChoosePlayer(c) => Ok(json!({
            "op": if c.all { "each_player" } else { "choose_player" },
            "owner": project_target(&c.owner),
            "body": project_rule(&c.body, history_slots)?,
            "scope": "living_players",
            "auto_single": c.auto_single,
        })),
        Rule::ChooseEnemy(c) => Ok(json!({
            "op": "choose_enemy",
            "owner": project_target(&c.owner),
            "scope": c.scope,
            "exclude": c.exclude.iter().map(project_target).collect::<Vec<_>>(),
            "optional": c.optional,
            "if_none": project_rule(&c.if_none, history_slots)?,
            "body": project_rule(&c.body, history_slots)?,
        })),
    }
}

fn project_effect(e: &Effect) -> Value {
    let mut map = Map::new();
    map.insert("op".to_owned(), json!(e.op));
    let is_sel = matches!(e.target, EffectTarget::Selection(_));
    map.insert(
        "target".to_owned(),
        match &e.target {
            EffectTarget::Selection(sel) => project_enemy_selection(sel),
            EffectTarget::Target(t) => project_target(t),
        },
    );
    map.insert("amount".to_owned(), project_quantity(&e.amount));
    if let Some(src) = &e.source {
        map.insert("source".to_owned(), project_target(src));
    } else if e.op == "reroll_enemy_die" {
        map.insert("scope".to_owned(), json!("enemy_intents"));
        map.insert("retriggers_lock".to_owned(), json!(false));
    } else if e.op == "apply_poison" && is_sel {
        map.insert("scarce_allocation".to_owned(), json!("random_target_order"));
    }
    Value::Object(map)
}

fn project_shivs(
    s: &crate::ast::Shivs,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    match s.op.as_str() {
        "gain_shivs" | "shiv_overflow" => Ok(json!({
            "op": s.op,
            "owner": project_target(&s.owner),
            "count": s.count.as_ref().map(project_quantity),
            "capacity": literal_q("count", SHIV_CAPACITY),
            "overflow": "attack_or_skip",
        })),
        "use_shiv" | "use_excess_shiv" => {
            let target = s
                .target
                .as_ref()
                .ok_or_else(|| "use_shiv missing target".to_owned())?;
            let bonus = s
                .bonus_damage
                .clone()
                .unwrap_or_else(|| Quantity::literal("damage", 0));
            let dmg = Quantity {
                struct_tag: Default::default(),
                unit: "damage".to_owned(),
                expression: QuantityExpr::Add(
                    Box::new(Quantity::literal("damage", 1)),
                    Box::new(bonus.clone()),
                ),
            };
            let attack = json!({
                "op": "virtual_attack",
                "owner": project_target(&s.owner),
                "body": {
                    "op": "hits",
                    "kind": "shiv_token",
                    "source": project_target(&s.owner),
                    "targets": [project_target(target)],
                    "amounts": [project_quantity(&dmg)],
                    "count": literal_q("count", 1),
                },
                "history": Value::Null,
                "attack_plays": literal_q("count", 1),
                "card_plays": literal_q("count", 0),
                "spends_card_budget": false,
            });
            let surrogate = crate::subsystems::ShivsOps::surrogate("@shiv-token", dmg);
            let template = project_card(&surrogate, history_slots)?;
            Ok(json!({
                "op": s.op,
                "owner": project_target(&s.owner),
                "target": project_target(target),
                "bonus_damage": project_quantity(&bonus),
                "attack": attack,
                "history": {
                    "template": template,
                    "additional_snapshot_scope": "token_specific_hit_bonuses",
                    "source": "nonphysical",
                    "timing": "before_attack",
                },
                "tokens_spent": literal_q("count", if s.op == "use_shiv" { 1 } else { 0 }),
            }))
        }
        other => Err(format!("unknown Shivs op: {other}")),
    }
}

fn project_runtime_rule(
    rule: &RuntimeRule,
    history_slots: &BTreeMap<i64, usize>,
) -> Result<Value, String> {
    match rule {
        RuntimeRule::Ast(r) => project_rule(r, history_slots),
        RuntimeRule::Poison(_) => Ok(json!({
            "op": "proc_poison",
            "resource": "poison",
            "hp_per_token": literal_q("hp", 1),
            "consumes_tokens": false,
            "ignores_block": true,
            "targets": "all_poisoned_enemies",
        })),
        RuntimeRule::CardCopy(c) => match c.op.as_str() {
            "finish_card_copy" => Ok(json!({
                "op": "finish_card_copy",
                "owner": project_target(&c.owner),
                "copy": c.copy.as_ref().map(project_card_ref),
                "kind": c.kind,
            })),
            "play_history_card_copy" => {
                let history_slot = c.history.and_then(|id| history_slots.get(&id).copied());
                Ok(json!({
                    "op": "play_history_card_copy",
                    "owner": project_target(&c.owner),
                    "history_slot": history_slot,
                    "target": c.target.as_ref().map(project_target),
                    "x_energy": c.x_energy.as_ref().map(project_quantity),
                    "retained_last_turn": c.retained_last_turn.as_ref().map(project_quantity),
                    "eligibility": c.eligibility.as_ref().map(project_card_filter),
                    "energy_cost": "free",
                    "cleanup": "vanish",
                    "copies_cannot_be_copied": true,
                }))
            }
            "play_card_copy" => Ok(json!({
                "op": "play_card_copy",
                "owner": project_target(&c.owner),
                "source": c.source.as_ref().map(project_card_ref),
                "target": c.target.as_ref().map(project_target),
                "x_energy": c.x_energy.as_ref().map(project_quantity),
                "retained_last_turn": c.retained_last_turn.as_ref().map(project_quantity),
                "eligibility": c.eligibility.as_ref().map(project_card_filter),
                "energy_cost": "free",
                "cleanup": "vanish",
                "copies_cannot_be_copied": true,
            })),
            other => Err(format!("unknown CardCopy op: {other}")),
        },
        RuntimeRule::CardHistory(h) => Ok(json!({
            "op": "record_card_body_start",
            "owner": project_target(&h.owner),
            "card": project_card_ref(&h.card),
        })),
        RuntimeRule::CardReplay(r) => Ok(json!({
            "op": "resume_original_card",
            "owner": project_target(&r.owner),
            "card": project_card_ref(&r.card),
            "target": r.target.as_ref().map(project_target),
            "body": project_runtime_rule(&r.body, history_slots)?,
            "x_energy": literal_q("energy", r.x_energy),
            "retained_last_turn": literal_q("count", r.retained_last_turn),
            "manual_play": literal_q("count", r.manual_play),
        })),
        RuntimeRule::FinishScry(f) => Ok(json!({
            "op": "finish_scry_discards",
            "owner": project_target(&f.owner),
            "cards": f.cards.iter().map(project_card_ref).collect::<Vec<_>>(),
        })),
        RuntimeRule::FinishCard(f) => Ok(json!({
            "op": "finish_card",
            "owner": project_target(&f.owner),
            "card": project_card_ref(&f.card),
            "kind": f.kind,
            "destination": f.destination,
            "force_destination": f.force_destination,
        })),
    }
}

#[allow(dead_code)]
fn _keep_card_ops_imported() {
    let _ = CardOps::play_condition_met;
    let _ = ACTOR_BLOCK_CAP;
    let _ = POISON_CAPACITY;
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{
        CardCopy, CardMove, ChooseCards, DieControl, DrawAndPlay, DrawBranch, PowerChange,
        RunItemHandoff, SelectedHits, SelectedHitsModifiers, StructTag, Summon, Tuple,
    };
    use crate::catalog::{BoardGameCatalog, Catalog};
    use crate::combat::CombatOptions;
    use crate::resolver::{DamageResponseTrace, DrawCallbackTrace};
    use crate::state::Zones;
    use crate::types::{Action, ActorRole, CardHistoryEntry, EnemyTrack};

    fn bg_catalog() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .expect("board_game_catalog.json")
    }

    fn fixed_enemy_pattern(dmg: i64) -> EnemyPattern {
        EnemyPattern {
            struct_tag: StructTag::default(),
            script: vec![EnemyMove {
                struct_tag: StructTag::default(),
                body: Box::new(Rule::Program(Program::Hits {
                    source: Target::Binding("self".to_owned()),
                    targets: HitTargets::Targets(vec![Target::Binding("target".to_owned())]),
                    amounts: vec![Quantity::literal("damage", dmg)],
                    count: Quantity::literal("count", 1),
                    kind: "ordinary".to_owned(),
                })),
                next_index: None,
                facing: None,
                sleep_until: None,
                faces: Vec::new(),
                intent: Box::new(Rule::empty_sequence()),
                branches: Vec::new(),
                acts_last: false,
            }],
            die_moves: Vec::new(),
            loop_start: Some(0),
            setup: Box::new(Rule::empty_sequence()),
        }
    }

    fn simple_combat(extra_cards: Vec<Card>, enemy_hp: i64, enemy_dmg: i64) -> Combat {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let defend = bg.cards["BGDefend_R"].clone();
        let mut defs = vec![strike.clone(), defend.clone()];
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        copies.insert("d1".to_owned(), defend.key.clone());
        let mut hand = vec!["s1".to_owned(), "d1".to_owned()];

        for (idx, card) in extra_cards.into_iter().enumerate() {
            let copy_id = format!("x{idx}");
            copies.insert(copy_id.clone(), card.key.clone());
            if !defs.iter().any(|c| c.key == card.key) {
                defs.push(card);
            }
            hand.push(copy_id);
        }

        let catalog = Catalog::new(defs, copies).unwrap();
        let mut actors = BTreeMap::new();
        let mut player = Actor::new(ActorRole::Player, 20, 20).unwrap();
        player.energy = 3;
        actors.insert("player".to_owned(), player);
        actors.insert(
            "enemy".to_owned(),
            Actor::new(ActorRole::Enemy, enemy_hp, enemy_hp).unwrap(),
        );
        let mut state = State::new(actors, 7).unwrap();
        let mut zones = Zones::new();
        zones.hand = hand;
        state.put_zones("player", zones).unwrap();
        state.die = crate::types::Die {
            initial: Some(3),
            face: Some(3),
            locked: true,
            pending: None,
        };
        let mut enemy_rules = BTreeMap::new();
        enemy_rules.insert("enemy".to_owned(), fixed_enemy_pattern(enemy_dmg));
        let mut enemy_tracks = BTreeMap::new();
        enemy_tracks.insert(
            "enemy".to_owned(),
            EnemyTrack {
                turns_taken: 0,
                forced_index: None,
                selection: Some(crate::types::EnemyTrackSelection {
                    kind: crate::types::EnemySelectionKind::Script,
                    index: 0,
                }),
            },
        );
        Combat::new(
            state,
            catalog,
            "player".to_owned(),
            vec!["enemy".to_owned()],
            enemy_rules,
            CombatOptions {
                phase: Some(CombatPhase::Play),
                turn: Some(1),
                hand_size: Some(3),
                enemy_tracks: Some(enemy_tracks),
                ..Default::default()
            },
        )
        .unwrap()
    }

    #[test]
    fn expand_responses_and_target_event_field_filtering() {
        let mut cb_hit = TraceEvent::new("hit");
        cb_hit.target = Some("enemy".to_owned());
        cb_hit.source = Some("player".to_owned());
        cb_hit.kind = Some("ordinary".to_owned());
        cb_hit.base_amount = Some(2);
        cb_hit.strength_bonus = Some(1);
        cb_hit.stance_bonus = Some(0);
        cb_hit.power_bonus = Some(0);
        cb_hit.attacker_weak = Some(false);
        cb_hit.target_vulnerable = Some(true);
        cb_hit.amount = Some(6);
        cb_hit.block_consumed = Some(1);
        cb_hit.hp_lost = Some(5);
        cb_hit.defeated = Some(true);
        cb_hit.tokens_cleared.insert("block".to_owned(), 1);
        cb_hit.reason = Some("hit_group".to_owned());

        let mut draw_ev = TraceEvent::new("draw");
        draw_ev.drawn = Some(1);
        draw_ev.callbacks.push(DrawCallbackTrace {
            card: "c1".to_owned(),
            effects: vec![cb_hit],
        });

        let mut block_resp = TraceEvent::new("gain_block");
        block_resp.target = Some("player".to_owned());
        block_resp.amount = Some(5);
        block_resp.block_gained = Some(3);
        block_resp.ignored_defeated_target = Some(false);

        let mut dmg = TraceEvent::new("damage");
        dmg.target = Some("player".to_owned());
        dmg.amount = Some(2);
        dmg.block_consumed = Some(0);
        dmg.hp_lost = Some(2);
        dmg.defeated = Some(false);
        dmg.damage_responses.push(DamageResponseTrace {
            consumed: Box::new(TraceEvent::new("remove_power")),
            block: Box::new(block_resp),
        });

        let mut vuln = TraceEvent::new("remove_vulnerable");
        vuln.target = Some("enemy".to_owned());
        vuln.amount = Some(1);
        vuln.change = Some(-1);
        vuln.ignored_defeated_target = Some(false);
        vuln.reason = Some("hit_group".to_owned());

        let mut gold = TraceEvent::new("gain_gold");
        gold.target = Some("player".to_owned());
        gold.amount = Some(10);
        gold.gold_change = Some(10);

        let expanded = expand_responses(&[draw_ev, dmg, vuln, gold]);
        assert_eq!(expanded.len(), 6);
        assert_eq!(expanded[1].op, "hit");
        assert_eq!(expanded[3].op, "gain_block");

        let targets = target_changes(&expanded).unwrap();
        let enemy_summary = &targets["enemy"];
        assert_eq!(enemy_summary.effective_damage, 6);
        assert_eq!(enemy_summary.hit_count, 1);
        assert_eq!(enemy_summary.block_consumed, 1);
        assert_eq!(enemy_summary.damage_hp_lost, 5);
        assert_eq!(enemy_summary.vulnerable_consumed, 1);
        assert!(enemy_summary.defeated);
        assert_eq!(enemy_summary.tokens_cleared.get("block"), Some(&1));
        assert_eq!(enemy_summary.events.items[0]["reason"], json!("hit_group"));
        // gold event should only retain op and amount
        let player_summary = &targets["player"];
        assert_eq!(player_summary.block_gained, 3);
        assert_eq!(player_summary.block_discarded_from_grants, 2);
        let gold_ev = &player_summary.events.items[2];
        assert_eq!(gold_ev, &json!({ "op": "gain_gold", "amount": 10 }));
    }

    #[test]
    fn boundary_variants_for_chance_choice_reaction_and_resolved() {
        let bg = bg_catalog();

        // 1. RequiresChance (draw with unknown deck top)
        let mut c1 = simple_combat(vec![], 10, 2);
        let mut z = c1.state.zones("player").unwrap().clone();
        z.draw = vec!["s1".to_owned()];
        z.hand = vec!["d1".to_owned()];
        c1.state.put_zones("player", z).unwrap();
        c1.phase = CombatPhase::Draw;
        // Previewing a Play action isn't legal in Draw, so test a draw card in Play:
        let skim = bg.cards["BGSkim"].clone();
        let mut c_draw = simple_combat(vec![skim], 10, 2);
        let mut z = c_draw.state.zones("player").unwrap().clone();
        z.draw = vec!["s1".to_owned(), "d1".to_owned()];
        z.hand = vec!["x0".to_owned()];
        c_draw.state.put_zones("player", z).unwrap();
        let cons = Consequence::preview(
            &c_draw,
            &CombatAction::Play(Action::play_card("x0", None, None).unwrap()),
        )
        .unwrap();
        assert_eq!(cons.status, "requires_chance");
        assert_eq!(cons.boundary["kind"], "requires_chance");
        assert_eq!(cons.boundary["op"], "draw");
        assert_eq!(cons.boundary["unknown_draws_remaining"], 2);

        // 2. RequiresChance (apply_poison AoE scarce pool)
        let mut poison_card = bg.cards["BGCripplingCloud"].clone();
        poison_card.target = "none".to_owned();
        poison_card.body = Box::new(Rule::Effect(Effect {
            op: "apply_poison".to_owned(),
            target: EffectTarget::Selection(crate::ast::EnemySelection {
                struct_tag: Default::default(),
                scope: "all_enemies".to_owned(),
                anchor: None,
                trait_name: None,
            }),
            amount: Quantity::literal("poison", 2),
            source: None,
        }));
        let mut c_poison = simple_combat(vec![poison_card], 20, 2);
        let mut actors = c_poison.state.actors.clone();
        actors.insert(
            "enemy_2".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        c_poison.state.actors = actors;
        c_poison
            .state
            .enemy_layout
            .rows
            .insert("enemy_2".to_owned(), 0);
        c_poison.enemy_order.push("enemy_2".to_owned());
        c_poison
            .enemy_rules
            .insert("enemy_2".to_owned(), fixed_enemy_pattern(1));
        c_poison
            .enemy_tracks
            .insert("enemy_2".to_owned(), c_poison.enemy_tracks["enemy"].clone());
        crate::enemies::EnemyIntentOps::sync(&mut c_poison).unwrap();
        c_poison.state.poison.insert("enemy".to_owned(), 28);
        c_poison.state.reactions.triggers.insert(
            "@poison/proc".to_owned(),
            crate::events::simple_trigger(
                crate::events::EventType::TurnEnd,
                RuntimeRule::Poison(crate::ast::Poison {}),
                None,
                None,
            ),
        );
        let cons_p = Consequence::preview(
            &c_poison,
            &CombatAction::Play(Action::play_card("x0", None, None).unwrap()),
        )
        .unwrap();
        assert_eq!(cons_p.boundary["kind"], "requires_chance");
        assert_eq!(cons_p.boundary["op"], "apply_poison");
        assert_eq!(cons_p.boundary["allocation"]["pool_remaining"], 2);
        assert_eq!(
            cons_p.boundary["allocation"]["targets"],
            json!({ "ordering": "unordered", "items": ["enemy", "enemy_2"] })
        );

        // 3. RequiresChoice (ChooseEnemy when 2 enemies and targeted card played via choice or Warcry)
        let mut c_choice = simple_combat(vec![], 10, 2);
        c_choice.state.pending_choice = Some(crate::types::PendingChoice {
            spec: RuntimeRule::Ast(Rule::ChooseCards(ChooseCards {
                owner: Target::Id("player".to_owned()),
                zone: "hand".to_owned(),
                filter: CardFilter::All(Vec::new()),
                minimum: Quantity::literal("count", 1),
                maximum: Quantity::literal("count", 1),
                order_by: "source".to_owned(),
                timing: "ordered".to_owned(),
                condition: Condition::All(Vec::new()),
                body: Box::new(Rule::CardMove(CardMove {
                    owner: Target::Id("player".to_owned()),
                    card: CardRef::Binding("chosen".to_owned()),
                    from: "hand".to_owned(),
                    to: "discard".to_owned(),
                    reason: "effect".to_owned(),
                })),
                after_selection: None,
            })),
            minimum: 1,
            maximum: 1,
            candidates: vec![crate::types::ChoiceCandidate::Id("s1".to_owned())],
            continuation: Vec::new(),
            completion: None,
            catalog: None,
            ethereal: false,
        });
        let b_choice = combat_boundary(
            &CombatTransition::RequiresChoice {
                combat: c_choice.clone(),
                trace: Vec::new(),
            },
            &c_choice,
        )
        .unwrap();
        assert_eq!(
            b_choice,
            json!({ "kind": "requires_choice", "op": "choose_cards", "minimum": 1, "maximum": 1 })
        );

        // 4. RequiresChoice (face_row) & RequiresRunChoice
        c_choice.state.pending_choice = None;
        c_choice.phase = CombatPhase::ChooseFacing;
        let b_face = combat_boundary(
            &CombatTransition::RequiresChoice {
                combat: c_choice.clone(),
                trace: Vec::new(),
            },
            &c_choice,
        )
        .unwrap();
        assert_eq!(
            b_face,
            json!({ "kind": "requires_choice", "op": "face_row" })
        );

        let b_run = combat_boundary(
            &CombatTransition::RequiresRunChoice {
                combat: c_choice.clone(),
                trace: Vec::new(),
            },
            &c_choice,
        )
        .unwrap();
        assert_eq!(
            b_run,
            json!({ "kind": "requires_run_choice", "op": "run_item" })
        );

        // 5. RequiresChoice (die_control) vs Resolved in DieModify when no controls remain
        let mut c_die = simple_combat(vec![], 10, 2);
        c_die.phase = CombatPhase::DieModify;
        c_die.state.die.locked = false;
        let b_die_empty = combat_boundary(
            &CombatTransition::Resolved {
                combat: c_die.clone(),
                trace: Vec::new(),
            },
            &c_die,
        )
        .unwrap();
        assert_eq!(b_die_empty, json!({ "kind": "resolved" }));

        c_die.state.die_controls.insert(
            "ctrl".to_owned(),
            DieControl {
                struct_tag: Default::default(),
                mode: "adjust".to_owned(),
                delta: 1,
                max_uses: 1,
                condition: Condition::always(),
            },
        );
        let b_die_ctrl = combat_boundary(
            &CombatTransition::Resolved {
                combat: c_die.clone(),
                trace: Vec::new(),
            },
            &c_die,
        )
        .unwrap();
        assert_eq!(
            b_die_ctrl,
            json!({ "kind": "requires_choice", "op": "die_control" })
        );

        // 6. EndTurn discard & enemy turn summary
        let cons_end =
            Consequence::preview(&simple_combat(vec![], 10, 2), &CombatAction::EndTurn).unwrap();
        assert_eq!(cons_end.status, "requires_choice");
        assert_eq!(
            cons_end.boundary,
            json!({ "kind": "requires_choice", "op": "discard", "minimum": 1, "maximum": 1 })
        );
        let end = cons_end.end_turn.unwrap();
        assert!(!end.reached_end_of_enemy_turn);
        assert_eq!(end.prefix_hp_delta, 0);
        assert_eq!(end.survives_enemy_turn, None);
    }

    #[test]
    fn end_turn_reaches_enemy_turn_and_tracks_ethereal_exhausts() {
        let bg = bg_catalog();
        let dazed = bg.cards["BGDazed"].clone();
        let mut combat = simple_combat(vec![dazed], 10, 4);
        // Remove s1/d1 from hand so only ethereal BGDazed is in hand, and put a known card on draw
        let mut z = combat.state.zones("player").unwrap().clone();
        z.hand = vec!["x0".to_owned()];
        z.draw = vec!["s1".to_owned(), "d1".to_owned()];
        z.known_top = vec!["d1".to_owned(), "s1".to_owned()];
        z.discard = vec![];
        combat.state.put_zones("player", z).unwrap();

        let step1 = Consequence::preview(&combat, &CombatAction::EndTurn).unwrap();
        // Ethereal BGDazed queues a TurnEnd reaction!
        assert_eq!(step1.status, "requires_reaction");
        assert_eq!(step1.queued_reaction_count, 1);
        assert_eq!(
            step1.queued_reactions.items[0].multiplicities[0].key["body"]["op"],
            "move_card"
        );

        let (after_end, _) = combat.clone().step(&CombatAction::EndTurn).unwrap();
        let r_id = after_end.state.reactions.pending[0].id;
        let cons_r = Consequence::preview(&after_end, &CombatAction::Reaction(r_id)).unwrap();
        assert_eq!(cons_r.status, "requires_chance");
        assert_eq!(cons_r.boundary["op"], "roll_die");
        assert_eq!(cons_r.phase.after, "roll");
        assert!(cons_r.end_turn.is_none());
        assert_eq!(cons_r.actors["player"].delta.as_ref().unwrap().hp, -4);

        let mut eth_trace = TraceEvent::new("move_card");
        eth_trace.to = Some("exhaust".to_owned());
        eth_trace.reason = Some("ethereal".to_owned());
        let eth_end = end_turn_summary(&CombatAction::EndTurn, &combat, &after_end, &[eth_trace])
            .unwrap()
            .unwrap();
        assert_eq!(eth_end.ethereal_exhausts, 1);
    }

    #[test]
    fn end_turn_with_no_discards_or_reactions_completes_enemy_turn() {
        let mut combat = simple_combat(vec![], 10, 4);
        let mut z = combat.state.zones("player").unwrap().clone();
        z.draw = vec!["s1".to_owned(), "d1".to_owned()];
        z.known_top = vec!["d1".to_owned(), "s1".to_owned()];
        z.discard = vec![];
        z.hand.clear();
        combat.state.put_zones("player", z).unwrap();

        let cons = Consequence::preview(&combat, &CombatAction::EndTurn).unwrap();
        assert_eq!(cons.status, "requires_chance");
        assert_eq!(cons.boundary["op"], "roll_die");
        assert_eq!(cons.phase.after, "roll");
        assert_eq!(cons.known_cards_drawn_count, 2);
        let end = cons.end_turn.unwrap();
        assert!(end.reached_end_of_enemy_turn);
        assert_eq!(end.prefix_hp_delta, -4);
        assert_eq!(end.survives_enemy_turn, Some(true));
        assert_eq!(end.net_hp_loss_if_end_turn, Some(4));
        assert_eq!(end.ethereal_exhausts, 0);

        // If enemy damage defeats the player, EndTurn resolves at CombatEnd
        let mut lethal_combat = simple_combat(vec![], 10, 25);
        let mut zl = lethal_combat.state.zones("player").unwrap().clone();
        zl.hand.clear();
        lethal_combat.state.put_zones("player", zl).unwrap();
        let cons_lethal = Consequence::preview(&lethal_combat, &CombatAction::EndTurn).unwrap();
        assert_eq!(cons_lethal.status, "resolved");
        assert_eq!(cons_lethal.phase.after, "lost");
        let end_l = cons_lethal.end_turn.unwrap();
        assert!(end_l.reached_end_of_enemy_turn);
        assert_eq!(end_l.survives_enemy_turn, Some(false));
        assert_eq!(end_l.net_hp_loss_if_end_turn, Some(20));
    }

    #[test]
    fn mechanics_with_history_rebases_history_and_normalizes_all_rules() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut history_slots = BTreeMap::new();
        history_slots.insert(42i64, 0usize);

        let reaction = PendingReaction {
            id: 1,
            batch: 0,
            trigger: "t0".to_owned(),
            body: RuntimeRule::Ast(Rule::Program(Program::Sequence(vec![
                Rule::Runtime(Box::new(RuntimeRule::CardCopy(CardCopy {
                    op: "play_history_card_copy".to_owned(),
                    owner: Target::Id("player".to_owned()),
                    source: Some(CardRef::Copy("ignored".to_owned())),
                    target: None,
                    copy: None,
                    kind: None,
                    x_energy: Some(Quantity::literal("energy", 1)),
                    retained_last_turn: Some(Quantity::literal("count", 0)),
                    eligibility: Some(history_copy_eligible_filter()),
                    history: Some(42),
                }))),
                Rule::Runtime(Box::new(RuntimeRule::CardCopy(CardCopy {
                    op: "play_history_card_copy".to_owned(),
                    owner: Target::Id("player".to_owned()),
                    source: None,
                    target: None,
                    copy: None,
                    kind: None,
                    x_energy: Some(Quantity::literal("energy", 0)),
                    retained_last_turn: Some(Quantity::literal("count", 0)),
                    eligibility: Some(history_copy_eligible_filter()),
                    history: Some(999),
                }))),
                Rule::SelectedHits(SelectedHits {
                    op: "selected_hit".to_owned(),
                    source: Target::Id("player".to_owned()),
                    target: Some(Target::Id("enemy".to_owned())),
                    amounts: vec![Quantity {
                        struct_tag: Default::default(),
                        unit: "damage".to_owned(),
                        expression: QuantityExpr::Scale(
                            Box::new(Quantity {
                                struct_tag: Default::default(),
                                unit: "damage".to_owned(),
                                expression: QuantityExpr::As(Box::new(Quantity::literal(
                                    "block", 3,
                                ))),
                            }),
                            2,
                        ),
                    }],
                    damage_totals: BTreeMap::new(),
                    modifiers: Some(SelectedHitsModifiers {
                        strength: 1,
                        weak: false,
                        stance_bonus: 0,
                        power_bonus: 0,
                    }),
                    vulnerability: BTreeMap::from([("enemy".to_owned(), true)]),
                }),
                Rule::RunItemHandoff(RunItemHandoff {
                    owner: Target::Id("player".to_owned()),
                    effect: RunItemEffect {
                        struct_tag: Default::default(),
                        op: "courier".to_owned(),
                        amount: None,
                        filter: None,
                        minimum: 0,
                    },
                    suspended_frames: 2,
                }),
                Rule::Summon(Summon {
                    owner: Target::Id("enemy".to_owned()),
                    roster: vec![EnemyDefinition {
                        struct_tag: Default::default(),
                        key: "slime".to_owned(),
                        hp: 5,
                        pattern: fixed_enemy_pattern(1),
                        traits: vec!["guarded_ally".to_owned()],
                    }],
                    count: Quantity::literal("count", 1),
                    limit: None,
                    group: Some("g".to_owned()),
                    pool: Some("p".to_owned()),
                    placement: "right".to_owned(),
                    hidden_roster: true,
                    inherit_boss: false,
                    on_arrival: None,
                }),
                Rule::PowerChange(PowerChange {
                    op: "apply_power".to_owned(),
                    owner: Target::Id("player".to_owned()),
                    power: Box::new(bg.powers["BoardGame:BGBurstPower"].clone()),
                    amount: Quantity::literal("count", 1),
                }),
            ]))),
            condition: Condition::Gt(
                Quantity {
                    struct_tag: Default::default(),
                    unit: "count".to_owned(),
                    expression: QuantityExpr::PlayedCard("retained_last_turn".to_owned()),
                },
                Quantity::literal("count", 0),
            ),
        };

        let projected = project_pending_reaction(&reaction, &history_slots).unwrap();
        assert_eq!(
            projected["condition"],
            json!({ "op": "played_card_retained" })
        );

        let effects = projected["body"]["effects"]["items"].as_array().unwrap();
        // HistoryCopy 1 rebased to slot 0, source omitted
        assert_eq!(effects[0]["history_slot"], json!(0));
        assert!(effects[0].get("source").is_none());
        assert!(effects[0].get("history_id").is_none());
        // HistoryCopy 2 missing -> null
        assert_eq!(effects[1]["history_slot"], Value::Null);
        // Scale(As(...)) swapped to As(Scale(...)) with literal factor
        let scaled = &effects[2]["amounts"][0];
        assert_eq!(scaled["op"], "as");
        assert_eq!(scaled["unit"], "damage");
        assert_eq!(scaled["input"]["op"], "scale");
        assert_eq!(scaled["input"]["unit"], "block");
        assert_eq!(
            scaled["input"]["factor"],
            json!({ "op": "literal", "unit": "count", "value": 2 })
        );
        // SelectedHits omits empty damage_totals
        assert!(effects[2].get("damage_totals").is_none());
        // RunItemHandoff omits suspended_frames
        assert!(effects[3].get("suspended_frames").is_none());
        // Summon omits group/pool and hides roster when hidden_roster == true
        assert!(effects[4].get("group").is_none());
        assert!(effects[4].get("pool").is_none());
        assert_eq!(
            effects[4]["roster"],
            json!({ "ordering": "unordered", "multiplicities": [] })
        );
        // Power omits key and wraps bags/ordered
        let power = &effects[5]["power"];
        assert!(power.get("key").is_none());
        assert!(power.get("skip_end_turn_discard").is_none());
        assert_eq!(power["blocked_gains"]["ordering"], "unordered");
        assert_eq!(power["card_rules"]["ordering"], "ordered");
        assert_eq!(power["triggers"]["ordering"], "unordered");

        // Card projection omits key and folds on_draw/on_scry_discard
        let mut card_with_cb = strike;
        card_with_cb.on_draw = Some(Box::new(Rule::empty_sequence()));
        card_with_cb.on_scry_discard = Some(Box::new(Rule::empty_sequence()));
        let proj_card = project_card(&card_with_cb, &history_slots).unwrap();
        assert!(proj_card.get("key").is_none());
        assert!(proj_card.get("on_draw").is_none());
        assert!(proj_card.get("on_scry_discard").is_none());
        assert_eq!(
            proj_card["intrinsic"]["multiplicities"]
                .as_array()
                .unwrap()
                .len(),
            2
        );

        // DrawAndPlay & DrawBranch compilation/projection sanity
        let _dap = project_rule(
            &Rule::DrawAndPlay(DrawAndPlay {
                owner: Target::Id("player".to_owned()),
                count: Quantity::literal("count", 2),
                drawn: None,
            }),
            &history_slots,
        )
        .unwrap();
        let _db = project_rule(
            &Rule::DrawBranch(DrawBranch {
                owner: Target::Id("player".to_owned()),
                filter: CardFilter::All(Vec::new()),
                matched: Box::new(Rule::empty_sequence()),
                unmatched: Box::new(Rule::empty_sequence()),
            }),
            &history_slots,
        )
        .unwrap();
        let _ = CardHistoryEntry {
            id: 42,
            owner: "player".to_owned(),
            source: None,
            card: card_with_cb,
            x_energy: 0,
            fixed_zero: false,
        };
        let _ = Tuple {
            items: (Condition::always(), 0i64),
        };
    }

    #[test]
    fn canonical_unordered_and_bag_sorting_and_shiv_budget_deltas() {
        let u = unordered_values(vec![json!({"b": 1, "a": 2}), json!({"b": 1, "a": 1})]);
        assert_eq!(u["items"][0]["a"], 1);
        assert_eq!(u["items"][1]["a"], 2);

        let b = bag_values(vec![json!({"x": 2}), json!({"x": 1}), json!({"x": 2})]);
        let mult = b["multiplicities"].as_array().unwrap();
        assert_eq!(mult.len(), 2);
        assert_eq!(mult[0], json!({"key": {"x": 1}, "count": 1}));
        assert_eq!(mult[1], json!({"key": {"x": 2}, "count": 2}));

        // Test shiv_delta, shivs_gained, shiv_overflow_count, card_play_budget_delta/spent
        let bg = bg_catalog();
        let blade_dance = bg.cards["BGBladeDance"].clone();
        let mut combat = simple_combat(vec![blade_dance], 15, 2);
        combat.state.shivs.insert("player".to_owned(), 4);
        let budget_power = bg.powers["BGTimeWarpPower"].clone();
        let (s_with_budget, _) = crate::powers::PowerChangeOps::resolve(
            combat.state.clone(),
            &PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id("player".to_owned()),
                power: Box::new(budget_power),
                amount: Quantity::literal("count", 4),
            },
            &crate::enemies::m2b_host(),
        )
        .unwrap();
        combat.state = s_with_budget;

        let cons = Consequence::preview(
            &combat,
            &CombatAction::Play(Action::play_card("x0", None, None).unwrap()),
        )
        .unwrap();
        assert_eq!(cons.shiv_delta, 1);
        assert_eq!(cons.shivs_gained, 1);
        assert_eq!(cons.shiv_overflow_count, 1);
        assert_eq!(cons.card_play_budget_delta, -1);
        assert_eq!(cons.card_play_budget_spent, 1);
        assert_eq!(cons.status, "requires_choice");
        assert_eq!(cons.boundary["op"], "shiv_overflow");
    }

    #[test]
    fn preview_run_handles_resolved_blocked_key_delta_and_combat_delegation() {
        use crate::run::{BoardGameOptions, Run, RunAction, RunOptions};
        use crate::run_decks::Character;
        use crate::run_items::RunItemsOptions;
        use crate::run_map::{ActRegion, RoomKind, RunMap, RunMapRoom};
        use std::sync::Arc;

        let bg = Arc::new(bg_catalog());

        // 1. Opening deck gain & Neow boundary
        let run = Run::board_game_seeded(
            bg.clone(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 42,
                ..Default::default()
            },
        )
        .unwrap();
        let claim = run
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|a| matches!(a, RunAction::Item(_)))
            .unwrap();
        // Item actions stop at run_resolution boundary before touching RNG/concealed state.
        let blocked = Consequence::preview_run(&run, &claim).unwrap();
        let RunOrCombatConsequence::Run(rc) = blocked else {
            panic!("expected Run consequence");
        };
        assert_eq!(rc.scope, "run");
        assert_eq!(rc.status, "requires_resolution");
        assert_eq!(rc.boundary["kind"], "requires_resolution");
        assert_eq!(rc.boundary["op"], "run_resolution");
        assert_eq!(rc.carried_deck_size_delta, 0);
        assert_eq!(rc.relic_count_delta, 0);
        assert_eq!(rc.keys_gained["items"], json!([]));

        // 2. Campfire Recall resolves immediately and reports ruby key gained
        let items =
            Run::starter_items(&bg, Character::Watcher, RunItemsOptions::default()).unwrap();
        let camp_map = RunMap::new(
            vec![
                RunMapRoom {
                    key: "camp".to_owned(),
                    kind: RoomKind::Campfire,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "boss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 1,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![("camp".to_owned(), "boss".to_owned())],
            "camp".to_owned(),
        )
        .unwrap();
        let camp_run = Run::new(
            bg.clone(),
            items,
            BTreeMap::from([(ActRegion::Exordium, camp_map)]),
            RunOptions {
                character: Some(Character::Watcher),
                seed: 7,
                act_four_unlocked: true,
                ..Default::default()
            },
        )
        .unwrap()
        .step(&RunAction::EnterRoom("camp".to_owned()))
        .unwrap();
        let RunOrCombatConsequence::Run(recall_cons) =
            preview_run(&camp_run, &RunAction::Recall).unwrap()
        else {
            panic!("expected Run consequence");
        };
        assert_eq!(recall_cons.status, "resolved");
        assert_eq!(recall_cons.phase.before, "room");
        assert_eq!(recall_cons.phase.after, "travel");
        assert_eq!(recall_cons.keys_gained["items"], json!(["ruby"]));

        // 3. Combat delegation returns Combat Consequence
        let combat_run = Run::board_game_seeded(
            bg,
            Character::Ironclad,
            BoardGameOptions {
                seed: 19,
                neow: Some(false),
                ..Default::default()
            },
        )
        .unwrap();
        let enter = combat_run
            .legal_actions()
            .unwrap()
            .into_iter()
            .next()
            .unwrap();
        let combat_run = combat_run.step(&enter).unwrap();
        let blocked_combat = preview_run(&combat_run, &RunAction::BeginCombat).unwrap();
        let RunOrCombatConsequence::Run(enc_cons) = blocked_combat else {
            panic!("expected Run consequence");
        };
        assert_eq!(enc_cons.boundary["op"], "encounter_setup");

        let combat_run = combat_run.step(&RunAction::BeginCombat).unwrap();
        let combat_act = combat_run
            .legal_actions()
            .unwrap()
            .into_iter()
            .next()
            .unwrap();
        let delegated = preview_run(&combat_run, &combat_act).unwrap();
        assert!(matches!(delegated, RunOrCombatConsequence::Combat(_)));
    }
}
