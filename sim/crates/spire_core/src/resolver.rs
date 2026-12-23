//! Atomic effect resolution, damage & hits arithmetic, selected hits, defeat bonuses,
//! HP-loss caps/guards, attack play windows, and virtual attacks matching Elixir `:spire`.

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::ast::{
    CardRef, ChooseEnemy, DefeatBonus, Effect, EffectTarget, HitBonus, HitTargets, HpLossCap,
    HpLossGuard, Program, Quantity, QuantityExpr, Rule, SelectedHits, SelectedHitsModifiers,
    Target, VirtualAttack,
};
use crate::catalog::Catalog;
use crate::eval::{
    bind_condition_targets, bind_quantity_play, bind_quantity_targets, eval_condition,
    eval_quantity, resolve_enemy_selection, resolve_target_id, Bindings, CardTraits, EvalHost,
    PlayContext,
};
use crate::events::{simple_trigger, Event, EventType, Reactions};
use crate::program::{
    bind_card_hit_amounts, bind_quantity_counts, bind_rule_context, bind_rule_event,
    bind_rule_targets, RuleHost,
};
use crate::rng::Rng;
use crate::state::State;
use crate::types::{Actor, ActorRole, Die, Outcome, PlayStackEntry, RuntimeRule, Status};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DieOutcome {
    pub face: i64,
    pub weight: i64,
    pub total_weight: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PoisonAllocation {
    pub pool_remaining: i64,
    pub amount_per_target: i64,
    pub targets: Vec<String>,
}

/// Blocked chance/random effect returned during preview (`{:chance, state, trace, blocked_effect}`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct BlockedEffect {
    pub op: String,
    pub target: Option<String>,
    pub amount: Option<i64>,
    pub pending_draw: Option<Box<BlockedEffect>>,
    pub outcomes: Option<Vec<DieOutcome>>,
    pub allocation: Option<PoisonAllocation>,
    pub unknown_source: bool,
    pub unknown_contents: bool,
    pub offer_count: Option<i64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DamageResponseTrace {
    pub consumed: Box<TraceEvent>,
    pub block: Box<TraceEvent>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DrawCallbackTrace {
    pub card: String,
    pub effects: Vec<TraceEvent>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct LethalRevival {
    pub source: String,
    pub restored_hp: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EnemyRecoveryTrace {
    pub restored_hp: i64,
    pub strength_gained: i64,
    pub cleared: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum HpLossPrevention {
    Guard {
        card: String,
        prevented: i64,
        remaining: i64,
        movement: Option<Box<TraceEvent>>,
    },
    Revived(LethalRevival),
    Recovered(EnemyRecoveryTrace),
    HpFloor(i64),
}

/// Structured execution trace event emitted by `Resolver`, `Hits`, `Program`, `Choices`, and subsystems.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct TraceEvent {
    pub op: String,
    pub target: Option<String>,
    pub source: Option<String>,
    pub owner: Option<String>,
    pub card: Option<String>,
    pub copy: Option<String>,
    pub from: Option<String>,
    pub to: Option<String>,
    pub destination: Option<String>,
    pub reason: Option<String>,
    pub kind: Option<String>,
    pub resource: Option<String>,
    pub amount: Option<i64>,
    pub threshold: Option<i64>,
    pub base_amount: Option<i64>,
    pub strength_bonus: Option<i64>,
    pub stance_bonus: Option<i64>,
    pub power_bonus: Option<i64>,
    pub attacker_weak: Option<bool>,
    pub target_vulnerable: Option<bool>,
    pub hp_lost: Option<i64>,
    pub hp_gained: Option<i64>,
    pub hp_removed: Option<i64>,
    pub block_consumed: Option<i64>,
    pub block_gained: Option<i64>,
    pub block_lost: Option<i64>,
    pub energy_change: Option<i64>,
    pub gold_change: Option<i64>,
    pub change: Option<i64>,
    pub defeated: Option<bool>,
    pub ignored_defeated_target: Option<bool>,
    pub before_actor: Option<Box<Actor>>,
    pub after_actor: Option<Box<Actor>>,
    pub tokens_cleared: BTreeMap<String, i64>,
    pub damage_responses: Vec<DamageResponseTrace>,
    pub callbacks: Vec<DrawCallbackTrace>,
    pub cards: Vec<String>,
    pub drawn: Option<usize>,
    pub reshuffles: Option<usize>,
    pub before_count: Option<i64>,
    pub after_count: Option<i64>,
    pub overflow: Option<i64>,
    pub face: Option<i64>,
    pub previous_face: Option<i64>,
    pub id: Option<u64>,
    pub trigger: Option<String>,
    pub option: Option<usize>,
    pub waiting: Option<bool>,
    pub matched: Option<bool>,
    pub eligible: Option<bool>,
    pub applied: Option<bool>,
    pub minimum: Option<usize>,
    pub maximum: Option<usize>,
    pub candidates: Vec<String>,
    pub scope: Option<String>,
    pub zone: Option<String>,
    pub automatic: Option<bool>,
    pub hp_loss_prevention: Option<Box<HpLossPrevention>>,
    pub targets: Vec<String>,
    pub metadata: Option<serde_json::Value>,
}

impl TraceEvent {
    pub fn new(op: impl Into<String>) -> Self {
        Self {
            op: op.into(),
            ..Self::default()
        }
    }
}

/// Outcome of `Program::run` / `Program::preview_transition` / `Reactions` / `Choices`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum TransitionResult {
    Ok {
        state: State,
        trace: Vec<TraceEvent>,
    },
    Chance {
        state: State,
        trace: Vec<TraceEvent>,
        blocked_effect: BlockedEffect,
    },
}

/// Public preview result returned by `Program::preview` / `Reactions::preview` / `Choices::preview`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum PreviewResult {
    Resolved {
        state: State,
        trace: Vec<TraceEvent>,
    },
    RequiresChoice {
        state: State,
        trace: Vec<TraceEvent>,
    },
    RequiresChance {
        state: State,
        trace: Vec<TraceEvent>,
        blocked_effect: BlockedEffect,
    },
}

/// Shared six-sided round die utilities (`Spire.Die`).
pub struct DieOps;

impl DieOps {
    pub fn roll(rng: Rng) -> (Die, Rng) {
        let mut next_rng = rng;
        let value = next_rng.random();
        let face = ((value * 6.0) as i64) + 1;
        (
            Die {
                initial: Some(face),
                face: Some(face),
                locked: false,
                pending: None,
            },
            next_rng,
        )
    }

    pub fn lock(die: &Die) -> Result<Die, String> {
        match die.face {
            Some(face) if (1..=6).contains(&face) && !die.locked && die.pending.is_none() => {
                Ok(Die {
                    initial: die.initial,
                    face: Some(face),
                    locked: true,
                    pending: None,
                })
            }
            _ => Err("cannot lock die in current state".to_owned()),
        }
    }

    pub fn outcomes() -> Vec<DieOutcome> {
        (1..=6)
            .map(|face| DieOutcome {
                face,
                weight: 1,
                total_weight: 6,
            })
            .collect()
    }
}

/// Bounded Strength, Weak, and Vulnerable status resolution (`Spire.Status`).
pub struct StatusOps;

impl StatusOps {
    pub fn resolve(
        mut state: State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let trace = Self::resolve_mut(&mut state, effect, host)?;
        Ok((state, *trace))
    }

    #[inline(never)]
    fn resolve_mut(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        let (resource, direction) = match effect.op.as_str() {
            "gain_strength" => ("strength", 1i64),
            "lose_strength" => ("strength", -1i64),
            "apply_weak" => ("weak", 1i64),
            "remove_weak" => ("weak", -1i64),
            "apply_vulnerable" => ("vulnerable", 1i64),
            "remove_vulnerable" => ("vulnerable", -1i64),
            other => return Err(format!("unknown status op: {other}")),
        };
        if effect.amount.unit != resource {
            return Err("incompatible status quantity".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let old = match resource {
            "strength" => before.strength,
            "weak" => before.weak,
            "vulnerable" => before.vulnerable,
            _ => unreachable!(),
        };
        let ignored = before.hp == 0 && direction > 0;
        let blocked =
            resource == "weak" && direction > 0 && host.blocks_gain(state, target_id, "weak")?;
        let cap = Status::cap(resource)?;
        let value = if ignored || blocked {
            old
        } else {
            cap.min((old + direction * amount).max(0))
        };

        let mut after_actor = before.clone();
        match resource {
            "strength" => after_actor.strength = value,
            "weak" => after_actor.weak = value,
            "vulnerable" => after_actor.vulnerable = value,
            _ => unreachable!(),
        }

        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new(&effect.op));
        trace.target = Some(target_id.to_owned());
        trace.resource = Some(resource.to_owned());
        trace.amount = Some(amount);
        trace.change = Some(value - old);
        trace.ignored_defeated_target = Some(ignored);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }
}

#[inline(never)]
fn host_resolve_draw(
    state: Box<State>,
    effect: &Effect,
    catalog: Option<&Catalog>,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Box<TraceEvent>), String> {
    match host.resolve_draw(*state, effect, catalog) {
        Ok((next, trace)) => Ok((Box::new(next), Box::new(trace))),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_apply_poison(
    state: Box<State>,
    effect: &Effect,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Box<TraceEvent>), String> {
    match host.apply_poison(*state, effect) {
        Ok((next, trace)) => Ok((Box::new(next), Box::new(trace))),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_enemy_arrival_reserve(
    state: Box<State>,
    consequence: &TraceEvent,
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match host.enemy_arrival_reserve(*state, consequence) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_enemy_regrowth_reserve(
    state: Box<State>,
    consequence: &TraceEvent,
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match host.enemy_regrowth_reserve(*state, consequence) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_retire_defeated(
    state: Box<State>,
    consequence: &TraceEvent,
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match host.retire_defeated(*state, consequence) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_enemy_recovery_attempt(
    state: Box<State>,
    target: &str,
    actor: Actor,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Actor, Option<EnemyRecoveryTrace>), String> {
    match host.enemy_recovery_attempt(*state, target, actor) {
        Ok((next, after, recovery)) => Ok((Box::new(next), after, recovery)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_revive(
    state: Box<State>,
    target: &str,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Option<LethalRevival>), String> {
    match host.revive(*state, target) {
        Ok((next, revival)) => Ok((Box::new(next), revival)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_remove_power(
    state: Box<State>,
    target: &str,
    power: &crate::catalog::Power,
    stacks: i64,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Box<TraceEvent>), String> {
    match host.remove_power(*state, target, power, stacks) {
        Ok((next, trace)) => Ok((Box::new(next), Box::new(trace))),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_reselect_die(state: Box<State>, host: &dyn RuleHost) -> Result<Box<State>, String> {
    match host.reselect_die(*state) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_move_card(
    state: Box<State>,
    owner: &str,
    copy: &str,
    from: &str,
    to: &str,
    reason: &str,
    catalog: Option<&Catalog>,
    host: &dyn RuleHost,
) -> Result<(Box<State>, Box<TraceEvent>), String> {
    match host.move_card(*state, owner, copy, from, to, reason, catalog) {
        Ok((next, trace)) => Ok((Box::new(next), Box::new(trace))),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn host_card_history_record(
    state: Box<State>,
    owner: &str,
    copy: Option<&str>,
    card: &crate::catalog::Card,
    energy_paid: i64,
    fixed_zero: bool,
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match host.card_history_record(*state, owner, copy, card, energy_paid, fixed_zero) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn reactions_record_all(
    state: Box<State>,
    events: &[Event],
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match Reactions::record_all(*state, events, host) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn reactions_record_window(
    state: Box<State>,
    events: &[Event],
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match Reactions::record_window(*state, events, host) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn reactions_record(
    state: Box<State>,
    event: &Event,
    host: &dyn RuleHost,
) -> Result<Box<State>, String> {
    match Reactions::record(*state, event, host) {
        Ok(next) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

#[inline(never)]
fn reactions_schedule(
    state: Box<State>,
    trigger: crate::ast::Trigger,
) -> Result<Box<State>, String> {
    match Reactions::schedule(*state, trigger) {
        Ok((next, _)) => Ok(Box::new(next)),
        Err(e) => Err(e),
    }
}

/// Atomic effect resolver (`Spire.Resolver`).
pub struct Resolver;

impl Resolver {
    pub fn resolve(
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let (next, consequence) = Self::resolve_boxed(Box::new(state), effect, catalog, host)?;
        Ok((*next, *consequence))
    }

    #[inline(never)]
    fn resolve_boxed(
        state: Box<State>,
        effect: &Effect,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        let (mut next, consequence) = if effect.op == "draw" {
            host_resolve_draw(state, effect, catalog, host)?
        } else {
            Self::apply_effect_boxed(state, effect, host)?
        };

        next = host_enemy_arrival_reserve(next, &consequence, host)?;
        next = host_enemy_regrowth_reserve(next, &consequence, host)?;
        let events = Event::from_consequence(&consequence)?;
        next = reactions_record_all(next, &events, host)?;
        next = host_retire_defeated(next, &consequence, host)?;
        Ok((next, consequence))
    }

    pub fn resolve_batch(
        state: State,
        effects: &[Effect],
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (next, results) = Self::resolve_batch_boxed(Box::new(state), effects, host)?;
        Ok((*next, results))
    }

    #[inline(never)]
    fn resolve_batch_boxed(
        mut state: Box<State>,
        effects: &[Effect],
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>), String> {
        for effect in effects {
            if matches!(effect.op.as_str(), "draw" | "roll_die" | "reroll_enemy_die") {
                return Err("resource batches cannot contain draw or random effects".to_owned());
            }
        }

        let mut results = Vec::with_capacity(effects.len());
        for effect in effects {
            let (after_effect, result) = Self::apply_effect_boxed(state, effect, host)?;
            let mut next = host_enemy_arrival_reserve(after_effect, &result, host)?;
            next = host_enemy_regrowth_reserve(next, &result, host)?;
            state = next;
            results.push(*result);
        }

        let mut events = Vec::new();
        for res in &results {
            events.extend(Event::from_consequence(res)?);
        }
        if !events.is_empty() {
            state = reactions_record_window(state, &events, host)?;
        }
        for res in &results {
            state = host_retire_defeated(state, res, host)?;
        }
        Ok((state, results))
    }

    pub fn uncertain(state: &State, effect: &Effect, host: &dyn RuleHost) -> Result<bool, String> {
        match effect.op.as_str() {
            "roll_die" => {
                let target = resolve_effect_target(&effect.target)?;
                let _ = state.actor(target)?;
                if state.die.locked {
                    return Err("the round die is locked".to_owned());
                }
                Ok(true)
            }
            "reroll_enemy_die" => {
                let target = resolve_effect_target(&effect.target)?;
                let _ = state.actor(target)?;
                if !state.die.locked {
                    return Err("enemy die reroll requires a locked round die".to_owned());
                }
                Ok(true)
            }
            "draw" => host.draw_uncertain(state, effect),
            _ => Ok(false),
        }
    }

    pub fn chance(effect: &Effect) -> BlockedEffect {
        let mut blocked = BlockedEffect {
            op: effect.op.clone(),
            ..BlockedEffect::default()
        };
        if let EffectTarget::Target(Target::Id(id)) = &effect.target {
            blocked.target = Some(id.clone());
        }
        if let QuantityExpr::Literal(n) = effect.amount.expression {
            blocked.amount = Some(n);
        }
        if matches!(effect.op.as_str(), "roll_die" | "reroll_enemy_die") {
            blocked.outcomes = Some(DieOps::outcomes());
        }
        blocked
    }

    #[inline(never)]
    fn apply_effect_boxed(
        mut state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        match effect.op.as_str() {
            "damage" => Self::apply_damage(state, effect, host),
            "apply_poison" => Self::apply_poison_effect(state, effect, host),
            "defeat_if_hp_at_most" => Self::apply_defeat_if_hp_at_most(state, effect, host),
            "gain_block" => {
                let trace = Self::apply_gain_block(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "lose_block" => {
                let trace = Self::apply_lose_block(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "lose_hp" => Self::apply_lose_hp(state, effect, host),
            "gain_gold" | "lose_gold" => {
                let trace = Self::apply_gold(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "heal" => {
                let trace = Self::apply_heal(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "gain_miracles" | "spend_miracles" => {
                let trace = Self::apply_miracles(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "gain_energy" | "spend_energy" | "lose_energy" => {
                let trace = Self::apply_energy(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "gain_strength" | "lose_strength" | "apply_weak" | "remove_weak"
            | "apply_vulnerable" | "remove_vulnerable" => {
                let trace = StatusOps::resolve_mut(&mut state, effect, host)?;
                Ok((state, trace))
            }
            "roll_die" => {
                let trace = Self::apply_roll_die(&mut state, effect)?;
                Ok((state, trace))
            }
            "reroll_enemy_die" => Self::apply_reroll_enemy_die(state, effect, host),
            other => Err(format!("unknown effect op: {other}")),
        }
    }

    #[inline(never)]
    fn apply_damage(
        mut state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        if effect.amount.unit != "damage" {
            return Err("damage effect requires damage unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let mut amount = eval_quantity(&effect.amount, &state, None, host)?;
        if let Some(source) = &effect.source {
            let source_id = resolve_target_id(source)?;
            amount = host.limit_outgoing_damage(&state, source_id, amount)?;
        }
        let blocked = before.block.min(amount);
        let (next_state, mut after_actor, hp_lost, prevention) =
            Self::lose_hp_boxed(state, target_id, &before, amount - blocked, host)?;
        state = next_state;
        after_actor.block = before.block - blocked;
        let cleared = finish_hp_change_with_poison(&state, target_id, &before, &mut after_actor);
        state.put_actor(target_id, after_actor.clone())?;

        let mut consequence = Box::new(TraceEvent::new("damage"));
        consequence.target = Some(target_id.to_owned());
        if let Some(source) = &effect.source {
            consequence.source = Some(resolve_target_id(source)?.to_owned());
        }
        consequence.amount = Some(amount);
        consequence.block_consumed = Some(blocked);
        consequence.tokens_cleared = cleared;
        consequence.hp_lost = Some(hp_lost);
        consequence.defeated = Some(before.hp > 0 && after_actor.hp == 0);
        consequence.before_actor = Some(Box::new(before));
        consequence.after_actor = Some(Box::new(after_actor));

        let (state_after_resp, mut consequence) =
            Self::block_after_damage_boxed(state, consequence, host)?;
        add_hp_loss_response(&mut consequence, prevention);
        Ok((state_after_resp, consequence))
    }

    #[inline(never)]
    fn apply_poison_effect(
        state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        if effect.amount.unit != "poison" {
            return Err("apply_poison requires poison unit".to_owned());
        }
        host_apply_poison(state, effect, host)
    }

    #[inline(never)]
    fn apply_defeat_if_hp_at_most(
        state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        if effect.amount.unit != "hp" {
            return Err("defeat_if_hp_at_most requires hp unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        if before.role != ActorRole::Enemy {
            return Err("threshold defeat targets enemies".to_owned());
        }
        let threshold = eval_quantity(&effect.amount, &state, None, host)?;
        let lethal = before.hp > 0 && before.hp <= threshold;
        let (mut next_state, mut after_actor, recovery) = if lethal {
            let mut at_zero = before.clone();
            at_zero.hp = 0;
            host_enemy_recovery_attempt(state, target_id, at_zero, host)?
        } else {
            (state, before.clone(), None)
        };
        let cleared =
            finish_hp_change_with_poison(&next_state, target_id, &before, &mut after_actor);
        next_state.put_actor(target_id, after_actor.clone())?;

        let mut result = Box::new(TraceEvent::new("defeat_if_hp_at_most"));
        result.target = Some(target_id.to_owned());
        result.threshold = Some(threshold);
        result.defeated = Some(lethal && after_actor.hp == 0);
        result.hp_removed = Some(if lethal { before.hp } else { 0 });
        result.hp_lost = Some(0);
        result.block_consumed = Some(0);
        result.tokens_cleared = cleared;
        result.before_actor = Some(Box::new(before));
        result.after_actor = Some(Box::new(after_actor));
        add_hp_loss_response(&mut result, recovery.map(HpLossPrevention::Recovered));
        Ok((next_state, result))
    }

    #[inline(never)]
    fn apply_gain_block(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "block" {
            return Err("gain_block requires block unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let ignored = before.role == ActorRole::Enemy && before.hp == 0;
        let block = if ignored {
            before.block
        } else if before.role == ActorRole::Player {
            Actor::PLAYER_BLOCK_CAP.min(before.block + amount)
        } else {
            before.block + amount
        };
        let mut after_actor = before.clone();
        after_actor.block = block;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new("gain_block"));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(amount);
        trace.block_gained = Some(block - before.block);
        trace.ignored_defeated_target = Some(ignored);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_lose_block(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "block" {
            return Err("lose_block requires block unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let lost = before.block.min(amount);
        let mut after_actor = before.clone();
        after_actor.block = before.block - lost;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new("lose_block"));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(amount);
        trace.block_lost = Some(lost);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_lose_hp(
        state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        if effect.amount.unit != "hp" {
            return Err("lose_hp requires hp unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, &state, None, host)?;
        let (mut next_state, mut after_actor, hp_lost, prevention) =
            Self::lose_hp_boxed(state, target_id, &before, amount, host)?;
        let cleared =
            finish_hp_change_with_poison(&next_state, target_id, &before, &mut after_actor);
        next_state.put_actor(target_id, after_actor.clone())?;

        let mut consequence = Box::new(TraceEvent::new("lose_hp"));
        consequence.target = Some(target_id.to_owned());
        consequence.amount = Some(amount);
        consequence.hp_lost = Some(hp_lost);
        consequence.block_consumed = Some(0);
        consequence.tokens_cleared = cleared;
        consequence.defeated = Some(before.hp > 0 && after_actor.hp == 0);
        consequence.before_actor = Some(Box::new(before));
        consequence.after_actor = Some(Box::new(after_actor));
        add_hp_loss_response(&mut consequence, prevention);
        Ok((next_state, consequence))
    }

    #[inline(never)]
    fn apply_gold(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "gold" {
            return Err("gold effect requires gold unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        if before.role != ActorRole::Player {
            return Err("only players can gain Gold".to_owned());
        }
        let requested = eval_quantity(&effect.amount, state, None, host)?;
        let delta = if effect.op == "gain_gold" {
            if host.blocks_gain(state, target_id, "gold")? {
                0
            } else {
                (Actor::GOLD_CAP - before.gold).min(requested)
            }
        } else {
            -before.gold.min(requested)
        };
        let mut after_actor = before.clone();
        after_actor.gold = before.gold + delta;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new(&effect.op));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(requested);
        trace.gold_change = Some(delta);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_heal(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "hp" {
            return Err("heal requires hp unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let hp = before.max_hp.min(before.hp + amount);
        let mut after_actor = before.clone();
        after_actor.hp = hp;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new("heal"));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(amount);
        trace.hp_gained = Some(hp - before.hp);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_miracles(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "count" {
            return Err("miracles effect requires count unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        if before.role != ActorRole::Player {
            return Err("only players hold Miracles".to_owned());
        }
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let count = if effect.op == "gain_miracles" {
            Actor::MIRACLE_CAP.min(before.miracles + amount)
        } else if amount <= before.miracles {
            before.miracles - amount
        } else {
            return Err("insufficient Miracles".to_owned());
        };
        let mut after_actor = before.clone();
        after_actor.miracles = count;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new(&effect.op));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(amount);
        trace.change = Some(count - before.miracles);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_energy(
        state: &mut State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<Box<TraceEvent>, String> {
        if effect.amount.unit != "energy" {
            return Err("energy effect requires energy unit".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let before = state.actor(target_id)?.clone();
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let energy = match effect.op.as_str() {
            "gain_energy" => Actor::ENERGY_CAP.min(before.energy + amount),
            "lose_energy" => (before.energy - amount).max(0),
            "spend_energy" if before.energy >= amount => before.energy - amount,
            "spend_energy" => return Err("insufficient Energy for payment".to_owned()),
            _ => unreachable!(),
        };
        let mut after_actor = before.clone();
        after_actor.energy = energy;
        state.put_actor(target_id, after_actor.clone())?;

        let mut trace = Box::new(TraceEvent::new(&effect.op));
        trace.target = Some(target_id.to_owned());
        trace.amount = Some(amount);
        trace.energy_change = Some(energy - before.energy);
        trace.before_actor = Some(Box::new(before));
        trace.after_actor = Some(Box::new(after_actor));
        Ok(trace)
    }

    #[inline(never)]
    fn apply_roll_die(state: &mut State, effect: &Effect) -> Result<Box<TraceEvent>, String> {
        if !matches!(effect.amount.expression, QuantityExpr::Literal(6)) {
            return Err("roll_die requires literal 6".to_owned());
        }
        let target_id = resolve_effect_target(&effect.target)?;
        let _ = state.actor(target_id)?;
        if state.die.locked {
            return Err("the round die is locked".to_owned());
        }
        let (die, rng) = DieOps::roll(state.rng);
        let face = die.face;
        state.die = die;
        state.rng = rng;

        let mut trace = Box::new(TraceEvent::new("roll_die"));
        trace.target = Some(target_id.to_owned());
        trace.face = face;
        Ok(trace)
    }

    #[inline(never)]
    fn apply_reroll_enemy_die(
        mut state: Box<State>,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        let target_id = resolve_effect_target(&effect.target)?;
        let _ = state.actor(target_id)?;
        if !state.die.locked {
            return Err("enemy die reroll requires a locked round die".to_owned());
        }
        let prev_face = state.die.face;
        let (rolled, rng) = DieOps::roll(state.rng);
        state.die.face = rolled.face;
        state.rng = rng;
        state = host_reselect_die(state, host)?;

        let mut trace = Box::new(TraceEvent::new("reroll_enemy_die"));
        trace.target = Some(target_id.to_owned());
        trace.previous_face = prev_face;
        trace.face = state.die.face;
        Ok((state, trace))
    }

    #[inline(never)]
    fn lose_hp_boxed(
        state: Box<State>,
        target: &str,
        before: &Actor,
        amount: i64,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Actor, i64, Option<HpLossPrevention>), String> {
        let floor = host.hp_floor(&state, target)?;
        let allowed = amount.min((before.hp - floor).max(0));
        let mut after_actor = before.clone();
        let lost = after_actor.lose_hp(allowed)?;
        let (state, guard_prevention) = HpLossGuardOps::prevent_boxed(state, target, lost, host)?;

        if let Some(guard) = guard_prevention {
            return Ok((state, before.clone(), 0, Some(guard)));
        }

        if before.role == ActorRole::Player && lost > 0 && after_actor.hp == 0 {
            let (next, revival) = host_revive(state, target, host)?;
            if let Some(revival) = revival {
                after_actor.hp = revival.restored_hp;
                return Ok((
                    next,
                    after_actor,
                    lost,
                    Some(HpLossPrevention::Revived(revival)),
                ));
            }
            return Ok((next, after_actor, lost, None));
        }

        if before.role == ActorRole::Enemy && lost > 0 && after_actor.hp == 0 {
            let (next, actor, recovery) =
                host_enemy_recovery_attempt(state, target, after_actor, host)?;
            return Ok((next, actor, lost, recovery.map(HpLossPrevention::Recovered)));
        }

        let floor_prevention = if floor > 0 && allowed < amount.min(before.hp) {
            Some(HpLossPrevention::HpFloor(floor))
        } else {
            None
        };
        Ok((state, after_actor, lost, floor_prevention))
    }

    #[inline(never)]
    fn block_after_damage_boxed(
        mut state: Box<State>,
        mut damage: Box<TraceEvent>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        let lost = damage.hp_lost.unwrap_or(0);
        let after_hp = damage.after_actor.as_ref().map_or(0, |a| a.hp);
        if lost <= 0 || after_hp <= 0 {
            return Ok((state, damage));
        }
        let target_id = damage
            .target
            .as_deref()
            .ok_or_else(|| "damage missing target".to_owned())?
            .to_owned();
        let responses = host.damage_block_responses(&state, &target_id)?;
        for (power, stacks, block_qty) in responses {
            let (s1, consumed) = host_remove_power(state, &target_id, &power, stacks, host)?;
            let gain_block = Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id(target_id.clone())),
                amount: block_qty,
                source: None,
            };
            let (s2, gained) = Self::apply_effect_boxed(s1, &gain_block, host)?;
            state = s2;
            damage.damage_responses.push(DamageResponseTrace {
                consumed,
                block: gained,
            });
        }
        Ok((state, damage))
    }
}

fn resolve_effect_target(target: &EffectTarget) -> Result<&str, String> {
    match target {
        EffectTarget::Target(t) => resolve_target_id(t),
        EffectTarget::Selection(_) => {
            Err("effect selection must be expanded before atomic resolution".to_owned())
        }
    }
}

fn finish_hp_change_with_poison(
    state: &State,
    target: &str,
    before: &Actor,
    after_actor: &mut Actor,
) -> BTreeMap<String, i64> {
    let (block, strength, weak, vulnerable) = after_actor.finish_hp_change(before.hp);
    let mut cleared = BTreeMap::from([
        ("block".to_owned(), block),
        ("strength".to_owned(), strength),
        ("weak".to_owned(), weak),
        ("vulnerable".to_owned(), vulnerable),
    ]);
    if after_actor.hp == 0 {
        let poison_n = state.poison.get(target).copied().unwrap_or(0);
        if poison_n > 0 {
            cleared.insert("poison".to_owned(), poison_n);
        }
    }
    cleared
}

fn add_hp_loss_response(consequence: &mut TraceEvent, prevention: Option<HpLossPrevention>) {
    if let Some(prev) = prevention {
        consequence.hp_loss_prevention = Some(Box::new(prev));
    }
}

/// Applies `Spire.HpLossCap` to a player (`Spire.HpLossCap.apply/4`).
pub fn apply_hp_loss_cap(
    mut state: State,
    owner: &str,
    cap: &HpLossCap,
    stacks: i64,
    host: &dyn EvalHost,
) -> Result<State, String> {
    let actor = state.actor(owner)?.clone();
    if actor.role != ActorRole::Player {
        return Err("HP-loss budgets require a player".to_owned());
    }
    let bound_targets = bind_quantity_targets(&cap.limit, &Bindings::with_self(owner))?;
    let ctx = PlayContext {
        power_stacks: Some(stacks),
        ..PlayContext::default()
    };
    let bound = bind_quantity_play(&bound_targets, &ctx)?;
    let limit_val = eval_quantity(&bound, &state, None, host)?;
    let remaining = (limit_val - actor.hp_lost_this_turn).max(0);
    let tightened = match actor.hp_loss_cap_remaining {
        Some(prev) => remaining.min(prev),
        None => remaining,
    };
    let mut next_actor = actor;
    next_actor.hp_loss_cap_remaining = Some(tightened);
    state.put_actor(owner, next_actor)?;
    Ok(state)
}

/// Finite HP-loss prevention held by an individual physical Power card (`Spire.HpLossGuard`).
pub struct HpLossGuardOps;

impl HpLossGuardOps {
    pub fn bind_targets(rule: &HpLossGuard, bindings: &Bindings) -> Result<HpLossGuard, String> {
        Ok(HpLossGuard {
            owner: crate::eval::bind_target(&rule.owner, bindings)?,
            card: crate::eval::bind_card_ref(&rule.card, bindings)?,
            count: bind_quantity_targets(&rule.count, bindings)?,
        })
    }

    pub fn bind_event(rule: &HpLossGuard, amount: &Quantity) -> Result<HpLossGuard, String> {
        Ok(HpLossGuard {
            owner: rule.owner.clone(),
            card: rule.card.clone(),
            count: crate::eval::bind_quantity_event(&rule.count, amount)?,
        })
    }

    pub fn bind_context(rule: &HpLossGuard, ctx: &PlayContext) -> Result<HpLossGuard, String> {
        Ok(HpLossGuard {
            owner: rule.owner.clone(),
            card: rule.card.clone(),
            count: bind_quantity_play(&rule.count, ctx)?,
        })
    }

    pub fn install(
        mut state: State,
        rule: &HpLossGuard,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let card = crate::eval::resolve_card_copy(&rule.card)?;
        let remaining = eval_quantity(&rule.count, &state, catalog, host)?;
        let zones = state.zones(owner)?;
        let guards = state.hp_loss_guards.get(owner).cloned().unwrap_or_default();
        if state.actor(owner)?.role != ActorRole::Player
            || !zones.playing.iter().any(|c| c == card)
            || remaining <= 0
            || guards.iter().any(|g| g.card == card)
        {
            return Err("HP-loss guard requires a unique playing Power".to_owned());
        }
        let mut next_guards = guards;
        next_guards.push(crate::types::HpLossGuardEntry {
            card: card.to_owned(),
            remaining,
        });
        state.hp_loss_guards.insert(owner.to_owned(), next_guards);

        let mut trace = TraceEvent::new("guard_hp_loss");
        trace.owner = Some(owner.to_owned());
        trace.card = Some(card.to_owned());
        trace.amount = Some(remaining);
        Ok((state, trace))
    }

    pub fn prevent(
        state: State,
        owner: &str,
        loss: i64,
        host: &dyn RuleHost,
    ) -> Result<(State, Option<HpLossPrevention>), String> {
        let (next, prev) = Self::prevent_boxed(Box::new(state), owner, loss, host)?;
        Ok((*next, prev))
    }

    #[inline(never)]
    fn prevent_boxed(
        mut state: Box<State>,
        owner: &str,
        loss: i64,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Option<HpLossPrevention>), String> {
        if loss == 0 {
            return Ok((state, None));
        }
        let Some(mut guards) = state.hp_loss_guards.remove(owner) else {
            return Ok((state, None));
        };
        if guards.is_empty() {
            return Ok((state, None));
        }
        let mut guard = guards.remove(0);
        if guard.remaining == 1 {
            if !guards.is_empty() {
                state.hp_loss_guards.insert(owner.to_owned(), guards);
            }
            let from = if state.zones(owner)?.playing.contains(&guard.card) {
                "playing"
            } else {
                "powers"
            };
            let (next, movement) = host_move_card(
                state,
                owner,
                &guard.card,
                from,
                "exhaust",
                "effect",
                None,
                host,
            )?;
            Ok((
                next,
                Some(HpLossPrevention::Guard {
                    card: guard.card,
                    prevented: loss,
                    remaining: 0,
                    movement: Some(movement),
                }),
            ))
        } else {
            guard.remaining -= 1;
            let remaining = guard.remaining;
            let card = guard.card.clone();
            guards.insert(0, guard);
            state.hp_loss_guards.insert(owner.to_owned(), guards);
            Ok((
                state,
                Some(HpLossPrevention::Guard {
                    card,
                    prevented: loss,
                    remaining,
                    movement: None,
                }),
            ))
        }
    }
}

/// Hit modifier evaluation (`Spire.HitBonus.evaluate/2`).
pub fn eval_hit_bonus(
    bonus: &HitBonus,
    state: &State,
    catalog: Option<&Catalog>,
    host: &dyn EvalHost,
) -> Result<i64, String> {
    if eval_condition(&bonus.condition, state, catalog, host)? {
        eval_quantity(&bonus.amount, state, catalog, host)
    } else {
        Ok(0)
    }
}

/// Active card/attack play stack (`Spire.AttackPlay`).
pub struct AttackPlay;

impl AttackPlay {
    pub fn enter(
        mut state: State,
        owner: impl Into<String>,
        copy: Option<String>,
        kind: impl Into<String>,
    ) -> State {
        Self::enter_mut(&mut state, owner, copy, kind);
        state
    }

    fn enter_mut(
        state: &mut State,
        owner: impl Into<String>,
        copy: Option<String>,
        kind: impl Into<String>,
    ) {
        let entry = PlayStackEntry {
            owner: owner.into(),
            copy,
            kind: kind.into(),
            retaliations: BTreeMap::new(),
        };
        state.play_stack.insert(0, entry);
    }

    pub fn leave(
        state: State,
        owner: &str,
        copy: Option<&str>,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        let next = Self::leave_boxed(Box::new(state), owner, copy, host)?;
        Ok(*next)
    }

    #[inline(never)]
    fn leave_boxed(
        mut state: Box<State>,
        owner: &str,
        copy: Option<&str>,
        host: &dyn RuleHost,
    ) -> Result<Box<State>, String> {
        if state.play_stack.is_empty() {
            return Ok(state);
        }
        let top = &state.play_stack[0];
        if top.owner != owner || top.copy.as_deref() != copy {
            return Err("card and Attack windows must close in order".to_owned());
        }
        let entry = state.play_stack.remove(0);
        if state.outcome() == Outcome::Ongoing {
            for (_target, amount) in entry.retaliations {
                let body = Rule::Effect(Effect {
                    op: "damage".to_owned(),
                    target: EffectTarget::Target(Target::Id(owner.to_owned())),
                    amount: Quantity::literal("damage", amount),
                    source: None,
                });
                let trigger = simple_trigger(
                    EventType::AttackPlayed,
                    RuntimeRule::Ast(body),
                    Some(Target::Id(owner.to_owned())),
                    copy.map(|c| CardRef::Copy(c.to_owned())),
                );
                state = reactions_schedule(state, trigger)?;
            }
        }
        let _ = host;
        Ok(state)
    }

    pub fn active(state: &State, owner: &str) -> bool {
        matches!(
            state.play_stack.first(),
            Some(entry) if entry.owner == owner && entry.kind == "attack"
        )
    }

    pub fn target(
        mut state: State,
        owner: &str,
        targets: &[String],
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        Self::target_mut(&mut state, owner, targets, host)?;
        Ok(state)
    }

    #[inline(never)]
    fn target_mut(
        state: &mut State,
        owner: &str,
        targets: &[String],
        host: &dyn RuleHost,
    ) -> Result<(), String> {
        let is_active = Self::active(state, owner);
        if !is_active {
            return Ok(());
        }
        let mut to_record = Vec::new();
        for id in targets {
            if let Ok(actor) = state.actor(id) {
                if actor.role == ActorRole::Enemy && actor.hp > 0 {
                    let amount = host.attack_retaliation(state, id)?;
                    if amount > 0 {
                        to_record.push((id.clone(), amount));
                    }
                }
            }
        }
        if let Some(entry) = state.play_stack.first_mut() {
            for (id, amount) in to_record {
                entry.retaliations.entry(id).or_insert(amount);
            }
        }
        Ok(())
    }
}

/// Options for `Hits::resolve`.
#[derive(Debug, Clone, Copy)]
pub struct HitsOptions<'a> {
    pub combat: bool,
    pub kind: &'a str,
    pub cleanup: bool,
    pub catalog: Option<&'a Catalog>,
    pub modifiers: Option<&'a SelectedHitsModifiers>,
    pub vulnerability: Option<&'a BTreeMap<String, bool>>,
}

impl<'a> Default for HitsOptions<'a> {
    fn default() -> Self {
        Self {
            combat: false,
            kind: "ordinary",
            cleanup: true,
            catalog: None,
            modifiers: None,
            vulnerability: None,
        }
    }
}

/// One hit group (`Spire.Hits`): shared attack modifiers and once-per-action status consumption.
pub struct Hits;

impl Hits {
    pub const WEAK_PENALTY: i64 = 1;
    pub const VULNERABILITY_MULTIPLIER: i64 = 2;

    pub fn capture_modifiers(
        state: &State,
        source: &str,
        kind: &str,
        host: &dyn RuleHost,
    ) -> Result<SelectedHitsModifiers, String> {
        let attacker = state.actor(source)?;
        let stance_bonus = if attacker.role == ActorRole::Player {
            state.stance(source)?.hit_bonus()
        } else {
            0
        };
        Ok(SelectedHitsModifiers {
            strength: attacker.strength,
            weak: attacker.weak > 0,
            stance_bonus,
            power_bonus: host.hit_bonus(state, source, kind, None)?,
        })
    }

    pub fn resolve(
        state: State,
        source: &str,
        targets: &HitTargets,
        amounts: &[Quantity],
        count: &Quantity,
        options: HitsOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (next, trace) = Self::resolve_boxed(
            Box::new(state),
            source,
            targets,
            amounts,
            count,
            options,
            host,
        )?;
        Ok((*next, trace))
    }

    #[inline(never)]
    fn resolve_boxed(
        mut state: Box<State>,
        source: &str,
        targets: &HitTargets,
        amounts: &[Quantity],
        count: &Quantity,
        options: HitsOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>), String> {
        let (area, target_ids): (bool, Vec<String>) = match targets {
            HitTargets::Selection(sel) => (true, resolve_enemy_selection(&state, sel, host)?),
            HitTargets::Targets(ts) => (
                false,
                ts.iter()
                    .map(|t| resolve_target_id(t).map(str::to_owned))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
        };

        if state.actor(source)?.hp == 0 {
            return Err("a dead actor cannot attack".to_owned());
        }
        let attack = AttackPlay::active(&state, source);
        AttackPlay::target_mut(&mut state, source, &target_ids, host)?;

        let modifiers = match options.modifiers {
            Some(m) => m.clone(),
            None => Self::capture_modifiers(&state, source, options.kind, host)?,
        };
        let count_val = eval_quantity(count, &state, options.catalog, host)?;
        let values = amounts
            .iter()
            .map(|a| eval_quantity(a, &state, options.catalog, host))
            .collect::<Result<Vec<_>, _>>()?;

        let vulnerability: BTreeMap<String, bool> = match options.vulnerability {
            Some(v) => v.clone(),
            None => {
                let mut map = BTreeMap::new();
                for id in &target_ids {
                    map.insert(id.clone(), state.actor(id)?.vulnerable > 0);
                }
                map
            }
        };

        let waves: Vec<Vec<String>> = if area {
            vec![target_ids.clone()]
        } else {
            target_ids.iter().map(|t| vec![t.clone()]).collect()
        };

        let mut affected: BTreeSet<String> = if count_val == 0 {
            target_ids
                .iter()
                .filter(|id| state.actor(id).is_ok_and(|a| a.hp > 0))
                .cloned()
                .collect()
        } else {
            BTreeSet::new()
        };

        let mut trace = Vec::new();
        'outer: for _ in 0..count_val {
            for &base in &values {
                for wave in &waves {
                    if options.combat && state.outcome() != Outcome::Ongoing {
                        break 'outer;
                    }
                    state = Self::resolve_wave(
                        state,
                        source,
                        wave,
                        base,
                        area,
                        attack,
                        &modifiers,
                        &vulnerability,
                        options,
                        host,
                        &mut trace,
                        &mut affected,
                    )?;
                }
            }
        }

        let (next_state, cleanup) = if options.cleanup {
            Self::cleanup_boxed(
                state,
                source,
                modifiers.weak,
                &vulnerability,
                &affected,
                host,
            )?
        } else {
            (state, Vec::new())
        };
        state = next_state;

        if options.cleanup {
            let totals = Self::damage_totals(&trace, BTreeMap::new());
            state = Self::record_attack_damage_boxed(state, source, &totals, host)?;
        }

        trace.extend(cleanup);
        Ok((state, trace))
    }

    #[allow(clippy::too_many_arguments)]
    #[inline(never)]
    fn resolve_wave(
        mut state: Box<State>,
        source: &str,
        wave: &[String],
        base: i64,
        area: bool,
        attack: bool,
        modifiers: &SelectedHitsModifiers,
        vulnerability: &BTreeMap<String, bool>,
        options: HitsOptions<'_>,
        host: &dyn RuleHost,
        trace: &mut Vec<TraceEvent>,
        affected: &mut BTreeSet<String>,
    ) -> Result<Box<State>, String> {
        let living: Vec<String> = wave
            .iter()
            .filter(|id| state.actor(id).is_ok_and(|a| a.hp > 0))
            .cloned()
            .collect();
        if living.is_empty() {
            return Ok(state);
        }

        let mut target_power_bonuses = BTreeMap::new();
        for t in &living {
            target_power_bonuses.insert(
                t.clone(),
                host.hit_bonus(&state, source, options.kind, Some(t))?,
            );
        }

        let mut effects = Vec::with_capacity(living.len());
        for target in &living {
            let target_bonus = host.incoming_hit_bonus(&state, target)?;
            let tpb = target_power_bonuses[target];
            let raw = base
                + modifiers.strength
                + modifiers.stance_bonus
                + modifiers.power_bonus
                + target_bonus
                + tpb;
            let vuln = *vulnerability
                .get(target)
                .ok_or_else(|| format!("missing vulnerability flag for {target}"))?;
            let mod_dmg = Self::modified(raw, modifiers.weak, vuln);
            let limited = host.limit_hit(&state, target, mod_dmg)?;
            effects.push(Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Id(target.clone())),
                amount: Quantity::literal("damage", limited),
                source: Some(Target::Id(source.to_owned())),
            });
        }

        let (next_state, mut results) = if area {
            Resolver::resolve_batch_boxed(state, &effects, host)?
        } else {
            let (s, mut res) = Resolver::resolve_boxed(state, &effects[0], options.catalog, host)?;
            res.reason = Some("hit_group".to_owned());
            (s, vec![*res])
        };
        state = next_state;

        let mut hit_events = Vec::new();
        for res in &results {
            let t = res.target.as_deref().unwrap_or("");
            let amt = res.amount.unwrap_or(0);
            let lost = res.hp_lost.unwrap_or(0);
            hit_events.extend(Event::from_hit(source, t, amt, lost)?);
            if attack {
                hit_events.extend(Event::from_attack_hit(source, t, lost)?);
            }
        }
        state = reactions_record_window(state, &hit_events, host)?;

        for res in &mut results {
            let t = res.target.as_deref().unwrap_or("");
            let tpb = target_power_bonuses.get(t).copied().unwrap_or(0);
            res.op = "hit".to_owned();
            res.kind = Some(options.kind.to_owned());
            res.source = Some(source.to_owned());
            res.base_amount = Some(base);
            res.strength_bonus = Some(modifiers.strength);
            res.stance_bonus = Some(modifiers.stance_bonus);
            res.power_bonus = Some(modifiers.power_bonus + tpb);
            res.attacker_weak = Some(modifiers.weak);
            res.target_vulnerable = vulnerability.get(t).copied();
        }

        trace.extend(results);
        for id in living {
            affected.insert(id);
        }
        Ok(state)
    }

    pub fn damage_totals(
        trace: &[TraceEvent],
        mut totals: BTreeMap<String, i64>,
    ) -> BTreeMap<String, i64> {
        for event in trace {
            if event.op == "hit" {
                let lost = event.hp_lost.unwrap_or(0);
                if lost > 0 {
                    if let Some(target) = &event.target {
                        *totals.entry(target.clone()).or_insert(0) += lost;
                    }
                }
            }
        }
        totals
    }

    pub fn record_attack_damage(
        state: State,
        source: &str,
        totals: &BTreeMap<String, i64>,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        let next = Self::record_attack_damage_boxed(Box::new(state), source, totals, host)?;
        Ok(*next)
    }

    #[inline(never)]
    fn record_attack_damage_boxed(
        state: Box<State>,
        source: &str,
        totals: &BTreeMap<String, i64>,
        host: &dyn RuleHost,
    ) -> Result<Box<State>, String> {
        if totals.is_empty() {
            return Ok(state);
        }
        let mut events = Vec::with_capacity(totals.len());
        for (target, &total) in totals {
            events.push(Event::new(
                EventType::AttackHpDamageDealt,
                source,
                Quantity::literal("hp", total),
                None,
                Some(target.clone()),
            )?);
        }
        reactions_record_window(state, &events, host)
    }

    /// Weak (-1) and Vulnerable (*2) cancel (`*1`, `-0`) when both apply on the same hit.
    pub const fn modified(damage: i64, weak: bool, vulnerable: bool) -> i64 {
        match (weak, vulnerable) {
            (true, true) => damage,
            (true, false) => {
                let d = damage - Self::WEAK_PENALTY;
                if d < 0 {
                    0
                } else {
                    d
                }
            }
            (false, true) => damage * Self::VULNERABILITY_MULTIPLIER,
            (false, false) => damage,
        }
    }

    pub fn cleanup(
        state: State,
        source: &str,
        weak: bool,
        vulnerability: &BTreeMap<String, bool>,
        affected: &BTreeSet<String>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (next, trace) =
            Self::cleanup_boxed(Box::new(state), source, weak, vulnerability, affected, host)?;
        Ok((*next, trace))
    }

    #[inline(never)]
    fn cleanup_boxed(
        mut state: Box<State>,
        source: &str,
        weak: bool,
        vulnerability: &BTreeMap<String, bool>,
        affected: &BTreeSet<String>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>), String> {
        if affected.is_empty() {
            return Ok((state, Vec::new()));
        }
        let mut trace = Vec::new();
        if weak {
            let effect = Effect {
                op: "remove_weak".to_owned(),
                target: EffectTarget::Target(Target::Id(source.to_owned())),
                amount: Quantity::literal("weak", 1),
                source: None,
            };
            let (next, mut res) = Resolver::resolve_boxed(state, &effect, None, host)?;
            state = next;
            res.reason = Some("hit_group".to_owned());
            trace.push(*res);
        }

        for target in affected {
            if vulnerability.get(target).copied().unwrap_or(false) {
                let effect = Effect {
                    op: "remove_vulnerable".to_owned(),
                    target: EffectTarget::Target(Target::Id(target.clone())),
                    amount: Quantity::literal("vulnerable", 1),
                    source: None,
                };
                let (next, mut res) = Resolver::resolve_boxed(state, &effect, None, host)?;
                state = next;
                res.reason = Some("hit_group".to_owned());
                trace.push(*res);
            }
        }
        Ok((state, trace))
    }
}

/// `Spire.SelectedHits` helpers.
pub struct SelectedHitsOps;

impl SelectedHitsOps {
    pub fn bind_targets(rule: &SelectedHits, bindings: &Bindings) -> Result<SelectedHits, String> {
        Ok(SelectedHits {
            op: rule.op.clone(),
            source: crate::eval::bind_target(&rule.source, bindings)?,
            target: match &rule.target {
                Some(t) => Some(crate::eval::bind_target(t, bindings)?),
                None => None,
            },
            amounts: rule
                .amounts
                .iter()
                .map(|a| bind_quantity_targets(a, bindings))
                .collect::<Result<Vec<_>, _>>()?,
            damage_totals: rule.damage_totals.clone(),
            modifiers: rule.modifiers.clone(),
            vulnerability: rule.vulnerability.clone(),
        })
    }

    pub fn bind_event(rule: &SelectedHits, amount: &Quantity) -> Result<SelectedHits, String> {
        Ok(SelectedHits {
            op: rule.op.clone(),
            source: rule.source.clone(),
            target: rule.target.clone(),
            amounts: rule
                .amounts
                .iter()
                .map(|a| crate::eval::bind_quantity_event(a, amount))
                .collect::<Result<Vec<_>, _>>()?,
            damage_totals: rule.damage_totals.clone(),
            modifiers: rule.modifiers.clone(),
            vulnerability: rule.vulnerability.clone(),
        })
    }

    pub fn bind_context(rule: &SelectedHits, ctx: &PlayContext) -> Result<SelectedHits, String> {
        let amounts = if rule.op == "selected_hits" {
            bind_card_hit_amounts(&rule.source, &rule.amounts, "ordinary", ctx)?
        } else {
            rule.amounts
                .iter()
                .map(|a| bind_quantity_play(a, ctx))
                .collect::<Result<Vec<_>, _>>()?
        };
        Ok(SelectedHits {
            op: rule.op.clone(),
            source: rule.source.clone(),
            target: rule.target.clone(),
            amounts,
            damage_totals: rule.damage_totals.clone(),
            modifiers: rule.modifiers.clone(),
            vulnerability: rule.vulnerability.clone(),
        })
    }

    pub fn start(
        state: &State,
        rule: &SelectedHits,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<SelectedHits, String> {
        let source_id = resolve_target_id(&rule.source)?;
        if state.actor(source_id)?.role != ActorRole::Player {
            return Err("selected-hit choices belong to a player".to_owned());
        }
        let amounts = rule
            .amounts
            .iter()
            .map(|a| {
                Ok(Quantity::literal(
                    "damage",
                    eval_quantity(a, state, catalog, host)?,
                ))
            })
            .collect::<Result<Vec<_>, String>>()?;
        let modifiers = Hits::capture_modifiers(state, source_id, "ordinary", host)?;
        Ok(SelectedHits {
            op: "selected_hit".to_owned(),
            source: rule.source.clone(),
            target: rule.target.clone(),
            amounts,
            damage_totals: BTreeMap::new(),
            modifiers: Some(modifiers),
            vulnerability: BTreeMap::new(),
        })
    }

    pub fn step(
        state: State,
        rule: &SelectedHits,
        combat: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>, RuntimeRule), String> {
        let (next, trace, next_rule) =
            Self::step_boxed(Box::new(state), rule, combat, catalog, host)?;
        Ok((*next, trace, next_rule))
    }

    #[inline(never)]
    fn step_boxed(
        state: Box<State>,
        rule: &SelectedHits,
        combat: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>, RuntimeRule), String> {
        let source_id = resolve_target_id(&rule.source)?;
        let target_ref = rule
            .target
            .as_ref()
            .ok_or_else(|| "selected_hit requires target".to_owned())?;
        let target_id = resolve_target_id(target_ref)?;
        let actor = state.actor(target_id)?;
        if actor.role != ActorRole::Enemy || actor.hp == 0 {
            return Err("selected hit requires a living enemy".to_owned());
        }

        let mut vulnerability = rule.vulnerability.clone();
        vulnerability
            .entry(target_id.to_owned())
            .or_insert(actor.vulnerable > 0);
        let (first_amount, rest) = rule
            .amounts
            .split_first()
            .ok_or_else(|| "selected_hit requires at least one amount".to_owned())?;

        let modifiers = rule
            .modifiers
            .as_ref()
            .ok_or_else(|| "selected_hit missing modifiers".to_owned())?;

        let (state, trace) = Hits::resolve_boxed(
            state,
            source_id,
            &HitTargets::Targets(vec![Target::Id(target_id.to_owned())]),
            std::slice::from_ref(first_amount),
            &Quantity::literal("count", 1),
            HitsOptions {
                combat,
                kind: "ordinary",
                cleanup: false,
                catalog,
                modifiers: Some(modifiers),
                vulnerability: Some(&vulnerability),
            },
            host,
        )?;

        let totals = Hits::damage_totals(&trace, rule.damage_totals.clone());

        let finish = SelectedHits {
            op: "finish_selected_hits".to_owned(),
            source: rule.source.clone(),
            target: None,
            amounts: Vec::new(),
            damage_totals: totals.clone(),
            modifiers: Some(modifiers.clone()),
            vulnerability: vulnerability.clone(),
        };
        let finish_rule = RuntimeRule::Ast(Rule::SelectedHits(finish));

        let next = if rest.is_empty() || state.outcome() != Outcome::Ongoing {
            finish_rule
        } else {
            let next_step = SelectedHits {
                op: "selected_hit".to_owned(),
                source: rule.source.clone(),
                target: Some(Target::Binding("chosen_enemy".to_owned())),
                amounts: rest.to_vec(),
                damage_totals: totals,
                modifiers: Some(modifiers.clone()),
                vulnerability,
            };
            RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
                owner: rule.source.clone(),
                scope: "enemy".to_owned(),
                exclude: Vec::new(),
                optional: false,
                body: Box::new(Rule::SelectedHits(next_step)),
                if_none: Box::new(Rule::from(finish_rule)),
            }))
        };
        Ok((state, trace, next))
    }

    pub fn finish(
        state: State,
        rule: &SelectedHits,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (next, trace) = Self::finish_boxed(Box::new(state), rule, host)?;
        Ok((*next, trace))
    }

    #[inline(never)]
    fn finish_boxed(
        state: Box<State>,
        rule: &SelectedHits,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>), String> {
        let source_id = resolve_target_id(&rule.source)?;
        let modifiers = rule
            .modifiers
            .as_ref()
            .ok_or_else(|| "finish_selected_hits missing modifiers".to_owned())?;
        let affected: BTreeSet<String> = rule.vulnerability.keys().cloned().collect();
        let (state, trace) = Hits::cleanup_boxed(
            state,
            source_id,
            modifiers.weak,
            &rule.vulnerability,
            &affected,
            host,
        )?;
        let state = Hits::record_attack_damage_boxed(state, source_id, &rule.damage_totals, host)?;
        Ok((state, trace))
    }
}

/// `Spire.DefeatBonus` helpers.
pub struct DefeatBonusOps;

impl DefeatBonusOps {
    pub fn bind_targets(rule: &DefeatBonus, bindings: &Bindings) -> Result<DefeatBonus, String> {
        let hit = bind_rule_targets(&RuntimeRule::from((*rule.hit).clone()), bindings)?;
        let bonus = bind_rule_targets(&RuntimeRule::from((*rule.bonus).clone()), bindings)?;
        Ok(DefeatBonus {
            hit: Box::new(Rule::from(hit)),
            bonus: Box::new(Rule::from(bonus)),
            condition: bind_condition_targets(&rule.condition, bindings)?,
        })
    }

    pub fn bind_event(rule: &DefeatBonus, amount: &Quantity) -> Result<DefeatBonus, String> {
        let hit = bind_rule_event(&RuntimeRule::from((*rule.hit).clone()), amount)?;
        let bonus = bind_rule_event(&RuntimeRule::from((*rule.bonus).clone()), amount)?;
        Ok(DefeatBonus {
            hit: Box::new(Rule::from(hit)),
            bonus: Box::new(Rule::from(bonus)),
            condition: crate::eval::bind_condition_event(&rule.condition, amount)?,
        })
    }

    pub fn bind_context(rule: &DefeatBonus, ctx: &PlayContext) -> Result<DefeatBonus, String> {
        let hit = bind_rule_context(&RuntimeRule::from((*rule.hit).clone()), ctx)?;
        let bonus = bind_rule_context(&RuntimeRule::from((*rule.bonus).clone()), ctx)?;
        Ok(DefeatBonus {
            hit: Box::new(Rule::from(hit)),
            bonus: Box::new(Rule::from(bonus)),
            condition: crate::eval::bind_condition_play(&rule.condition, ctx)?,
        })
    }

    pub fn resolve(
        state: State,
        rule: &DefeatBonus,
        combat: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (next, trace) = Self::resolve_boxed(Box::new(state), rule, combat, catalog, host)?;
        Ok((*next, trace))
    }

    #[inline(never)]
    fn resolve_boxed(
        state: Box<State>,
        rule: &DefeatBonus,
        combat: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Vec<TraceEvent>), String> {
        let Rule::Program(Program::Hits {
            source,
            targets: HitTargets::Targets(targets),
            amounts,
            count,
            kind,
        }) = rule.hit.as_ref()
        else {
            return Err("defeat bonus requires a single-target hits rule".to_owned());
        };
        if targets.len() != 1 {
            return Err("defeat bonus requires a single target".to_owned());
        }
        let source_id = resolve_target_id(source)?;
        let target_id = resolve_target_id(&targets[0])?;
        if state.actor(source_id)?.role != ActorRole::Player
            || state.actor(target_id)?.role != ActorRole::Enemy
        {
            return Err("defeat bonus requires a player attacking an enemy".to_owned());
        }

        let eligible = eval_condition(&rule.condition, &state, catalog, host)?;
        let (next, mut trace) = Hits::resolve_boxed(
            state,
            source_id,
            &HitTargets::Targets(targets.clone()),
            amounts,
            count,
            HitsOptions {
                combat,
                kind,
                cleanup: true,
                catalog,
                modifiers: None,
                vulnerability: None,
            },
            host,
        )?;

        let defeated = trace.iter().any(|t| {
            t.op == "hit" && t.target.as_deref() == Some(target_id) && t.defeated == Some(true)
        });

        let mut marker = TraceEvent::new("hit_defeat_bonus");
        marker.target = Some(target_id.to_owned());
        marker.eligible = Some(eligible);
        marker.defeated = Some(defeated);
        marker.applied = Some(eligible && defeated);
        trace.push(marker);

        if eligible && defeated {
            let Rule::Effect(mut bonus) = (*rule.bonus).clone() else {
                return Err("defeat bonus requires an Effect bonus".to_owned());
            };
            bonus.amount = bind_quantity_counts(&bonus.amount, &next, catalog, host)?;
            let (done, result) = Resolver::resolve_boxed(next, &bonus, catalog, host)?;
            trace.push(*result);
            Ok((done, trace))
        } else {
            Ok((next, trace))
        }
    }
}

/// `Spire.VirtualAttack` helpers.
pub struct VirtualAttackOps;

impl VirtualAttackOps {
    pub fn bind_targets(
        rule: &VirtualAttack,
        bindings: &Bindings,
    ) -> Result<VirtualAttack, String> {
        if rule.op == "finish_virtual_attack" {
            return Ok(VirtualAttack {
                op: rule.op.clone(),
                owner: crate::eval::bind_target(&rule.owner, bindings)?,
                body: rule.body.clone(),
                history: rule.history.clone(),
            });
        }
        let mut scoped = bindings.clone();
        scoped.source_card = None;
        let body = bind_rule_targets(&RuntimeRule::from((*rule.body).clone()), &scoped)?;
        Ok(VirtualAttack {
            op: rule.op.clone(),
            owner: crate::eval::bind_target(&rule.owner, bindings)?,
            body: Box::new(Rule::from(body)),
            history: rule.history.clone(),
        })
    }

    pub fn bind_event(rule: &VirtualAttack, amount: &Quantity) -> Result<VirtualAttack, String> {
        if rule.op == "finish_virtual_attack" {
            return Ok(rule.clone());
        }
        let body = bind_rule_event(&RuntimeRule::from((*rule.body).clone()), amount)?;
        Ok(VirtualAttack {
            op: rule.op.clone(),
            owner: rule.owner.clone(),
            body: Box::new(Rule::from(body)),
            history: rule.history.clone(),
        })
    }

    pub fn bind_context(rule: &VirtualAttack, ctx: &PlayContext) -> Result<VirtualAttack, String> {
        if rule.op == "finish_virtual_attack" {
            return Ok(rule.clone());
        }
        let mut scoped = ctx.clone();
        scoped.card_bonus_context = None;
        scoped.retained_last_turn = Some(0);
        let body = bind_rule_context(&RuntimeRule::from((*rule.body).clone()), &scoped)?;
        Ok(VirtualAttack {
            op: rule.op.clone(),
            owner: rule.owner.clone(),
            body: Box::new(Rule::from(body)),
            history: rule.history.clone(),
        })
    }

    pub fn start(
        state: State,
        rule: &VirtualAttack,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule), String> {
        let (next, expanded) = Self::start_boxed(Box::new(state), rule, host)?;
        Ok((*next, expanded))
    }

    #[inline(never)]
    fn start_boxed(
        mut state: Box<State>,
        rule: &VirtualAttack,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, RuntimeRule), String> {
        let owner = resolve_target_id(&rule.owner)?;
        if let Some(history_card) = &rule.history {
            let fixed_zero = matches!(
                &history_card.cost,
                crate::ast::CardCostSpec::Fixed(q) if q.unit == "energy" && q.expression == QuantityExpr::Literal(0)
            );
            state =
                host_card_history_record(state, owner, None, history_card, 0, fixed_zero, host)?;
        }
        AttackPlay::enter_mut(&mut state, owner, None, "attack");
        let expanded = Self::expand(rule)?;
        Ok((state, expanded))
    }

    pub fn expand(rule: &VirtualAttack) -> Result<RuntimeRule, String> {
        let owner = resolve_target_id(&rule.owner)?;
        let mut ctx = PlayContext {
            retained_last_turn: Some(0),
            ..PlayContext::default()
        };
        if let Some(history) = &rule.history {
            let fixed_zero = matches!(
                &history.cost,
                crate::ast::CardCostSpec::Fixed(q) if q.unit == "energy" && q.expression == QuantityExpr::Literal(0)
            );
            ctx.card_bonus_context = Some(crate::eval::CardBonusContext {
                owner: owner.to_owned(),
                traits: CardTraits::from_card(history),
                fixed_zero,
            });
        }
        let bound_targets = bind_rule_targets(
            &RuntimeRule::from((*rule.body).clone()),
            &Bindings::with_self(owner),
        )?;
        let bound = bind_rule_context(&bound_targets, &ctx)?;
        let finish = RuntimeRule::Ast(Rule::VirtualAttack(VirtualAttack {
            op: "finish_virtual_attack".to_owned(),
            owner: rule.owner.clone(),
            body: Box::new(Rule::empty_sequence()),
            history: None,
        }));
        Ok(RuntimeRule::sequence(vec![bound, finish]))
    }

    pub fn complete(
        state: State,
        rule: &VirtualAttack,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let (next, trace) = Self::complete_boxed(Box::new(state), rule, host)?;
        Ok((*next, *trace))
    }

    #[inline(never)]
    fn complete_boxed(
        state: Box<State>,
        rule: &VirtualAttack,
        host: &dyn RuleHost,
    ) -> Result<(Box<State>, Box<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let state = AttackPlay::leave_boxed(state, owner, None, host)?;
        let event = Event::count(EventType::AttackPlayed, owner, 1)?;
        let state = reactions_record(state, &event, host)?;
        let mut trace = Box::new(TraceEvent::new("virtual_attack_finished"));
        trace.owner = Some(owner.to_owned());
        Ok((state, trace))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::program::tests::MockRuleHost;

    fn combat_state() -> State {
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 15, 15).unwrap(),
        );
        State::new(actors, 123).unwrap()
    }

    #[test]
    fn weak_and_vulnerable_arithmetic_and_cancellation() {
        assert_eq!(Hits::modified(6, false, false), 6);
        assert_eq!(Hits::modified(6, true, false), 5);
        assert_eq!(Hits::modified(0, true, false), 0);
        assert_eq!(Hits::modified(6, false, true), 12);
        // Critical rule: Weak + Vulnerable cancel each other (*1, -0)
        assert_eq!(Hits::modified(6, true, true), 6);
        assert_eq!(Hits::modified(1, true, true), 1);
    }

    #[test]
    fn hits_captures_modifiers_once_and_cleans_up_once_per_hit_group() {
        let mut host = MockRuleHost::default();
        host.hit_bonus_value = 2;
        let mut state = combat_state();
        state.actor_mut("p").unwrap().strength = 1;
        state.actor_mut("p").unwrap().weak = 2;
        state.actor_mut("e1").unwrap().vulnerable = 2;
        state.actor_mut("e1").unwrap().block = 5;

        // 2 hits of base 4 -> each hit raw = 4 + 1 (str) + 2 (power) = 7.
        // Weak + Vulnerable cancel -> 7 per hit.
        // Hit 1: 5 blocked, 2 HP lost (20 -> 18).
        // Hit 2: 0 blocked, 7 HP lost (18 -> 11).
        // Cleanup once: p weak 2 -> 1, e1 vulnerable 2 -> 1.
        let (next, trace) = Hits::resolve(
            state,
            "p",
            &HitTargets::Targets(vec![Target::Id("e1".to_owned())]),
            &[Quantity::literal("damage", 4)],
            &Quantity::literal("count", 2),
            HitsOptions::default(),
            &host,
        )
        .unwrap();

        assert_eq!(next.actor("e1").unwrap().hp, 11);
        assert_eq!(next.actor("e1").unwrap().block, 0);
        assert_eq!(next.actor("p").unwrap().weak, 1);
        assert_eq!(next.actor("e1").unwrap().vulnerable, 1);
        let hits: Vec<_> = trace.iter().filter(|t| t.op == "hit").collect();
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].amount, Some(7));
        assert_eq!(hits[1].amount, Some(7));
        let cleanups: Vec<_> = trace
            .iter()
            .filter(|t| t.reason.as_deref() == Some("hit_group") && t.op != "hit")
            .collect();
        assert_eq!(cleanups.len(), 2); // 1 remove_weak + 1 remove_vulnerable
    }

    #[test]
    fn resolver_handles_hp_loss_cap_guard_revival_and_block_after_damage() {
        let mut host = MockRuleHost::default();
        let mut state = combat_state();
        let mut z = crate::state::Zones::new();
        z.playing.push("guard_card".to_owned());
        state.put_zones("p", z).unwrap();

        let guard = HpLossGuard {
            owner: Target::Id("p".to_owned()),
            card: CardRef::Copy("guard_card".to_owned()),
            count: Quantity::literal("count", 1),
        };
        let (mut state, _) = HpLossGuardOps::install(state, &guard, None, &host).unwrap();

        // First HP loss is prevented by guard and moves card to exhaust
        let dmg = Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id("p".to_owned())),
            amount: Quantity::literal("damage", 10),
            source: None,
        };
        let (s1, res1) = Resolver::resolve(state, &dmg, None, &host).unwrap();
        assert_eq!(s1.actor("p").unwrap().hp, 30);
        assert_eq!(res1.hp_lost, Some(0));
        assert!(s1
            .zones("p")
            .unwrap()
            .exhaust
            .contains(&"guard_card".to_owned()));
        state = s1;

        // Next, test HpLossCap tightening
        let cap = HpLossCap {
            struct_tag: crate::ast::StructTag::default(),
            limit: Quantity::literal("hp", 5),
        };
        state = apply_hp_loss_cap(state, "p", &cap, 1, &host).unwrap();
        let (s2, res2) = Resolver::resolve(state, &dmg, None, &host).unwrap();
        assert_eq!(s2.actor("p").unwrap().hp, 25);
        assert_eq!(res2.hp_lost, Some(5));
        assert_eq!(s2.actor("p").unwrap().hp_loss_cap_remaining, Some(0));

        // Test lethal revival via host
        host.revival_hp = Some(12);
        let mut lethal_state = combat_state();
        lethal_state.actor_mut("p").unwrap().hp = 5;
        let (s3, res3) = Resolver::resolve(lethal_state, &dmg, None, &host).unwrap();
        assert_eq!(s3.actor("p").unwrap().hp, 12);
        assert!(matches!(
            res3.hp_loss_prevention.as_deref(),
            Some(HpLossPrevention::Revived(LethalRevival {
                restored_hp: 12,
                ..
            }))
        ));
    }

    #[test]
    fn selected_hits_supports_finish_selected_hits_with_none_target() {
        let host = MockRuleHost::default();
        let state = combat_state();
        let sh = SelectedHits {
            op: "selected_hits".to_owned(),
            source: Target::Id("p".to_owned()),
            target: Some(Target::Id("e1".to_owned())),
            amounts: vec![
                Quantity::literal("damage", 5),
                Quantity::literal("damage", 4),
            ],
            damage_totals: BTreeMap::new(),
            modifiers: None,
            vulnerability: BTreeMap::new(),
        };
        let started = SelectedHitsOps::start(&state, &sh, None, &host).unwrap();
        let (s1, _t1, next_rule) =
            SelectedHitsOps::step(state, &started, true, None, &host).unwrap();
        assert_eq!(s1.actor("e1").unwrap().hp, 15);
        // Second step chooses enemy -> simulate finishing with target: None
        let RuntimeRule::Ast(Rule::ChooseEnemy(ce)) = next_rule else {
            panic!("expected ChooseEnemy");
        };
        let Rule::SelectedHits(step2) = *ce.body else {
            panic!("expected SelectedHits step2");
        };
        let step2_bound = SelectedHitsOps::bind_targets(
            &step2,
            &Bindings {
                chosen_enemy: Some(Target::Id("e2".to_owned())),
                ..Bindings::default()
            },
        )
        .unwrap();
        let (s2, _t2, finish_rule) =
            SelectedHitsOps::step(s1, &step2_bound, true, None, &host).unwrap();
        assert_eq!(s2.actor("e2").unwrap().hp, 11);
        let RuntimeRule::Ast(Rule::SelectedHits(finish)) = finish_rule else {
            panic!("expected finish_selected_hits");
        };
        assert_eq!(finish.op, "finish_selected_hits");
        assert!(finish.target.is_none());
        let (s3, _) = SelectedHitsOps::finish(s2, &finish, &host).unwrap();
        assert_eq!(s3.actor("e1").unwrap().hp, 15);
    }

    #[test]
    fn tokens_cleared_always_emits_all_base_keys_and_gates_poison_on_defeat() {
        let host = MockRuleHost::default();
        let mut state = combat_state();
        state.actor_mut("e1").unwrap().strength = 2;
        state.actor_mut("e1").unwrap().weak = 1;
        state.poison.insert("e1".to_owned(), 4);

        // Non-lethal damage on an enemy with tokens and poison: all 4 base keys are 0, no poison.
        let non_lethal = Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id("e1".to_owned())),
            amount: Quantity::literal("damage", 5),
            source: None,
        };
        let (s1, res1) = Resolver::resolve(state, &non_lethal, None, &host).unwrap();
        assert_eq!(
            res1.tokens_cleared,
            BTreeMap::from([
                ("block".to_owned(), 0),
                ("strength".to_owned(), 0),
                ("vulnerable".to_owned(), 0),
                ("weak".to_owned(), 0),
            ])
        );

        // Non-lethal player damage: all 4 base keys are 0.
        let player_dmg = Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(Target::Id("p".to_owned())),
            amount: Quantity::literal("hp", 3),
            source: None,
        };
        let (s2, res2) = Resolver::resolve(s1, &player_dmg, None, &host).unwrap();
        assert_eq!(
            res2.tokens_cleared,
            BTreeMap::from([
                ("block".to_owned(), 0),
                ("strength".to_owned(), 0),
                ("vulnerable".to_owned(), 0),
                ("weak".to_owned(), 0),
            ])
        );

        // Lethal enemy defeat via lose_hp: all 4 base keys emitted (including 0s) + poison.
        let lethal = Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(Target::Id("e1".to_owned())),
            amount: Quantity::literal("hp", 15),
            source: None,
        };
        let (s3, res3) = Resolver::resolve(s2, &lethal, None, &host).unwrap();
        assert_eq!(
            res3.tokens_cleared,
            BTreeMap::from([
                ("block".to_owned(), 0),
                ("poison".to_owned(), 4),
                ("strength".to_owned(), 2),
                ("vulnerable".to_owned(), 0),
                ("weak".to_owned(), 1),
            ])
        );

        // Lethal enemy defeat without poison: all 4 base keys emitted (all 0s), no poison key.
        let lethal_e2 = Effect {
            op: "defeat_if_hp_at_most".to_owned(),
            target: EffectTarget::Target(Target::Id("e2".to_owned())),
            amount: Quantity::literal("hp", 15),
            source: None,
        };
        let (_s4, res4) = Resolver::resolve(s3, &lethal_e2, None, &host).unwrap();
        assert_eq!(
            res4.tokens_cleared,
            BTreeMap::from([
                ("block".to_owned(), 0),
                ("strength".to_owned(), 0),
                ("vulnerable".to_owned(), 0),
                ("weak".to_owned(), 0),
            ])
        );
    }
}
