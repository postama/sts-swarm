//! Combat event facts, triggers, deferred abilities, and reaction windows
//! matching Elixir `:spire` (`Event`, `Trigger`, `Reactions`, `Deferred`,
//! `CombatStats.record_window`, `TurnStats.record_window`).

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::ast::{
    CardRef, Condition, Deferred, Quantity, QuantityExpr, Rule, StructTag, Target, Trigger,
};
use crate::catalog::Card;
use crate::eval::{
    bind_condition_event, bind_condition_play, bind_condition_targets, eval_card_filter_traits,
    eval_condition, eval_quantity, Bindings, CardTraits, PlayContext,
};
use crate::program::{
    after_result, bind_rule_context, bind_rule_event, bind_rule_targets, preview_transition, run,
    RuleHost, RunOptions,
};
use crate::resolver::{PreviewResult, TraceEvent, TransitionResult};
use crate::state::State;
use crate::types::{ActorRole, PendingReaction, RuntimeRule};

/// All 39 combat event types (`Spire.Event.types/0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EventType {
    BlockGained,
    StrengthGained,
    StanceChanged,
    DebuffApplied,
    BlockBroken,
    HpLost,
    DamageHpLost,
    ActorDefeated,
    HitDealt,
    HitReceived,
    HitHpLost,
    HitHpDamageDealt,
    AttackHitHpLost,
    AttackHpDamageDealt,
    Healed,
    EnergyGained,
    CardDrawn,
    Scry,
    ScryDiscarded,
    DrawPileShuffled,
    CardPlayed,
    AttackPlayed,
    SkillPlayed,
    PowerPlayed,
    CardExhausted,
    CardDiscarded,
    ManualCardDiscarded,
    DiscardAction,
    CardMoved,
    CardTurnEnd,
    TurnStart,
    TurnStartBeforeDraw,
    TurnEnd,
    CombatStart,
    CombatEnd,
    EnemyTurnStart,
    EnemyTurnEnd,
    DieLocked,
    ActivateItem,
}

