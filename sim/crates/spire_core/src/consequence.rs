//! Single-step deterministic `Consequence` previews matching Elixir `Spire.Consequence`
//! (`sim/lib/spire/consequence.ex`) and `Spire.ModelObservation.mechanics_with_history/2`
//! (`sim/lib/spire/model_observation.ex`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::{Program, Rule};
use crate::combat::CombatTransition;
use crate::resolver::{BlockedEffect, DieOps, TraceEvent};
use crate::run::{Run, RunAction, RunTransition};
use crate::state::State;
#[cfg(test)]
use crate::types::Actor;
use crate::types::{Combat, CombatAction, CombatPhase, PendingReaction, RuntimeRule, Stance};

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
        let keys_gained = crate::model_observation::unordered_values(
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

#[cfg(test)]
fn preview_run(run: &Run, action: &RunAction) -> Result<RunOrCombatConsequence, String> {
    Consequence::preview_run(run, action)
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

    let new_reactions: Vec<&PendingReaction> = if next.state.reactions.pending.is_empty() {
        Vec::new()
    } else {
        let old_ids: BTreeSet<u64> = before
            .state
            .reactions
            .pending
            .iter()
            .map(|reaction| reaction.id)
            .collect();
        next.state
            .reactions
            .pending
            .iter()
            .filter(|reaction| !old_ids.contains(&reaction.id))
            .collect()
    };

    let history_slots = (!new_reactions.is_empty())
        .then(|| crate::model_observation::history_slots(&next.state.card_history));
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
            projected.push(crate::model_observation::project_pending_reaction(
                reaction,
                history_slots
                    .as_ref()
                    .expect("new reactions have history slots"),
            )?);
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
                            "targets": crate::model_observation::unordered_values(targets),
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

fn build_multiplicities(items: Vec<Value>) -> Result<Vec<MultiplicityEntry>, String> {
    let mut counts: BTreeMap<String, (Value, usize)> = BTreeMap::new();
    for item in items {
        let canon = crate::model_observation::canonical_json(&item);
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::RunItemEffect;
    use crate::ast::{
        CardCopy, CardFilter, CardMove, CardRef, ChooseCards, Condition, DieControl, DrawAndPlay,
        DrawBranch, Effect, EffectTarget, HitTargets, PowerChange, Program, Quantity, QuantityExpr,
        Rule, RunItemHandoff, SelectedHits, SelectedHitsModifiers, StructTag, Summon, Target,
    };
    use crate::card_play::history_copy_eligible_filter;
    use crate::catalog::{
        BoardGameCatalog, Card, Catalog, EnemyDefinition, EnemyMove, EnemyPattern,
    };
    use crate::combat::CombatOptions;
    use crate::resolver::{DamageResponseTrace, DrawCallbackTrace};
    use crate::state::Zones;
    use crate::types::{Action, ActorRole, EnemyTrack};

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
        let mut combat = simple_combat(vec![dazed.clone(), dazed], 10, 4);
        // Keep only the ethereal BGDazed copies in hand and put known cards on draw.
        let mut z = combat.state.zones("player").unwrap().clone();
        z.hand = vec!["x0".to_owned(), "x1".to_owned()];
        z.draw = vec!["s1".to_owned(), "d1".to_owned()];
        z.known_top = vec!["d1".to_owned(), "s1".to_owned()];
        z.discard = vec![];
        combat.state.put_zones("player", z).unwrap();

        let step1 = Consequence::preview(&combat, &CombatAction::EndTurn).unwrap();
        // Ethereal BGDazed queues a TurnEnd reaction!
        assert_eq!(step1.status, "requires_reaction");
        assert_eq!(step1.queued_reaction_count, 2);
        assert_eq!(
            step1.queued_reactions.items[0].multiplicities[0].key["body"]["op"],
            "move_card"
        );

        let (after_end, _) = combat.clone().step(&CombatAction::EndTurn).unwrap();
        let cache = crate::model_observation::StaticObservationCache::new();
        let observed =
            crate::model_observation::observe_combat_with_cache(&after_end, &cache).unwrap();
        let observed_pending = &observed["state"]["reactions"]["pending"]["items"][0]["items"];
        let preview_reactions: Vec<_> = step1
            .queued_reactions
            .items
            .iter()
            .flat_map(|batch| batch.multiplicities.iter())
            .flat_map(|entry| std::iter::repeat_n(&entry.key, entry.count))
            .collect();
        assert_eq!(
            preview_reactions.len(),
            observed_pending.as_array().unwrap().len()
        );
        for (slot, preview_reaction) in preview_reactions.iter().enumerate() {
            let mut without_slot = observed_pending[slot].clone();
            without_slot.as_object_mut().unwrap().remove("slot");
            assert_eq!(
                crate::model_observation::canonical_json(preview_reaction),
                crate::model_observation::canonical_json(&without_slot)
            );
            let direct = crate::model_observation::direct_action_source(
                &after_end,
                &crate::model_observation::CombatActionRef::Reaction(slot),
                &cache,
            )
            .unwrap();
            assert_eq!(
                crate::model_observation::canonical_json(preview_reaction),
                crate::model_observation::canonical_json(&direct)
            );
            assert_eq!(
                crate::features::walk_value(preview_reaction, "reaction", 2, &Default::default()),
                crate::features::walk_value(&direct, "reaction", 2, &Default::default())
            );
        }
        let r_id = after_end.state.reactions.pending[0].id;

        let mut hidden_base = combat.clone();
        hidden_base
            .state
            .zones
            .get_mut(&hidden_base.player)
            .unwrap()
            .known_top
            .clear();
        let mut hidden_variant = hidden_base.clone();
        hidden_variant
            .state
            .zones
            .get_mut(&hidden_variant.player)
            .unwrap()
            .draw
            .reverse();
        hidden_variant.state.rng = crate::rng::Rng::new(9999);
        hidden_base.validate().unwrap();
        hidden_variant.validate().unwrap();
        let hidden_preview = Consequence::preview(&hidden_base, &CombatAction::EndTurn).unwrap();
        let hidden_variant_preview =
            Consequence::preview(&hidden_variant, &CombatAction::EndTurn).unwrap();
        assert_eq!(hidden_preview.queued_reaction_count, 2);
        assert_eq!(hidden_variant_preview.queued_reaction_count, 2);
        assert_eq!(
            crate::model_observation::canonical_json(
                &serde_json::to_value(&hidden_preview.queued_reactions).unwrap()
            ),
            crate::model_observation::canonical_json(
                &serde_json::to_value(&hidden_variant_preview.queued_reactions).unwrap()
            )
        );
        assert_eq!(
            crate::features::walk_value(
                &serde_json::to_value(&hidden_preview.queued_reactions).unwrap(),
                "queued_reactions",
                2,
                &Default::default()
            ),
            crate::features::walk_value(
                &serde_json::to_value(&hidden_variant_preview.queued_reactions).unwrap(),
                "queued_reactions",
                2,
                &Default::default()
            )
        );
        let (hidden_stepped, _) = hidden_base.clone().step(&CombatAction::EndTurn).unwrap();
        let (hidden_variant_stepped, _) =
            hidden_variant.clone().step(&CombatAction::EndTurn).unwrap();
        let hidden_obs =
            crate::model_observation::observe_combat_with_cache(&hidden_stepped, &cache).unwrap();
        let hidden_variant_obs =
            crate::model_observation::observe_combat_with_cache(&hidden_variant_stepped, &cache)
                .unwrap();
        let hidden_pending = &hidden_obs["state"]["reactions"]["pending"]["items"][0]["items"];
        let hidden_variant_pending =
            &hidden_variant_obs["state"]["reactions"]["pending"]["items"][0]["items"];
        assert_eq!(
            crate::model_observation::canonical_json(&hidden_pending),
            crate::model_observation::canonical_json(&hidden_variant_pending)
        );
        assert_eq!(
            crate::features::walk_value(&hidden_pending, "reaction", 2, &Default::default()),
            crate::features::walk_value(
                &hidden_variant_pending,
                "reaction",
                2,
                &Default::default()
            )
        );
        let first_reaction =
            Consequence::preview(&after_end, &CombatAction::Reaction(r_id)).unwrap();
        assert_eq!(first_reaction.status, "requires_reaction");
        let (after_first, _) = after_end
            .clone()
            .step(&CombatAction::Reaction(r_id))
            .unwrap();
        let next_id = after_first.state.reactions.pending[0].id;
        let cons_r = Consequence::preview(&after_first, &CombatAction::Reaction(next_id)).unwrap();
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
    fn shared_projector_preserves_history_rebasing_and_normalization() {
        let bg = bg_catalog();
        let strike = bg.cards["BGStrike_R"].clone();
        let mut history_slots = std::collections::HashMap::new();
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

        let projected =
            crate::model_observation::project_pending_reaction(&reaction, &history_slots).unwrap();
        let projected_again =
            crate::model_observation::project_pending_reaction(&reaction, &history_slots).unwrap();
        assert_eq!(
            crate::model_observation::canonical_json(&projected),
            crate::model_observation::canonical_json(&projected_again)
        );
        assert_eq!(
            crate::features::prewalk_value(&projected, "reaction", &["state"], 2).specs,
            crate::features::prewalk_value(&projected_again, "reaction", &["state"], 2).specs
        );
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
        let no_history = crate::model_observation::project_pending_reaction(
            &reaction,
            &std::collections::HashMap::new(),
        )
        .unwrap();
        assert_eq!(
            no_history["body"]["effects"]["items"][0]["history_slot"],
            Value::Null
        );
        assert!(no_history["body"]["effects"]["items"][0]
            .get("history_id")
            .is_none());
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
        let proj_card = crate::model_observation::mechanics(
            crate::mechanics::card_mechanics(&card_with_cb).unwrap(),
        );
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
        let _dap = crate::model_observation::mechanics(
            crate::mechanics::rule_mechanics(&Rule::DrawAndPlay(DrawAndPlay {
                owner: Target::Id("player".to_owned()),
                count: Quantity::literal("count", 2),
                drawn: None,
            }))
            .unwrap(),
        );
        let _db = crate::model_observation::mechanics(
            crate::mechanics::rule_mechanics(&Rule::DrawBranch(DrawBranch {
                owner: Target::Id("player".to_owned()),
                filter: CardFilter::All(Vec::new()),
                matched: Box::new(Rule::empty_sequence()),
                unmatched: Box::new(Rule::empty_sequence()),
            }))
            .unwrap(),
        );
        assert_eq!(_dap["op"], "draw_and_play");
        assert_eq!(_db["op"], "draw_branch");
    }

    #[test]
    fn canonical_unordered_and_bag_sorting_and_shiv_budget_deltas() {
        let u = crate::model_observation::unordered_values(vec![
            json!({"b": 1, "a": 2}),
            json!({"b": 1, "a": 1}),
        ]);
        assert_eq!(u["items"][0]["a"], 1);
        assert_eq!(u["items"][1]["a"], 2);

        let b = crate::model_observation::bag_values(vec![
            json!({"x": 2}),
            json!({"x": 1}),
            json!({"x": 2}),
        ]);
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