impl EventType {
    pub const ALL: [Self; 39] = [
        Self::BlockGained,
        Self::StrengthGained,
        Self::StanceChanged,
        Self::DebuffApplied,
        Self::BlockBroken,
        Self::HpLost,
        Self::DamageHpLost,
        Self::ActorDefeated,
        Self::HitDealt,
        Self::HitReceived,
        Self::HitHpLost,
        Self::HitHpDamageDealt,
        Self::AttackHitHpLost,
        Self::AttackHpDamageDealt,
        Self::Healed,
        Self::EnergyGained,
        Self::CardDrawn,
        Self::Scry,
        Self::ScryDiscarded,
        Self::DrawPileShuffled,
        Self::CardPlayed,
        Self::AttackPlayed,
        Self::SkillPlayed,
        Self::PowerPlayed,
        Self::CardExhausted,
        Self::CardDiscarded,
        Self::ManualCardDiscarded,
        Self::DiscardAction,
        Self::CardMoved,
        Self::CardTurnEnd,
        Self::TurnStart,
        Self::TurnStartBeforeDraw,
        Self::TurnEnd,
        Self::CombatStart,
        Self::CombatEnd,
        Self::EnemyTurnStart,
        Self::EnemyTurnEnd,
        Self::DieLocked,
        Self::ActivateItem,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::BlockGained => "block_gained",
            Self::StrengthGained => "strength_gained",
            Self::StanceChanged => "stance_changed",
            Self::DebuffApplied => "debuff_applied",
            Self::BlockBroken => "block_broken",
            Self::HpLost => "hp_lost",
            Self::DamageHpLost => "damage_hp_lost",
            Self::ActorDefeated => "actor_defeated",
            Self::HitDealt => "hit_dealt",
            Self::HitReceived => "hit_received",
            Self::HitHpLost => "hit_hp_lost",
            Self::HitHpDamageDealt => "hit_hp_damage_dealt",
            Self::AttackHitHpLost => "attack_hit_hp_lost",
            Self::AttackHpDamageDealt => "attack_hp_damage_dealt",
            Self::Healed => "healed",
            Self::EnergyGained => "energy_gained",
            Self::CardDrawn => "card_drawn",
            Self::Scry => "scry",
            Self::ScryDiscarded => "scry_discarded",
            Self::DrawPileShuffled => "draw_pile_shuffled",
            Self::CardPlayed => "card_played",
            Self::AttackPlayed => "attack_played",
            Self::SkillPlayed => "skill_played",
            Self::PowerPlayed => "power_played",
            Self::CardExhausted => "card_exhausted",
            Self::CardDiscarded => "card_discarded",
            Self::ManualCardDiscarded => "manual_card_discarded",
            Self::DiscardAction => "discard_action",
            Self::CardMoved => "card_moved",
            Self::CardTurnEnd => "card_turn_end",
            Self::TurnStart => "turn_start",
            Self::TurnStartBeforeDraw => "turn_start_before_draw",
            Self::TurnEnd => "turn_end",
            Self::CombatStart => "combat_start",
            Self::CombatEnd => "combat_end",
            Self::EnemyTurnStart => "enemy_turn_start",
            Self::EnemyTurnEnd => "enemy_turn_end",
            Self::DieLocked => "die_locked",
            Self::ActivateItem => "activate_item",
        }
    }

    pub fn from_name(name: &str) -> Result<Self, String> {
        match name {
            "block_gained" => Ok(Self::BlockGained),
            "strength_gained" => Ok(Self::StrengthGained),
            "stance_changed" => Ok(Self::StanceChanged),
            "debuff_applied" => Ok(Self::DebuffApplied),
            "block_broken" => Ok(Self::BlockBroken),
            "hp_lost" => Ok(Self::HpLost),
            "damage_hp_lost" => Ok(Self::DamageHpLost),
            "actor_defeated" => Ok(Self::ActorDefeated),
            "hit_dealt" => Ok(Self::HitDealt),
            "hit_received" => Ok(Self::HitReceived),
            "hit_hp_lost" => Ok(Self::HitHpLost),
            "hit_hp_damage_dealt" => Ok(Self::HitHpDamageDealt),
            "attack_hit_hp_lost" => Ok(Self::AttackHitHpLost),
            "attack_hp_damage_dealt" => Ok(Self::AttackHpDamageDealt),
            "healed" => Ok(Self::Healed),
            "energy_gained" => Ok(Self::EnergyGained),
            "card_drawn" => Ok(Self::CardDrawn),
            "scry" => Ok(Self::Scry),
            "scry_discarded" => Ok(Self::ScryDiscarded),
            "draw_pile_shuffled" => Ok(Self::DrawPileShuffled),
            "card_played" => Ok(Self::CardPlayed),
            "attack_played" => Ok(Self::AttackPlayed),
            "skill_played" => Ok(Self::SkillPlayed),
            "power_played" => Ok(Self::PowerPlayed),
            "card_exhausted" => Ok(Self::CardExhausted),
            "card_discarded" => Ok(Self::CardDiscarded),
            "manual_card_discarded" => Ok(Self::ManualCardDiscarded),
            "discard_action" => Ok(Self::DiscardAction),
            "card_moved" => Ok(Self::CardMoved),
            "card_turn_end" => Ok(Self::CardTurnEnd),
            "turn_start" => Ok(Self::TurnStart),
            "turn_start_before_draw" => Ok(Self::TurnStartBeforeDraw),
            "turn_end" => Ok(Self::TurnEnd),
            "combat_start" => Ok(Self::CombatStart),
            "combat_end" => Ok(Self::CombatEnd),
            "enemy_turn_start" => Ok(Self::EnemyTurnStart),
            "enemy_turn_end" => Ok(Self::EnemyTurnEnd),
            "die_locked" => Ok(Self::DieLocked),
            "activate_item" => Ok(Self::ActivateItem),
            other => Err(format!("unknown event type: {other}")),
        }
    }

    pub const fn unit(self) -> &'static str {
        match self {
            Self::BlockGained | Self::BlockBroken => "block",
            Self::HpLost
            | Self::DamageHpLost
            | Self::HitHpLost
            | Self::HitHpDamageDealt
            | Self::AttackHitHpLost
            | Self::AttackHpDamageDealt
            | Self::Healed => "hp",
            Self::EnergyGained => "energy",
            Self::StrengthGained => "strength",
            Self::DieLocked => "die_face",
            Self::HitDealt | Self::HitReceived => "damage",
            _ => "count",
        }
    }

    pub const fn allows_target(self) -> bool {
        matches!(
            self,
            Self::HitDealt
                | Self::HitHpLost
                | Self::HitHpDamageDealt
                | Self::AttackHitHpLost
                | Self::AttackHpDamageDealt
        )
    }
}

/// Typed combat fact (`Spire.Event`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Event {
    pub event_type: EventType,
    pub actor: String,
    pub amount: Quantity,
    pub card: Option<String>,
    pub target: Option<String>,
    pub card_traits: Option<CardTraits>,
}

impl Event {
    pub fn new(
        event_type: EventType,
        actor: impl Into<String>,
        amount: Quantity,
        card: Option<String>,
        target: Option<String>,
    ) -> Result<Self, String> {
        let actor = actor.into();
        if !matches!(amount.expression, QuantityExpr::Literal(_)) {
            return Err("event amount must be a literal quantity".to_owned());
        }
        if amount.unit != event_type.unit() {
            return Err("event quantity has incompatible units".to_owned());
        }
        if target.is_some() && !event_type.allows_target() {
            return Err(format!(
                "event type {} does not accept a target",
                event_type.as_str()
            ));
        }
        Ok(Self {
            event_type,
            actor,
            amount,
            card,
            target,
            card_traits: None,
        })
    }

    pub fn count(
        event_type: EventType,
        actor: impl Into<String>,
        value: i64,
    ) -> Result<Self, String> {
        Self::new(
            event_type,
            actor,
            Quantity::literal(event_type.unit(), value),
            None,
            None,
        )
    }

    pub fn with_card_definition(mut self, card: &Card) -> Result<Self, String> {
        if self.card.is_none() {
            return Err("cannot attach card definition without a card copy".to_owned());
        }
        self.card_traits = Some(CardTraits::from_card(card));
        Ok(self)
    }

    pub fn from_hit(
        source: &str,
        target: &str,
        amount: i64,
        hp_lost: i64,
    ) -> Result<Vec<Self>, String> {
        let mut events = vec![
            Self::new(
                EventType::HitDealt,
                source,
                Quantity::literal("damage", amount),
                None,
                Some(target.to_owned()),
            )?,
            Self::new(
                EventType::HitReceived,
                target,
                Quantity::literal("damage", amount),
                None,
                None,
            )?,
        ];
        if hp_lost > 0 {
            let lost = Quantity::literal("hp", hp_lost);
            events.push(Self::new(
                EventType::HitHpLost,
                target,
                lost.clone(),
                None,
                Some(source.to_owned()),
            )?);
            events.push(Self::new(
                EventType::HitHpDamageDealt,
                source,
                lost,
                None,
                Some(target.to_owned()),
            )?);
        }
        Ok(events)
    }

    pub fn from_attack_hit(source: &str, target: &str, hp_lost: i64) -> Result<Vec<Self>, String> {
        if hp_lost > 0 {
            Ok(vec![Self::new(
                EventType::AttackHitHpLost,
                target,
                Quantity::literal("hp", hp_lost),
                None,
                Some(source.to_owned()),
            )?])
        } else {
            Ok(Vec::new())
        }
    }

    pub fn from_consequence(result: &TraceEvent) -> Result<Vec<Self>, String> {
        match result.op.as_str() {
            "damage" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "damage consequence missing target".to_owned())?;
                let mut events = hp_events(target, result.hp_lost.unwrap_or(0), true)?;
                events.extend(defeat_events(target, result.defeated.unwrap_or(false))?);
                if let (Some(before), Some(after)) = (&result.before_actor, &result.after_actor) {
                    if before.block > 0 && after.block == 0 {
                        events.push(Self::new(
                            EventType::BlockBroken,
                            target,
                            Quantity::literal("block", before.block),
                            None,
                            None,
                        )?);
                    }
                }
                for response in &result.damage_responses {
                    events.extend(Self::from_consequence(&response.block)?);
                }
                Ok(events)
            }
            "lose_hp" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "lose_hp consequence missing target".to_owned())?;
                let mut events = hp_events(target, result.hp_lost.unwrap_or(0), false)?;
                events.extend(defeat_events(target, result.defeated.unwrap_or(false))?);
                Ok(events)
            }
            "defeat_if_hp_at_most" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "defeat_if_hp_at_most missing target".to_owned())?;
                defeat_events(target, result.defeated.unwrap_or(false))
            }
            "gain_block" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "gain_block missing target".to_owned())?;
                positive_event(
                    EventType::BlockGained,
                    target,
                    "block",
                    result.block_gained.unwrap_or(0),
                )
            }
            "heal" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "heal missing target".to_owned())?;
                positive_event(
                    EventType::Healed,
                    target,
                    "hp",
                    result.hp_gained.unwrap_or(0),
                )
            }
            "gain_energy" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "gain_energy missing target".to_owned())?;
                positive_event(
                    EventType::EnergyGained,
                    target,
                    "energy",
                    result.energy_change.unwrap_or(0),
                )
            }
            "gain_strength" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "gain_strength missing target".to_owned())?;
                positive_event(
                    EventType::StrengthGained,
                    target,
                    "strength",
                    result.change.unwrap_or(0),
                )
            }
            "apply_weak" | "apply_vulnerable" | "apply_poison" => {
                let target = result
                    .target
                    .as_deref()
                    .ok_or_else(|| "debuff consequence missing target".to_owned())?;
                positive_event(
                    EventType::DebuffApplied,
                    target,
                    "count",
                    result.change.unwrap_or(0),
                )
            }
            _ => Ok(Vec::new()),
        }
    }
}

fn defeat_events(target: &str, defeated: bool) -> Result<Vec<Event>, String> {
    if defeated {
        Ok(vec![Event::new(
            EventType::ActorDefeated,
            target,
            Quantity::literal("count", 1),
            None,
            None,
        )?])
    } else {
        Ok(Vec::new())
    }
}

fn hp_events(target: &str, hp_lost: i64, is_damage: bool) -> Result<Vec<Event>, String> {
    let mut events = positive_event(EventType::HpLost, target, "hp", hp_lost)?;
    if is_damage {
        events.extend(positive_event(
            EventType::DamageHpLost,
            target,
            "hp",
            hp_lost,
        )?);
    }
    Ok(events)
}

fn positive_event(
    event_type: EventType,
    actor: &str,
    unit: &str,
    value: i64,
) -> Result<Vec<Event>, String> {
    if value > 0 {
        Ok(vec![Event::new(
            event_type,
            actor,
            Quantity::literal(unit, value),
            None,
            None,
        )?])
    } else {
        Ok(Vec::new())
    }
}

/// Validates and constructs a `Trigger` (`Spire.Trigger.new/3`).
pub fn validate_trigger(trigger: &Trigger) -> Result<(), String> {
    let event_type = EventType::from_name(&trigger.event)?;
    if let Some(actor) = &trigger.actor {
        if !crate::eval::valid_target(actor) || matches!(actor, Target::Event(_)) {
            return Err("invalid triggered ability actor".to_owned());
        }
    }
    if let Some(role) = &trigger.actor_role {
        if role != "player" && role != "enemy" {
            return Err("invalid triggered ability actor_role".to_owned());
        }
    }
    if let Some(card) = &trigger.card {
        if !crate::eval::valid_card_ref(card) {
            return Err("invalid triggered ability card".to_owned());
        }
    }
    if trigger.max_per_turn.is_some_and(|v| v <= 0)
        || trigger.max_per_combat.is_some_and(|v| v <= 0)
    {
        return Err("invalid trigger usage limit".to_owned());
    }
    let amount = Quantity::literal(event_type.unit(), 1);
    let body = RuntimeRule::from((*trigger.body).clone());
    let _ = bind_rule_event(&body, &amount)?;
    let _ = bind_condition_event(&trigger.condition, &amount)?;
    let _ = bind_condition_event(&trigger.resolution_condition, &amount)?;
    Ok(())
}

/// Binds installation-time targets on a `Trigger`, dropping outer event actor/target bindings.
pub fn bind_trigger_targets(trigger: &Trigger, bindings: &Bindings) -> Result<Trigger, String> {
    let mut scoped = bindings.clone();
    scoped.event_actor = None;
    scoped.event_target = None;

    let actor = match &trigger.actor {
        Some(t) => Some(crate::eval::bind_target(t, &scoped)?),
        None => None,
    };
    let card = match &trigger.card {
        Some(c) => Some(crate::eval::bind_card_ref(c, &scoped)?),
        None => None,
    };
    let body_rt = bind_rule_targets(&RuntimeRule::from((*trigger.body).clone()), &scoped)?;
    Ok(Trigger {
        struct_tag: trigger.struct_tag,
        event: trigger.event.clone(),
        body: Box::new(Rule::from(body_rt)),
        actor,
        actor_role: trigger.actor_role.clone(),
        card,
        card_filter: trigger.card_filter.clone(),
        max_per_turn: trigger.max_per_turn,
        max_per_combat: trigger.max_per_combat,
        condition: bind_condition_targets(&trigger.condition, &scoped)?,
        resolution_condition: bind_condition_targets(&trigger.resolution_condition, &scoped)?,
    })
}

/// Binds play/snapshot/power context onto a `Trigger` (used by `Power::bind` and `Deferred::bind_context`).
pub fn bind_trigger_context(trigger: &Trigger, ctx: &PlayContext) -> Result<Trigger, String> {
    let body_rt = bind_rule_context(&RuntimeRule::from((*trigger.body).clone()), ctx)?;
    Ok(Trigger {
        struct_tag: trigger.struct_tag,
        event: trigger.event.clone(),
        body: Box::new(Rule::from(body_rt)),
        actor: trigger.actor.clone(),
        actor_role: trigger.actor_role.clone(),
        card: trigger.card.clone(),
        card_filter: trigger.card_filter.clone(),
        max_per_turn: trigger.max_per_turn,
        max_per_combat: trigger.max_per_combat,
        condition: bind_condition_play(&trigger.condition, ctx)?,
        resolution_condition: bind_condition_play(&trigger.resolution_condition, ctx)?,
    })
}

/// Captures event actors and quantity while keeping resource reads and resolution guards live.
pub fn capture_trigger(trigger: &Trigger, event: &Event) -> Result<Trigger, String> {
    let bindings = Bindings {
        event_actor: Some(Some(event.actor.clone())),
        event_target: Some(event.target.clone()),
        ..Bindings::default()
    };

    let body_targets = bind_rule_targets(&RuntimeRule::from((*trigger.body).clone()), &bindings)?;
    let body_bound = bind_rule_event(&body_targets, &event.amount)?;
    let cond_targets = bind_condition_targets(&trigger.condition, &bindings)?;
    let cond_bound = bind_condition_event(&cond_targets, &event.amount)?;
    let res_targets = bind_condition_targets(&trigger.resolution_condition, &bindings)?;
    let res_bound = bind_condition_event(&res_targets, &event.amount)?;

    Ok(Trigger {
        struct_tag: trigger.struct_tag,
        event: trigger.event.clone(),
        body: Box::new(Rule::from(body_bound)),
        actor: trigger.actor.clone(),
        actor_role: trigger.actor_role.clone(),
        card: trigger.card.clone(),
        card_filter: trigger.card_filter.clone(),
        max_per_turn: trigger.max_per_turn,
        max_per_combat: trigger.max_per_combat,
        condition: cond_bound,
        resolution_condition: res_bound,
    })
}

/// `Spire.Deferred` helpers.
pub fn deferred_new(trigger: Trigger) -> Deferred {
    Deferred {
        trigger: Box::new(trigger),
    }
}

pub fn bind_deferred_targets(rule: &Deferred, bindings: &Bindings) -> Result<Deferred, String> {
    Ok(deferred_new(bind_trigger_targets(&rule.trigger, bindings)?))
}

pub fn bind_deferred_context(rule: &Deferred, ctx: &PlayContext) -> Result<Deferred, String> {
    Ok(deferred_new(bind_trigger_context(&rule.trigger, ctx)?))
}

pub fn resolve_deferred(mut state: State, rule: &Deferred) -> Result<(State, TraceEvent), String> {
    let (next, id) = Reactions::schedule(state, (*rule.trigger).clone())?;
    state = next;
    let mut trace = TraceEvent::new("defer");
    trace.trigger = Some(id);
    Ok((state, trace))
}

/// Helper to construct an unconditional simple `Trigger`.
pub fn simple_trigger(
    event: EventType,
    body: RuntimeRule,
    actor: Option<Target>,
    card: Option<CardRef>,
) -> Trigger {
    Trigger {
        struct_tag: StructTag::default(),
        event: event.as_str().to_owned(),
        body: Box::new(Rule::from(body)),
        actor,
        actor_role: None,
        card,
        card_filter: None,
        max_per_turn: None,
        max_per_combat: None,
        condition: Condition::always(),
        resolution_condition: Condition::always(),
    }
}

/// Reaction queue, scheduling, matching, and resolution (`Spire.Reactions`).
pub struct Reactions;

impl Reactions {
    pub fn register(mut state: State, id: String, trigger: Trigger) -> Result<State, String> {
        match &trigger.card {
            None | Some(CardRef::Copy(_)) => {}
            Some(CardRef::Binding(_)) => {
                return Err("bind a trigger's card filter before registration".to_owned());
            }
        }
        if state.reactions.triggers.contains_key(&id) {
            return Err("duplicate trigger instance".to_owned());
        }
        state.reactions.triggers.insert(id, trigger);
        Ok(state)
    }

    pub fn unregister(mut state: State, id: &str) -> State {
        state.reactions.triggers.remove(id);
        state.reactions.one_shots.retain(|entry| entry != id);
        state
    }

    pub fn schedule(state: State, trigger: Trigger) -> Result<(State, String), String> {
        let mut number = state.reactions.next_schedule;
        let id = loop {
            let candidate = format!("@scheduled/{number}");
            if !state.reactions.triggers.contains_key(&candidate) {
                break candidate;
            }
            number += 1;
        };
        let mut next = Self::register(state, id.clone(), trigger)?;
        next.reactions.next_schedule = number + 1;
        next.reactions.one_shots.push(id.clone());
        next.reactions.one_shots.sort();
        Ok((next, id))
    }

    pub fn record_all(
        mut state: State,
        events: &[Event],
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        for event in events {
            state = Self::record(state, event, host)?;
        }
        Ok(state)
    }

    pub fn record(state: State, event: &Event, host: &dyn RuleHost) -> Result<State, String> {
        Self::record_window(state, std::slice::from_ref(event), host)
    }

    pub fn record_window(
        mut state: State,
        events: &[Event],
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        state = record_stats_window(state, events, host)?;
        let batch = state.reactions.next_batch;
        state.reactions.next_batch += 1;

        for event in events {
            state = Self::queue_event(state, event, batch, host)?;
            if event.event_type == EventType::AttackPlayed {
                state = host.expire_after_attack(state, &event.actor)?;
            }
        }
        host.flush_terminal_attachments(state)
    }

    fn queue_event(
        mut state: State,
        event: &Event,
        batch: u64,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        let _ = state.actor(&event.actor)?;
        if let Some(target) = &event.target {
            let _ = state.actor(target)?;
        }

        // BTreeMap yields keys in sorted canonical order; snapshot keys/triggers because
        // one-shot triggers unregister themselves while iterating.
        let installed: Vec<(String, Trigger)> = state
            .reactions
            .triggers
            .iter()
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();

        for (id, trigger) in installed {
            state = Self::queue_trigger(state, &id, &trigger, event, batch, host)?;
        }
        Ok(state)
    }

    fn queue_trigger(
        mut state: State,
        id: &str,
        trigger: &Trigger,
        event: &Event,
        batch: u64,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        if !Self::matches(&state, trigger, event)? || !Self::eligible(&state, id, trigger) {
            return Ok(state);
        }
        let captured = capture_trigger(trigger, event)?;
        if !eval_condition(&captured.condition, &state, None, host)? {
            return Ok(state);
        }

        let reaction_id = state.reactions.next_id;
        let reaction = PendingReaction {
            id: reaction_id,
            batch,
            trigger: id.to_owned(),
            body: RuntimeRule::from((*captured.body).clone()),
            condition: captured.resolution_condition,
        };

        state.reactions.pending.push(reaction);
        state.reactions.next_id += 1;
        *state.reactions.turn_uses.entry(id.to_owned()).or_insert(0) += 1;
        *state
            .reactions
            .combat_uses
            .entry(id.to_owned())
            .or_insert(0) += 1;

        if state.reactions.one_shots.iter().any(|o| o == id) {
            state = Self::unregister(state, id);
        }
        Ok(state)
    }

    pub fn activatable(
        state: &State,
        id: &str,
        event: &Event,
        host: &dyn RuleHost,
    ) -> Result<bool, String> {
        let Some(trigger) = state.reactions.triggers.get(id) else {
            return Ok(false);
        };
        if !Self::matches(state, trigger, event)? || !Self::eligible(state, id, trigger) {
            return Ok(false);
        }
        let captured = capture_trigger(trigger, event)?;
        eval_condition(&captured.condition, state, None, host)
    }

    pub fn activate(
        mut state: State,
        id: &str,
        event: &Event,
        host: &dyn RuleHost,
    ) -> Result<(State, u64), String> {
        if !state.reactions.pending.is_empty()
            || state.pending_choice.is_some()
            || !Self::activatable(&state, id, event, host)?
        {
            return Err("ability is unavailable for manual activation".to_owned());
        }
        let batch = state.reactions.next_batch;
        let reaction_id = state.reactions.next_id;
        let trigger = state
            .reactions
            .triggers
            .get(id)
            .cloned()
            .ok_or_else(|| format!("missing trigger {id}"))?;
        state.reactions.next_batch += 1;
        state = Self::queue_trigger(state, id, &trigger, event, batch, host)?;
        Ok((state, reaction_id))
    }

    pub fn available(state: &State) -> Vec<u64> {
        if state.pending_choice.is_some() || state.reactions.pending.is_empty() {
            return Vec::new();
        }
        let first_batch = state.reactions.pending[0].batch;
        state
            .reactions
            .pending
            .iter()
            .take_while(|r| r.batch == first_batch)
            .map(|r| r.id)
            .collect()
    }

    pub fn resolve(
        state: State,
        id: u64,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (state, pending) = Self::take(state, id)?;
        let result = if eval_condition(&pending.condition, &state, None, host)? {
            let mut marker = TraceEvent::new("reaction_resolved");
            marker.id = Some(id);
            marker.trigger = Some(pending.trigger.clone());
            match run(state, &pending.body, options, host)? {
                TransitionResult::Ok { state: next, trace } => {
                    let mut full = Vec::with_capacity(trace.len() + 1);
                    full.push(marker);
                    full.extend(trace);
                    TransitionResult::Ok {
                        state: next,
                        trace: full,
                    }
                }
                TransitionResult::Chance {
                    state: next,
                    trace,
                    blocked_effect,
                } => {
                    let mut full = Vec::with_capacity(trace.len() + 1);
                    full.push(marker);
                    full.extend(trace);
                    TransitionResult::Chance {
                        state: next,
                        trace: full,
                        blocked_effect,
                    }
                }
            }
        } else {
            let mut marker = TraceEvent::new("reaction_skipped");
            marker.id = Some(id);
            marker.trigger = Some(pending.trigger.clone());
            TransitionResult::Ok {
                state,
                trace: vec![marker],
            }
        };

        after_result(result, options, false, host)
    }

    pub fn preview_transition(
        state: State,
        id: u64,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (state, pending) = Self::take(state, id)?;
        let result = if eval_condition(&pending.condition, &state, None, host)? {
            let mut marker = TraceEvent::new("reaction_resolved");
            marker.id = Some(id);
            marker.trigger = Some(pending.trigger.clone());
            match preview_transition(state, &pending.body, options, host)? {
                TransitionResult::Ok { state: next, trace } => {
                    let mut full = Vec::with_capacity(trace.len() + 1);
                    full.push(marker);
                    full.extend(trace);
                    TransitionResult::Ok {
                        state: next,
                        trace: full,
                    }
                }
                TransitionResult::Chance {
                    state: next,
                    trace,
                    blocked_effect,
                } => {
                    let mut full = Vec::with_capacity(trace.len() + 1);
                    full.push(marker);
                    full.extend(trace);
                    TransitionResult::Chance {
                        state: next,
                        trace: full,
                        blocked_effect,
                    }
                }
            }
        } else {
            let mut marker = TraceEvent::new("reaction_skipped");
            marker.id = Some(id);
            marker.trigger = Some(pending.trigger.clone());
            TransitionResult::Ok {
                state,
                trace: vec![marker],
            }
        };

        after_result(result, options, true, host)
    }

    pub fn preview(
        state: State,
        id: u64,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<PreviewResult, String> {
        match Self::preview_transition(state, id, options, host)? {
            TransitionResult::Ok { state, trace } => Ok(crate::choices::result(state, trace)),
            TransitionResult::Chance {
                state,
                trace,
                blocked_effect,
            } => Ok(PreviewResult::RequiresChance {
                state,
                trace,
                blocked_effect,
            }),
        }
    }

    pub fn reset_turn(mut state: State) -> Result<State, String> {
        if !state.reactions.pending.is_empty()
            || state.pending_choice.is_some()
            || !state.reaction_continuations.is_empty()
            || !state.card_play_snapshots.is_empty()
        {
            return Err("resolve pending reactions before turn reset".to_owned());
        }
        state.reactions.turn_uses.clear();
        state.turn_stats = BTreeMap::new();
        state.card_history.clear();
        Ok(state)
    }

    fn take(mut state: State, id: u64) -> Result<(State, PendingReaction), String> {
        if !Self::available(&state).contains(&id) {
            return Err("reaction is not currently available".to_owned());
        }
        let pos = state
            .reactions
            .pending
            .iter()
            .position(|r| r.id == id)
            .ok_or_else(|| "reaction is not currently available".to_owned())?;
        let pending = state.reactions.pending.remove(pos);
        Ok((state, pending))
    }

    fn matches(state: &State, trigger: &Trigger, event: &Event) -> Result<bool, String> {
        if trigger.event != event.event_type.as_str() {
            return Ok(false);
        }
        if let Some(actor) = &trigger.actor {
            match actor {
                Target::Id(id) if id == &event.actor => {}
                _ => return Ok(false),
            }
        }
        if let Some(role) = &trigger.actor_role {
            let actual = match state.actor(&event.actor)?.role {
                ActorRole::Player => "player",
                ActorRole::Enemy => "enemy",
            };
            if actual != role {
                return Ok(false);
            }
        }
        if let Some(card) = &trigger.card {
            match (card, &event.card) {
                (CardRef::Copy(c), Some(ev_c)) if c == ev_c => {}
                _ => return Ok(false),
            }
        }
        if let Some(filter) = &trigger.card_filter {
            match &event.card_traits {
                Some(traits) => {
                    if !eval_card_filter_traits(filter, traits)? {
                        return Ok(false);
                    }
                }
                None => return Ok(false),
            }
        }
        Ok(true)
    }

    fn eligible(state: &State, id: &str, trigger: &Trigger) -> bool {
        let turn_used = state.reactions.turn_uses.get(id).copied().unwrap_or(0);
        let combat_used = state.reactions.combat_uses.get(id).copied().unwrap_or(0);
        within_limit(turn_used, trigger.max_per_turn)
            && within_limit(combat_used, trigger.max_per_combat)
    }
}

fn within_limit(count: i64, limit: Option<i64>) -> bool {
    match limit {
        None => true,
        Some(max) => count < max,
    }
}

/// Updates `CombatStats` and `TurnStats` for one simultaneous event window.
pub fn record_stats_window(
    mut state: State,
    events: &[Event],
    host: &dyn RuleHost,
) -> Result<State, String> {
    for event in events {
        // CombatStats
        match event.event_type {
            EventType::TurnStartBeforeDraw => {
                if state.actor(&event.actor)?.role == ActorRole::Player {
                    let stats = state.combat_stats.entry(event.actor.clone()).or_default();
                    stats.rounds_started += 1;
                }
            }
            EventType::HpLost => {
                let _ = state.actor(&event.actor)?;
                let val = eval_quantity(&event.amount, &state, None, host)?;
                let stats = state.combat_stats.entry(event.actor.clone()).or_default();
                stats.hp_lost += val;
            }
            EventType::DrawPileShuffled => {
                let _ = state.actor(&event.actor)?;
                let stats = state.combat_stats.entry(event.actor.clone()).or_default();
                stats.shuffles += 1;
            }
            _ => {}
        }

        // TurnStats
        let turn_field = match event.event_type {
            EventType::CardPlayed => Some("cards_played"),
            EventType::AttackPlayed => Some("attacks_played"),
            EventType::SkillPlayed => Some("skills_played"),
            EventType::PowerPlayed => Some("powers_played"),
            EventType::ManualCardDiscarded => Some("manual_discards"),
            EventType::DiscardAction => Some("discard_actions"),
            EventType::CardExhausted => Some("cards_exhausted"),
            EventType::CardDrawn => Some("cards_drawn"),
            EventType::HitDealt => Some("hits_dealt"),
            EventType::StanceChanged => Some("stance_changes"),
            _ => None,
        };
        if let Some(field) = turn_field {
            let _ = state.actor(&event.actor)?;
            let delta = if event.amount.unit == "count" {
                eval_quantity(&event.amount, &state, None, host)?
            } else {
                1
            };
            let stats = state.turn_stats.entry(event.actor.clone()).or_default();
            match field {
                "cards_played" => stats.cards_played += delta,
                "attacks_played" => stats.attacks_played += delta,
                "skills_played" => stats.skills_played += delta,
                "powers_played" => stats.powers_played += delta,
                "manual_discards" => stats.manual_discards += delta,
                "discard_actions" => stats.discard_actions += delta,
                "cards_exhausted" => stats.cards_exhausted += delta,
                "cards_drawn" => stats.cards_drawn += delta,
                "hits_dealt" => stats.hits_dealt += delta,
                "stance_changes" => stats.stance_changes += delta,
                _ => {}
            }
        }
    }
    Ok(state)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{CardFilter, Effect, EffectTarget};
    use crate::program::tests::MockRuleHost;
    use crate::types::Actor;

    fn base_state() -> State {
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 30, 30).unwrap(),
        );
        actors.insert(
            "e".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        State::new(actors, 7).unwrap()
    }

    #[test]
    fn all_39_event_types_and_units_match_elixir() {
        assert_eq!(EventType::ALL.len(), 39);
        for t in EventType::ALL {
            assert_eq!(EventType::from_name(t.as_str()).unwrap(), t);
            let ev = Event::count(t, "p", 1).unwrap();
            assert_eq!(ev.amount.unit, t.unit());
        }
        assert!(Event::new(
            EventType::HitDealt,
            "p",
            Quantity::literal("damage", 5),
            None,
            Some("e".to_owned())
        )
        .is_ok());
        assert!(Event::new(
            EventType::BlockGained,
            "p",
            Quantity::literal("block", 5),
            None,
            Some("e".to_owned())
        )
        .is_err());
    }

    #[test]
    fn trigger_matching_limits_one_shots_and_batch_resolution() {
        let host = MockRuleHost::default();
        let mut state = base_state();

        let gain_block = Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Event("actor".to_owned())),
            amount: Quantity::literal("block", 3),
            source: None,
        });
        let mut t1 = simple_trigger(
            EventType::CardPlayed,
            RuntimeRule::Ast(gain_block.clone()),
            Some(Target::Id("p".to_owned())),
            None,
        );
        t1.max_per_turn = Some(1);
        t1.card_filter = Some(CardFilter::Kind("attack".to_owned()));

        let mut t2 = simple_trigger(
            EventType::CardPlayed,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_energy".to_owned(),
                target: EffectTarget::Target(Target::Id("p".to_owned())),
                amount: Quantity::literal("energy", 1),
                source: None,
            })),
            Some(Target::Id("p".to_owned())),
            None,
        );
        t2.max_per_combat = Some(1);

        state = Reactions::register(state, "t1".to_owned(), t1).unwrap();
        let (s, sched_id) = Reactions::schedule(state, t2).unwrap();
        assert_eq!(sched_id, "@scheduled/0");
        state = s;

        let mut card = crate::catalog::BoardGameCatalog::from_json(include_str!(
            "../../../data/board_game_catalog.json"
        ))
        .unwrap()
        .cards["BGStrike_R"]
            .clone();
        card.kind = "attack".to_owned();

        let ev = Event::new(
            EventType::CardPlayed,
            "p",
            Quantity::literal("count", 1),
            Some("c1".to_owned()),
            None,
        )
        .unwrap()
        .with_card_definition(&card)
        .unwrap();

        state = Reactions::record(state, &ev, &host).unwrap();
        assert_eq!(state.reactions.pending.len(), 2);
        // One-shot scheduled trigger was unregistered immediately upon queueing
        assert!(!state.reactions.triggers.contains_key("@scheduled/0"));
        assert_eq!(Reactions::available(&state), vec![0, 1]);
        assert_eq!(state.turn_stats["p"].cards_played, 1);

        // Second card played in same turn does not re-trigger max_per_turn: 1
        state = Reactions::record(state, &ev, &host).unwrap();
        assert_eq!(state.reactions.pending.len(), 2);
        assert_eq!(Reactions::available(&state), vec![0, 1]);

        // Resolve first reaction
        let res = Reactions::resolve(state, 1, RunOptions::default(), &host).unwrap();
        let TransitionResult::Ok { state, trace } = res else {
            panic!("expected Ok");
        };
        assert_eq!(state.actor("p").unwrap().block, 3);
        assert_eq!(trace[0].op, "reaction_resolved");
        assert_eq!(Reactions::available(&state), vec![0]);

        // Resolve second reaction
        let res = Reactions::resolve(state, 0, RunOptions::default(), &host).unwrap();
        let TransitionResult::Ok { state, .. } = res else {
            panic!("expected Ok");
        };
        assert_eq!(state.actor("p").unwrap().energy, 1);
        assert!(Reactions::available(&state).is_empty());

        // Turn reset clears turn_uses and turn_stats
        let state = Reactions::reset_turn(state).unwrap();
        assert!(state.reactions.turn_uses.is_empty());
        assert!(state.turn_stats.is_empty());
    }
}
