//! Exact Elixir `Spire.*.mechanics/1` and `Spire.State.observe/1` / `Spire.Combat.observe/1`
//! JSON projections (`sim/lib/spire/*.ex`).
//!
//! Unlike `ModelObservation.mechanics/1` (used in `consequence.rs` with `ordering:` collection
//! wrappers), these projections preserve plain arrays, integer capacities/counts, and separate
//! `on_draw` / `on_scry_discard` card fields matching `Spire.Run.observe/1` 1:1.

use std::collections::BTreeSet;

use serde_json::{json, Map, Value};

use crate::ast::{
    AttackRetaliation, CardBonus, CardCostSpec, CardFilter, CardPlayRule, CardPlayRuleConsume,
    CardPlayRuleCost, CardRef, Condition, DieControl, Effect, EffectTarget, EnemyRecovery,
    EnemyRegrowth, EnemySelection, HitBonus, HitTargets, HpLossCap, OrbModifier, PowerRestriction,
    Program, Quantity, QuantityExpr, Rule, RunItemEffect, RunItemHandoff, Target, Trigger,
};
use crate::card_play::history_copy_eligible_filter;
use crate::catalog::{
    Card, EncounterReward, EnemyDefinition, EnemyMove, EnemyPattern, OptionEncounter, Potion,
    Power, Relic, ResetRetention, RunEventOption, RunEventRule,
};
use crate::enemies::{m2b_host, EnemyIntentOps, EnemyMoveOps, EnemyPatternOps, EnemyRegrowthOps};
use crate::powers::ActivePowerOps;
use crate::state::State;
use crate::subsystems::{OrbsOps, PoisonOps};
use crate::types::{Actor, Combat, CombatAction, OrbType, RuntimeRule, Stance};

const SHIV_CAPACITY: i64 = 5;

pub fn literal_q(unit: &str, value: i64) -> Value {
    json!({
        "op": "literal",
        "unit": unit,
        "value": value,
    })
}

pub fn target_mechanics(t: &Target) -> Value {
    match t {
        Target::Id(id) => json!(id),
        Target::Binding(name) => json!({ "binding": name }),
        Target::Event(name) => json!({ "event_binding": name }),
    }
}

pub fn card_ref_mechanics(c: &CardRef) -> Value {
    match c {
        CardRef::Copy(id) => json!(id),
        CardRef::Binding(name) => json!({ "binding": name }),
    }
}

pub fn card_filter_mechanics(f: &CardFilter) -> Value {
    match f {
        CardFilter::Flag(name, value) => json!({
            "op": "flag",
            "flag": name,
            "value": value,
        }),
        CardFilter::Kind(kind) => json!({ "op": "kind", "kind": kind }),
        CardFilter::Rarity(rarity) => json!({ "op": "rarity", "rarity": rarity }),
        CardFilter::Tag(tag) => json!({ "op": "tag", "tag": tag }),
        CardFilter::All(args) => json!({
            "op": "all",
            "arguments": args.iter().map(card_filter_mechanics).collect::<Vec<_>>(),
        }),
        CardFilter::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(card_filter_mechanics).collect::<Vec<_>>(),
        }),
        CardFilter::Not(inner) => json!({
            "op": "not",
            "arguments": [card_filter_mechanics(inner)],
        }),
    }
}

pub fn enemy_selection_mechanics(sel: &EnemySelection) -> Value {
    match sel.scope.as_str() {
        "all_enemies" if sel.anchor.is_none() => json!({ "scope": "all_enemies" }),
        "ally_in_row" => json!({
            "scope": "ally_in_row",
            "anchor": sel.anchor.as_ref().map(target_mechanics),
            "trait": sel.trait_name,
        }),
        _ => json!({
            "scope": sel.scope,
            "anchor": sel.anchor.as_ref().map(target_mechanics),
        }),
    }
}

#[inline(never)]
pub fn quantity_mechanics(q: &Quantity) -> Value {
    let mut obj = match &q.expression {
        QuantityExpr::Literal(v) => json!({
            "op": "literal",
            "value": v,
        }),
        QuantityExpr::Conditional(condition, yes, no) => json!({
            "op": "conditional",
            "condition": condition_mechanics(condition),
            "yes": quantity_mechanics(yes),
            "no": quantity_mechanics(no),
        }),
        QuantityExpr::CardCount(owner, zone, filter) => json!({
            "op": "card_count",
            "owner": target_mechanics(owner),
            "zone": zone,
            "filter": card_filter_mechanics(filter),
        }),
        QuantityExpr::Resource(id, resource) => json!({
            "op": "resource",
            "actor": target_mechanics(id),
            "resource": resource,
        }),
        QuantityExpr::CardBonus(owner, traits, fixed_zero) => json!({
            "op": "card_bonus",
            "owner": target_mechanics(owner),
            "traits": traits,
            "fixed_zero": fixed_zero,
        }),
        QuantityExpr::TurnStat(id, field) => json!({
            "op": "turn_stat",
            "actor": target_mechanics(id),
            "field": field,
        }),
        QuantityExpr::CombatStat(id, field) => json!({
            "op": "combat_stat",
            "actor": target_mechanics(id),
            "field": field,
        }),
        QuantityExpr::As(inner) => json!({
            "op": "as",
            "input": quantity_mechanics(inner),
        }),
        QuantityExpr::Add(left, right) => json!({
            "op": "add",
            "left": quantity_mechanics(left),
            "right": quantity_mechanics(right),
        }),
        QuantityExpr::Subtract(left, right) => json!({
            "op": "subtract",
            "floor": 0,
            "left": quantity_mechanics(left),
            "right": quantity_mechanics(right),
        }),
        QuantityExpr::Multiply(qty, count) => json!({
            "op": "multiply",
            "input": quantity_mechanics(qty),
            "count": quantity_mechanics(count),
        }),
        QuantityExpr::Scale(qty, factor) => json!({
            "op": "scale",
            "input": quantity_mechanics(qty),
            "factor": factor,
        }),
        QuantityExpr::EventAmount => json!({ "op": "event_amount" }),
        QuantityExpr::Saved => json!({ "op": "saved" }),
        QuantityExpr::SelectionCount => json!({ "op": "selection_count" }),
        QuantityExpr::IntendedHits(actor) => json!({
            "op": "intended_hits",
            "actor": target_mechanics(actor),
        }),
        QuantityExpr::LivingSummons(actor) => json!({
            "op": "living_summons",
            "actor": target_mechanics(actor),
        }),
        QuantityExpr::Shared(resource) => json!({
            "op": "shared",
            "resource": resource,
        }),
        QuantityExpr::PlayedCard(resource) => json!({
            "op": "played_card",
            "resource": resource,
        }),
        QuantityExpr::Power(resource) => json!({
            "op": "power",
            "resource": resource,
        }),
    };
    if let Value::Object(ref mut m) = obj {
        m.insert("unit".to_owned(), json!(q.unit));
    }
    obj
}

#[inline(never)]
pub fn condition_mechanics(cond: &Condition) -> Value {
    match cond {
        Condition::CardRetentionGranted(owner, card) => json!({
            "op": "card_retention_granted",
            "owner": target_mechanics(owner),
            "card": card_ref_mechanics(card),
        }),
        Condition::HistoryMatch(owner, cost, card) => json!({
            "op": "history_match",
            "owner": target_mechanics(owner),
            "cost": quantity_mechanics(cost),
            "current_card": card.as_ref().map(card_ref_mechanics),
            "scope": "any_player_this_turn",
            "cost_rules": "copying_player_current_cost",
        }),
        Condition::CardIn(owner, card, zone) => json!({
            "op": "card_in",
            "owner": target_mechanics(owner),
            "card": card_ref_mechanics(card),
            "zone": zone,
        }),
        Condition::StanceIs(owner, stance) => json!({
            "op": "stance_is",
            "owner": target_mechanics(owner),
            "stance": stance,
        }),
        Condition::DefeatedAlly(selection) => json!({
            "op": "defeated_ally",
            "selection": enemy_selection_mechanics(selection),
        }),
        Condition::DieRolled => json!({ "op": "die_rolled", "arguments": [] }),
        Condition::All(args) => json!({
            "op": "all",
            "arguments": args.iter().map(condition_mechanics).collect::<Vec<_>>(),
        }),
        Condition::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(condition_mechanics).collect::<Vec<_>>(),
        }),
        Condition::Not(inner) => json!({
            "op": "not",
            "arguments": [condition_mechanics(inner)],
        }),
        Condition::Eq(l, r) => json!({
            "op": "eq",
            "arguments": [quantity_mechanics(l), quantity_mechanics(r)],
        }),
        Condition::Lt(l, r) => json!({
            "op": "lt",
            "arguments": [quantity_mechanics(l), quantity_mechanics(r)],
        }),
        Condition::Lte(l, r) => json!({
            "op": "lte",
            "arguments": [quantity_mechanics(l), quantity_mechanics(r)],
        }),
        Condition::Gt(l, r) => json!({
            "op": "gt",
            "arguments": [quantity_mechanics(l), quantity_mechanics(r)],
        }),
        Condition::Gte(l, r) => json!({
            "op": "gte",
            "arguments": [quantity_mechanics(l), quantity_mechanics(r)],
        }),
    }
}

pub fn trigger_mechanics(t: &Trigger) -> Result<Value, String> {
    Ok(json!({
        "event": t.event,
        "actor": t.actor.as_ref().map(target_mechanics),
        "actor_role": t.actor_role,
        "card": t.card.as_ref().map(card_ref_mechanics),
        "card_filter": t.card_filter.as_ref().map(card_filter_mechanics),
        "body": rule_mechanics(&t.body)?,
        "condition": condition_mechanics(&t.condition),
        "resolution_condition": condition_mechanics(&t.resolution_condition),
        "max_per_turn": t.max_per_turn,
        "max_per_combat": t.max_per_combat,
    }))
}

pub fn die_control_mechanics(c: &DieControl) -> Value {
    json!({
        "mode": c.mode,
        "delta": c.delta,
        "max_uses": c.max_uses,
        "condition": condition_mechanics(&c.condition),
    })
}

pub fn card_cost_spec_mechanics(cost: &CardCostSpec) -> Value {
    match cost {
        CardCostSpec::Fixed(q) => quantity_mechanics(q),
        CardCostSpec::XCost(xc) => json!({
            "op": "x_cost",
            "unit": "energy",
            "waived": xc.waived,
            "minimum": quantity_mechanics(&xc.minimum),
            "maximum": "available_energy_and_miracles",
            "free_play_x": literal_q("energy", 0),
            "discard_order": {
                "op": "fixed_sort_key",
                "key": literal_q("count", 11),
            },
        }),
    }
}

#[inline(never)]
pub fn card_mechanics(card: &Card) -> Result<Value, String> {
    let intrinsic = card
        .intrinsic
        .iter()
        .map(trigger_mechanics)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "cost": card_cost_spec_mechanics(&card.cost),
        "printed_cost": card.printed_cost.as_ref().map(card_cost_spec_mechanics),
        "kind": card.kind,
        "body": rule_mechanics(&card.body)?,
        "target": card.target,
        "destination": card.destination,
        "playable": card.playable,
        "copyable": card.copyable,
        "replayable": card.replayable,
        "copyable_by_history": card.copyable_by_history,
        "unplayable_destination": card.unplayable_destination,
        "play_condition": condition_mechanics(&card.play_condition),
        "retain": card.retain,
        "ethereal": card.ethereal,
        "exhaust_destination": card.exhaust_destination,
        "intrinsic": intrinsic,
        "on_scry_discard": card.on_scry_discard.as_deref().map(rule_mechanics).transpose()?,
        "on_draw": card.on_draw.as_deref().map(rule_mechanics).transpose()?,
        "rarity": card.rarity,
        "character": card.character,
        "tags": card.tags,
        "contains_strike": card.contains_strike,
        "recoverable_from_exhaust": card.recoverable_from_exhaust,
        "purgeable": card.purgeable,
        "on_master_deck_remove": card.on_master_deck_remove.as_deref().map(rule_mechanics).transpose()?,
        "upgrade": card.upgrade.as_deref().map(card_mechanics).transpose()?,
    }))
}

fn reset_retention_mechanics(r: &ResetRetention) -> Value {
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
        "amount": quantity_mechanics(&amount),
    })
}

fn card_play_rule_mechanics(r: &CardPlayRule) -> Value {
    let cost = match &r.cost {
        CardPlayRuleCost::Keyword(kw) => json!(kw),
        CardPlayRuleCost::Quantity(q) => quantity_mechanics(q),
    };
    let consume = match &r.consume {
        CardPlayRuleConsume::Keyword(kw) => json!(kw),
        CardPlayRuleConsume::Count(n) => literal_q("count", *n),
    };
    json!({
        "filter": card_filter_mechanics(&r.filter),
        "cost": cost,
        "destination": r.destination,
        "consume": consume,
        "copies": literal_q("count", r.copies),
        "consume_at": "card_start",
    })
}

fn card_bonus_mechanics(b: &CardBonus) -> Value {
    json!({
        "filter": card_filter_mechanics(&b.filter),
        "amount": quantity_mechanics(&b.amount),
        "cost_requirement": b.cost_requirement,
    })
}

fn hit_bonus_mechanics(b: &HitBonus) -> Value {
    let mut map = serde_json::Map::new();
    map.insert("op".to_owned(), json!("hit_bonus"));
    map.insert("applies_to".to_owned(), json!(b.applies_to));
    map.insert("condition".to_owned(), condition_mechanics(&b.condition));
    map.insert("amount".to_owned(), quantity_mechanics(&b.amount));
    if b.binding != "owner" {
        map.insert("binding".to_owned(), json!(b.binding));
    }
    Value::Object(map)
}

fn orb_modifier_mechanics(m: &OrbModifier) -> Value {
    json!({
        "orb": m.orb,
        "timing": m.timing,
        "op": m.op,
        "amount": m.amount.as_ref().map(quantity_mechanics),
    })
}

fn hp_loss_cap_mechanics(cap: &HpLossCap) -> Value {
    json!({
        "op": "hp_loss_cap",
        "limit": quantity_mechanics(&cap.limit),
        "scope": "until_next_turn",
        "accounts_for": "hp_lost_this_turn",
        "reapplication": "tighten_remaining",
        "protects": ["damage", "direct_hp_loss"],
    })
}

fn attack_retaliation_mechanics(ret: &AttackRetaliation) -> Value {
    json!({
        "damage": quantity_mechanics(&ret.damage),
        "timing": "attack_played",
        "scope": "targeted_once",
        "requires_ongoing_combat": true,
    })
}

fn enemy_recovery_mechanics(rec: &EnemyRecovery) -> Value {
    json!({
        "heal": quantity_mechanics(&rec.heal),
        "next_index": rec.next_index,
        "strength": rec.strength.as_ref().map(quantity_mechanics),
        "clear": rec.clear,
    })
}

fn enemy_regrowth_mechanics(reg: &EnemyRegrowth) -> Value {
    json!({
        "hp": quantity_mechanics(&reg.hp),
        "condition": "living_same_group",
        "timing": "round_start",
    })
}

fn power_restriction_mechanics(r: &PowerRestriction) -> Value {
    if r.op == "block_card_play" {
        json!({ "op": "block_card_play" })
    } else {
        json!({
            "op": "card_play_budget",
            "resource": "card_plays_remaining",
            "spend": literal_q("count", r.spend),
            "minimum_to_play": literal_q("count", r.minimum_to_play),
            "consume_at": "card_start",
            "exempt_tags": r.exempt_tags,
        })
    }
}

#[inline(never)]
pub fn power_mechanics(p: &Power) -> Result<Value, String> {
    let mut map = Map::new();
    let triggers = p
        .triggers
        .iter()
        .map(trigger_mechanics)
        .collect::<Result<Vec<_>, _>>()?;
    map.insert("triggers".to_owned(), Value::Array(triggers));
    map.insert(
        "active".to_owned(),
        match &p.active {
            Some(t) => trigger_mechanics(t)?,
            None => Value::Null,
        },
    );
    map.insert(
        "hp_loss_cap".to_owned(),
        p.hp_loss_cap
            .as_ref()
            .map(hp_loss_cap_mechanics)
            .unwrap_or(Value::Null),
    );
    map.insert(
        "turn_bonuses".to_owned(),
        Value::Array(p.turn_bonuses.iter().map(quantity_mechanics).collect()),
    );
    map.insert("blocked_gains".to_owned(), json!(p.blocked_gains));
    map.insert(
        "reset_retention".to_owned(),
        Value::Array(
            p.reset_retention
                .iter()
                .map(reset_retention_mechanics)
                .collect(),
        ),
    );
    map.insert(
        "card_rules".to_owned(),
        Value::Array(p.card_rules.iter().map(card_play_rule_mechanics).collect()),
    );
    map.insert(
        "card_bonuses".to_owned(),
        Value::Array(p.card_bonuses.iter().map(card_bonus_mechanics).collect()),
    );
    map.insert(
        "hit_bonuses".to_owned(),
        Value::Array(p.hit_bonuses.iter().map(hit_bonus_mechanics).collect()),
    );
    map.insert(
        "orb_modifiers".to_owned(),
        Value::Array(p.orb_modifiers.iter().map(orb_modifier_mechanics).collect()),
    );
    map.insert(
        "card_block_bonus".to_owned(),
        p.card_block_bonus
            .as_ref()
            .map(quantity_mechanics)
            .unwrap_or(Value::Null),
    );
    map.insert("stacking".to_owned(), json!(p.stacking));
    map.insert("trigger_resolution".to_owned(), json!(p.trigger_resolution));
    map.insert("duration".to_owned(), json!(p.duration));
    map.insert(
        "restriction".to_owned(),
        p.restriction
            .as_ref()
            .map(power_restriction_mechanics)
            .unwrap_or(Value::Null),
    );
    map.insert(
        "max_stacks".to_owned(),
        p.max_stacks
            .map(|n| literal_q("count", n))
            .unwrap_or(Value::Null),
    );

    if p.skip_end_turn_discard {
        map.insert("skip_end_turn_discard".to_owned(), json!(true));
    }
    if let Some(q) = &p.hp_floor {
        map.insert("hp_floor".to_owned(), quantity_mechanics(q));
    }
    if let Some(rec) = &p.enemy_recovery {
        map.insert("enemy_recovery".to_owned(), enemy_recovery_mechanics(rec));
    }
    if let Some(reg) = &p.regrowth {
        map.insert("regrowth".to_owned(), enemy_regrowth_mechanics(reg));
    }
    if let Some(q) = &p.escape_gold_cost {
        map.insert("escape_gold_cost".to_owned(), quantity_mechanics(q));
    }
    if let Some(ret) = &p.attack_retaliation {
        map.insert(
            "attack_retaliation".to_owned(),
            attack_retaliation_mechanics(ret),
        );
    }
    if let Some(fr) = &p.facing_role {
        map.insert("facing_role".to_owned(), json!(fr));
    }
    if let Some(exp) = &p.expiry {
        map.insert("expiry".to_owned(), rule_mechanics(exp)?);
    }
    if !p.death_arrival.is_empty() {
        let items = p
            .death_arrival
            .iter()
            .map(rule_mechanics)
            .collect::<Result<Vec<_>, _>>()?;
        map.insert("death_arrival".to_owned(), Value::Array(items));
    }
    if let Some(q) = &p.incoming_hit_cap {
        map.insert("incoming_hit_cap".to_owned(), quantity_mechanics(q));
    }
    if let Some(q) = &p.outgoing_damage_cap {
        map.insert("outgoing_damage_cap".to_owned(), quantity_mechanics(q));
    }
    if let Some(q) = &p.incoming_hit_bonus {
        map.insert("incoming_hit_bonus".to_owned(), quantity_mechanics(q));
    }
    if let Some(q) = &p.block_after_damage {
        map.insert("block_after_damage".to_owned(), quantity_mechanics(q));
    }
    if let Some(q) = &p.lethal_revival {
        map.insert("lethal_revival".to_owned(), quantity_mechanics(q));
    }

    Ok(Value::Object(map))
}

pub fn potion_mechanics(p: &Potion) -> Result<Value, String> {
    Ok(json!({
        "body": p.body.as_deref().map(rule_mechanics).transpose()?,
        "outside_combat": p.outside_combat,
        "price": p.price.as_ref().map(quantity_mechanics),
        "lethal_revival": p.lethal_revival.as_ref().map(quantity_mechanics),
        "die_control": p.die_control.as_ref().map(die_control_mechanics),
    }))
}

#[inline(never)]
pub fn relic_mechanics(r: &Relic) -> Result<Value, String> {
    let hooks = r
        .run_hooks
        .iter()
        .map(|h| {
            let effects = h
                .effects
                .iter()
                .map(rule_mechanics)
                .collect::<Result<Vec<_>, _>>()?;
            Ok::<_, String>(json!({
                "event": h.event,
                "effects": effects,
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
        "abilities": power_mechanics(&r.abilities)?,
        "run_hooks": hooks,
        "price": r.price.as_ref().map(quantity_mechanics),
        "charges": r.charges.as_ref().map(quantity_mechanics),
        "consume_on": r.consume_on,
        "payment": r.payment,
        "inventory_marker": r.inventory_marker,
        "orb_board": r.orb_board,
        "stored_resource": stored_resource,
        "die_control": r.die_control.as_ref().map(die_control_mechanics),
    }))
}

pub fn encounter_reward_mechanics(reward: &EncounterReward) -> Value {
    let mut map = Map::new();
    map.insert("gold".to_owned(), literal_q("gold", reward.gold));
    map.insert("potion".to_owned(), json!(reward.potion));
    map.insert("relic".to_owned(), json!(reward.relic));
    map.insert("upgrade".to_owned(), json!(reward.upgrade));
    if reward.card_reward {
        map.insert("card_reward".to_owned(), json!(true));
    }
    Value::Object(map)
}

pub fn enemy_move_mechanics(m: &EnemyMove) -> Result<Value, String> {
    let branches: Vec<Value> = m
        .branches
        .iter()
        .map(|b| {
            json!({
                "condition": condition_mechanics(&b.items.0),
                "next_index": b.items.1,
            })
        })
        .collect();
    Ok(json!({
        "body": rule_mechanics(&m.body)?,
        "faces": m.faces,
        "intent": rule_mechanics(&m.intent)?,
        "facing": m.facing.as_deref().map(rule_mechanics).transpose()?,
        "sleep_until": m.sleep_until.as_ref().map(condition_mechanics),
        "next_index": m.next_index,
        "acts_last": m.acts_last,
        "branches": branches,
    }))
}

pub fn enemy_pattern_mechanics(p: &EnemyPattern) -> Result<Value, String> {
    let script = p
        .script
        .iter()
        .map(enemy_move_mechanics)
        .collect::<Result<Vec<_>, _>>()?;
    let die_moves = p
        .die_moves
        .iter()
        .map(enemy_move_mechanics)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "script": script,
        "die_moves": die_moves,
        "loop_start": p.loop_start,
        "setup": rule_mechanics(&p.setup)?,
    }))
}

pub fn enemy_definition_mechanics(def: &EnemyDefinition) -> Result<Value, String> {
    Ok(json!({
        "starting_hp": literal_q("hp", def.hp),
        "traits": def.traits,
        "pattern": enemy_pattern_mechanics(&def.pattern)?,
    }))
}

pub fn run_item_effect_mechanics(e: &RunItemEffect) -> Value {
    json!({
        "op": e.op,
        "amount": e.amount.as_ref().map(quantity_mechanics),
        "filter": e.filter.as_ref().map(card_filter_mechanics),
        "minimum": literal_q("count", e.minimum),
    })
}

pub fn run_item_handoff_mechanics(h: &RunItemHandoff) -> Value {
    json!({
        "op": "run_item_handoff",
        "owner": target_mechanics(&h.owner),
        "effect": run_item_effect_mechanics(&h.effect),
    })
}

pub fn run_event_rule_mechanics(rule: &RunEventRule) -> Value {
    json!({
        "op": rule.op,
        "amount": quantity_mechanics(&rule.amount),
        "card_tag": rule.card_tag,
        "card_rarity": rule.card_rarity,
        "die_success": rule.die_success,
        "relic": rule.relic,
        "character": rule.character,
        "rarities": rule.rarities,
    })
}

pub fn run_event_option_mechanics(option: &RunEventOption) -> Value {
    let encounter_kind = match &option.encounter {
        None => Value::Null,
        Some(OptionEncounter::Explicit(_)) => json!("boss"),
        Some(OptionEncounter::Kind(k)) => json!(k),
    };
    let die_faces: Vec<Value> = option
        .die_faces
        .iter()
        .map(|f| literal_q("die_face", *f))
        .collect();

    json!({
        "key": option.key,
        "stage": option.stage,
        "next_stage": option.next_stage,
        "effects": option.effects.iter().map(run_event_rule_mechanics).collect::<Vec<_>>(),
        "min_gold": literal_q("gold", option.min_gold),
        "requirements": {
            "cards": literal_q("count", option.min_cards),
            "upgrades": literal_q("count", option.min_upgrades),
            "transforms": literal_q("count", option.min_transforms),
            "relics": literal_q("count", option.min_relics),
            "potions": literal_q("count", option.min_potions),
            "die_faces": die_faces,
            "die_success": option.die_success,
            "revealed_card_slot": option.revealed_card_slot,
            "no_removable_revealed": option.no_removable_revealed,
        },
        "encounter": option.encounter.is_some(),
        "encounter_kind": encounter_kind,
        "encounter_room": option.encounter_room,
        "combat_reward": option.combat_reward.as_ref().map(encounter_reward_mechanics),
        "opens_shop": option.opens_shop,
    })
}

pub fn effect_mechanics(e: &Effect) -> Value {
    let mut map = Map::new();
    map.insert("op".to_owned(), json!(e.op));
    let is_sel = matches!(e.target, EffectTarget::Selection(_));
    map.insert(
        "target".to_owned(),
        match &e.target {
            EffectTarget::Selection(sel) => enemy_selection_mechanics(sel),
            EffectTarget::Target(t) => target_mechanics(t),
        },
    );
    map.insert("amount".to_owned(), quantity_mechanics(&e.amount));
    if let Some(src) = &e.source {
        map.insert("source".to_owned(), target_mechanics(src));
    } else if e.op == "reroll_enemy_die" {
        map.insert("scope".to_owned(), json!("enemy_intents"));
        map.insert("retriggers_lock".to_owned(), json!(false));
    } else if e.op == "apply_poison" && is_sel {
        map.insert("scarce_allocation".to_owned(), json!("random_target_order"));
    }
    Value::Object(map)
}

#[inline(never)]
pub fn rule_mechanics(rule: &Rule) -> Result<Value, String> {
    match rule {
        Rule::Runtime(r) => runtime_rule_mechanics(r),
        Rule::Program(p) => match p {
            Program::Sequence(rules) => {
                let items = rules
                    .iter()
                    .map(rule_mechanics)
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(json!({
                    "op": "sequence",
                    "effects": items,
                }))
            }
            Program::Conditional { condition, yes, no } => Ok(json!({
                "op": "conditional",
                "condition": condition_mechanics(condition),
                "yes": rule_mechanics(yes)?,
                "no": rule_mechanics(no)?,
            })),
            Program::EachEnemy { selection, body } => Ok(json!({
                "op": "each_enemy",
                "selection": enemy_selection_mechanics(selection),
                "body": rule_mechanics(body)?,
                "order": "actor_id",
                "candidates": "living_on_entry",
                "skip_defeated": true,
            })),
            Program::Repeat { count, body } => Ok(json!({
                "op": "repeat",
                "count": quantity_mechanics(count),
                "body": rule_mechanics(body)?,
            })),
            Program::Snapshot { quantity, body } => Ok(json!({
                "op": "snapshot",
                "quantity": quantity_mechanics(quantity),
                "body": rule_mechanics(body)?,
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
                "owner": target_mechanics(owner),
                "from": from,
                "to": to,
                "reason": reason,
                "timing": "simultaneous",
                "filter": card_filter_mechanics(filter),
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
                "source": target_mechanics(source),
                "targets": match targets {
                    HitTargets::Selection(sel) => enemy_selection_mechanics(sel),
                    HitTargets::Targets(ts) => Value::Array(ts.iter().map(target_mechanics).collect()),
                },
                "amounts": amounts.iter().map(quantity_mechanics).collect::<Vec<_>>(),
                "count": quantity_mechanics(count),
            })),
        },
        Rule::Effect(e) => Ok(effect_mechanics(e)),
        Rule::Orbs(o) => Ok(json!({
            "op": o.op,
            "owner": target_mechanics(&o.owner),
            "orb": o.orb_type,
            "count": quantity_mechanics(&o.count),
        })),
        Rule::CardEconomy(e) => Ok(json!({
            "op": e.op,
            "owner": target_mechanics(&e.owner),
            "cost": e.cost.as_ref().map(quantity_mechanics),
            "card": e.card.as_ref().map(card_ref_mechanics),
            "body": e.body.as_deref().map(rule_mechanics).transpose()?,
            "otherwise": e.otherwise.as_deref().map(rule_mechanics).transpose()?,
        })),
        Rule::HpLossGuard(g) => Ok(json!({
            "op": "guard_hp_loss",
            "owner": target_mechanics(&g.owner),
            "card": card_ref_mechanics(&g.card),
            "count": quantity_mechanics(&g.count),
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
                "owner": target_mechanics(&s.owner),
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
            "trigger": trigger_mechanics(&d.trigger)?,
        })),
        Rule::SelectedHits(s) => {
            let mut map = Map::new();
            map.insert("op".to_owned(), json!(s.op));
            map.insert("source".to_owned(), target_mechanics(&s.source));
            map.insert(
                "target".to_owned(),
                s.target
                    .as_ref()
                    .map(target_mechanics)
                    .unwrap_or(Value::Null),
            );
            map.insert(
                "amounts".to_owned(),
                Value::Array(s.amounts.iter().map(quantity_mechanics).collect()),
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
            "hit": rule_mechanics(&d.hit)?,
            "bonus": rule_mechanics(&d.bonus)?,
            "eligibility": condition_mechanics(&d.condition),
            "eligibility_timing": "before_hit",
            "reward_timing": "same_hit",
        })),
        Rule::RunItemEffect(e) => Ok(run_item_effect_mechanics(e)),
        Rule::RunItemHandoff(h) => Ok(run_item_handoff_mechanics(h)),
        Rule::PotionReward(p) => Ok(json!({
            "op": "offer_potions",
            "owner": target_mechanics(&p.owner),
            "count": quantity_mechanics(&p.count),
            "from": "hidden_potion_deck",
        })),
        Rule::DieAbilityCopy(d) => Ok(json!({
            "op": "copy_die_relic_ability",
            "owner": target_mechanics(&d.owner),
            "faces": d.faces.iter().map(|f| literal_q("die_face", *f)).collect::<Vec<_>>(),
            "fallback": rule_mechanics(&d.fallback)?,
            "scope": "owned_noncopier_die_abilities",
        })),
        Rule::DrawAndPlay(d) => Ok(json!({
            "op": "draw_and_play",
            "owner": target_mechanics(&d.owner),
            "count": quantity_mechanics(&d.count),
            "drawn": d.drawn,
            "timing": "choose_each_after_previous_play",
            "energy": literal_q("energy", 0),
        })),
        Rule::DrawBranch(d) => Ok(json!({
            "op": "draw_branch",
            "owner": target_mechanics(&d.owner),
            "count": literal_q("count", 1),
            "filter": card_filter_mechanics(&d.filter),
            "matched": rule_mechanics(&d.matched)?,
            "unmatched": rule_mechanics(&d.unmatched)?,
            "examines": "actually_drawn_card",
            "matched_card_binding": "drawn",
            "timing": "after_mandatory_draw_callback",
        })),
        Rule::TimedPower(t) => Ok(json!({
            "op": "timed_power",
            "owner": target_mechanics(&t.owner),
            "power": power_mechanics(&t.power)?,
            "remaining": quantity_mechanics(&t.remaining),
            "unit": "rounds",
            "activation": t.activation,
            "expiry": t.expiry.as_deref().map(rule_mechanics).transpose()?,
            "instances": "independent",
            "tick": "chosen_ability_resolution",
        })),
        Rule::VirtualAttack(v) => {
            if v.op == "finish_virtual_attack" {
                Ok(json!({
                    "op": "finish_virtual_attack",
                    "owner": target_mechanics(&v.owner),
                }))
            } else {
                Ok(json!({
                    "op": "virtual_attack",
                    "owner": target_mechanics(&v.owner),
                    "body": rule_mechanics(&v.body)?,
                    "history": v.history.as_deref().map(card_mechanics).transpose()?,
                    "attack_plays": literal_q("count", 1),
                    "card_plays": literal_q("count", 0),
                    "spends_card_budget": false,
                }))
            }
        }
        Rule::Shivs(s) => match s.op.as_str() {
            "gain_shivs" | "shiv_overflow" => Ok(json!({
                "op": s.op,
                "owner": target_mechanics(&s.owner),
                "count": s.count.as_ref().map(quantity_mechanics),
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
                    "owner": target_mechanics(&s.owner),
                    "body": {
                        "op": "hits",
                        "kind": "shiv_token",
                        "source": target_mechanics(&s.owner),
                        "targets": [target_mechanics(target)],
                        "amounts": [quantity_mechanics(&dmg)],
                        "count": literal_q("count", 1),
                    },
                    "history": Value::Null,
                    "attack_plays": literal_q("count", 1),
                    "card_plays": literal_q("count", 0),
                    "spends_card_budget": false,
                });
                let surrogate = crate::subsystems::ShivsOps::surrogate("@shiv-token", dmg);
                Ok(json!({
                    "op": s.op,
                    "owner": target_mechanics(&s.owner),
                    "target": target_mechanics(target),
                    "bonus_damage": quantity_mechanics(&bonus),
                    "attack": attack,
                    "history": {
                        "template": card_mechanics(&surrogate)?,
                        "additional_snapshot_scope": "token_specific_hit_bonuses",
                        "source": "nonphysical",
                        "timing": "before_attack",
                    },
                    "tokens_spent": literal_q("count", if s.op == "use_shiv" { 1 } else { 0 }),
                }))
            }
            other => Err(format!("unknown Shivs op: {other}")),
        },
        Rule::CardAttachment(a) => {
            if a.op == "release_card_attachment" {
                Ok(json!({
                    "op": "release_card_attachment",
                    "owner": target_mechanics(&a.owner),
                    "card": card_ref_mechanics(&a.card),
                    "destination": "discard",
                }))
            } else {
                Ok(json!({
                    "op": "attach_card",
                    "owner": target_mechanics(&a.owner),
                    "card": card_ref_mechanics(&a.card),
                    "target": a.target.as_ref().map(target_mechanics),
                    "power": a.power.as_deref().map(power_mechanics).transpose()?,
                    "damage": a.damage.as_ref().map(quantity_mechanics),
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
                "owner": target_mechanics(&s.owner),
                "template": card_mechanics(&s.template)?,
                "count": quantity_mechanics(&s.count),
                "source": "shared_physical_supply",
                "destination": s.destination,
                "matching": if shared_face { "status_face_or_mechanics" } else { "immutable_mechanics" },
                "insufficient_supply": "take_available",
            }))
        }
        Rule::EnemyEscape(e) => Ok(json!({
            "op": "enemy_escape",
            "owner": target_mechanics(&e.owner),
            "row_player": target_mechanics(&e.row_player),
            "defeat": false,
        })),
        Rule::Summon(s) => {
            let roster = if s.hidden_roster {
                Vec::new()
            } else {
                s.roster
                    .iter()
                    .map(enemy_definition_mechanics)
                    .collect::<Result<Vec<_>, _>>()?
            };
            let selection = if s.pool.is_some() {
                "draw_without_replacement"
            } else {
                "ordered"
            };
            Ok(json!({
                "op": "summon_enemy",
                "owner": target_mechanics(&s.owner),
                "roster": roster,
                "hidden_roster": s.hidden_roster,
                "inherit_boss": s.inherit_boss,
                "on_arrival": s.on_arrival.as_deref().map(rule_mechanics).transpose()?,
                "count": quantity_mechanics(&s.count),
                "limit": s.limit.map(|l| literal_q("count", l)),
                "placement": s.placement,
                "selection": selection,
            }))
        }
        Rule::HistoryCopy(h) => {
            let elig = history_copy_eligible_filter();
            Ok(json!({
                "op": "copy_last_matching_history",
                "owner": target_mechanics(&h.owner),
                "cost": quantity_mechanics(&h.cost),
                "target": h.target.as_ref().map(target_mechanics),
                "scope": "any_player_this_turn",
                "cost_rules": "copying_player_current_cost",
                "eligibility": card_filter_mechanics(&elig),
            }))
        }
        Rule::Autoplay(a) => Ok(json!({
            "op": "autoplay_card",
            "owner": target_mechanics(&a.owner),
            "card": card_ref_mechanics(&a.card),
            "from": a.from,
            "target": a.target.as_ref().map(target_mechanics),
            "body": a.body.as_deref().map(rule_mechanics).transpose()?,
            "energy_cost": "free",
            "cleanup": a.cleanup,
            "copies": literal_q("count", a.copies),
            "on_skip": a.on_skip,
        })),
        Rule::Scry(s) => Ok(json!({
            "op": "scry",
            "owner": target_mechanics(&s.owner),
            "count": quantity_mechanics(&s.count),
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
            map.insert("owner".to_owned(), target_mechanics(&g.owner));
            map.insert("scope".to_owned(), json!(g.scope));
            map.insert(
                "card".to_owned(),
                g.card
                    .as_ref()
                    .map(card_ref_mechanics)
                    .unwrap_or(Value::Null),
            );
            map.insert("expires".to_owned(), json!("leaving_hand_or_end_turn"));
            if let Some(amt) = &g.amount {
                map.insert("amount".to_owned(), quantity_mechanics(amt));
                map.insert("applies_to".to_owned(), json!("fixed_costs"));
            }
            Ok(Value::Object(map))
        }
        Rule::CardRetention(r) => Ok(json!({
            "op": "retain_card",
            "owner": target_mechanics(&r.owner),
            "card": card_ref_mechanics(&r.card),
            "expires": "end_turn_discard",
        })),
        Rule::DrawControl(d) => Ok(json!({
            "op": "set_draw_blocked",
            "owner": target_mechanics(&d.owner),
            "blocked": d.blocked,
            "expires": "next_turn_reset",
        })),
        Rule::CardMove(m) => Ok(json!({
            "op": "move_card",
            "owner": target_mechanics(&m.owner),
            "card": card_ref_mechanics(&m.card),
            "from": m.from,
            "to": m.to,
            "reason": m.reason,
        })),
        Rule::PowerChange(p) => Ok(json!({
            "op": p.op,
            "owner": target_mechanics(&p.owner),
            "power": power_mechanics(&p.power)?,
            "amount": quantity_mechanics(&p.amount),
        })),
        Rule::Shuffle(s) => Ok(json!({
            "op": "shuffle_draw_pile",
            "owner": target_mechanics(&s.owner),
            "preserve_known_contents": true,
            "reveal_order": false,
        })),
        Rule::ChooseCards(c) => {
            let after_selection = match c.after_selection.as_deref() {
                Some(r) => rule_mechanics(r)?,
                None => rule_mechanics(&Rule::empty_sequence())?,
            };
            Ok(json!({
                "op": "choose_cards",
                "owner": target_mechanics(&c.owner),
                "zone": c.zone,
                "minimum": quantity_mechanics(&c.minimum),
                "maximum": quantity_mechanics(&c.maximum),
                "body": rule_mechanics(&c.body)?,
                "filter": card_filter_mechanics(&c.filter),
                "condition": condition_mechanics(&c.condition),
                "timing": c.timing,
                "order_by": c.order_by,
                "after_selection": after_selection,
            }))
        }
        Rule::ChooseOption(c) => {
            let options = c
                .options
                .iter()
                .map(rule_mechanics)
                .collect::<Result<Vec<_>, _>>()?;
            Ok(json!({
                "op": "choose_option",
                "owner": target_mechanics(&c.owner),
                "options": options,
            }))
        }
        Rule::ChoosePlayer(c) => Ok(json!({
            "op": if c.all { "each_player" } else { "choose_player" },
            "owner": target_mechanics(&c.owner),
            "body": rule_mechanics(&c.body)?,
            "scope": "living_players",
            "auto_single": c.auto_single,
        })),
        Rule::ChooseEnemy(c) => Ok(json!({
            "op": "choose_enemy",
            "owner": target_mechanics(&c.owner),
            "scope": c.scope,
            "exclude": c.exclude.iter().map(target_mechanics).collect::<Vec<_>>(),
            "optional": c.optional,
            "if_none": rule_mechanics(&c.if_none)?,
            "body": rule_mechanics(&c.body)?,
        })),
    }
}

#[inline(never)]
pub fn runtime_rule_mechanics(rule: &RuntimeRule) -> Result<Value, String> {
    match rule {
        RuntimeRule::Ast(r) => rule_mechanics(r),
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
                "owner": target_mechanics(&c.owner),
                "copy": c.copy.as_ref().map(card_ref_mechanics),
                "kind": c.kind,
            })),
            "play_history_card_copy" => Ok(json!({
                "op": "play_history_card_copy",
                "owner": target_mechanics(&c.owner),
                "history_id": c.history,
                "target": c.target.as_ref().map(target_mechanics),
                "x_energy": c.x_energy.as_ref().map(quantity_mechanics),
                "retained_last_turn": c.retained_last_turn.as_ref().map(quantity_mechanics),
                "eligibility": c.eligibility.as_ref().map(card_filter_mechanics),
                "energy_cost": "free",
                "cleanup": "vanish",
                "copies_cannot_be_copied": true,
            })),
            "play_card_copy" => Ok(json!({
                "op": "play_card_copy",
                "owner": target_mechanics(&c.owner),
                "source": c.source.as_ref().map(card_ref_mechanics),
                "target": c.target.as_ref().map(target_mechanics),
                "x_energy": c.x_energy.as_ref().map(quantity_mechanics),
                "retained_last_turn": c.retained_last_turn.as_ref().map(quantity_mechanics),
                "eligibility": c.eligibility.as_ref().map(card_filter_mechanics),
                "energy_cost": "free",
                "cleanup": "vanish",
                "copies_cannot_be_copied": true,
            })),
            other => Err(format!("unknown CardCopy op: {other}")),
        },
        RuntimeRule::CardHistory(h) => Ok(json!({
            "op": "record_card_body_start",
            "owner": target_mechanics(&h.owner),
            "card": card_ref_mechanics(&h.card),
        })),
        RuntimeRule::CardReplay(r) => Ok(json!({
            "op": "resume_original_card",
            "owner": target_mechanics(&r.owner),
            "card": card_ref_mechanics(&r.card),
            "target": r.target.as_ref().map(target_mechanics),
            "body": runtime_rule_mechanics(&r.body)?,
            "x_energy": literal_q("energy", r.x_energy),
            "retained_last_turn": literal_q("count", r.retained_last_turn),
            "manual_play": literal_q("count", r.manual_play),
        })),
        RuntimeRule::FinishScry(f) => Ok(json!({
            "op": "finish_scry_discards",
            "owner": target_mechanics(&f.owner),
            "cards": f.cards.iter().map(card_ref_mechanics).collect::<Vec<_>>(),
        })),
        RuntimeRule::FinishCard(f) => Ok(json!({
            "op": "finish_card",
            "owner": target_mechanics(&f.owner),
            "card": card_ref_mechanics(&f.card),
            "kind": f.kind,
            "destination": f.destination,
            "force_destination": f.force_destination,
        })),
    }
}

fn observe_orb_rules(state: &State) -> Value {
    let mut supply = Map::new();
    let mut effects = Map::new();
    for orb in [OrbType::Dark, OrbType::Frost, OrbType::Lightning] {
        let name = OrbsOps::orb_type_name(orb);
        supply.insert(
            name.to_owned(),
            json!({
                "capacity": OrbsOps::supply_cap(orb),
                "remaining": OrbsOps::remaining(state, orb),
            }),
        );
        let passive = match orb {
            OrbType::Dark => Value::Null,
            OrbType::Frost => json!({
                "op": "gain_block",
                "target": {"binding": "self"},
                "amount": literal_q("block", 1),
            }),
            OrbType::Lightning => json!({
                "op": "damage",
                "target": {"binding": "chosen_enemy"},
                "source": {"binding": "self"},
                "amount": literal_q("damage", 1),
            }),
        };
        let evoke = match orb {
            OrbType::Dark => json!({
                "op": "damage",
                "target": {"binding": "chosen_enemy"},
                "source": {"binding": "self"},
                "amount": literal_q("damage", 3),
            }),
            OrbType::Frost => json!({
                "op": "gain_block",
                "target": {"binding": "self"},
                "amount": literal_q("block", 2),
            }),
            OrbType::Lightning => json!({
                "op": "damage",
                "target": {"binding": "chosen_enemy"},
                "source": {"binding": "self"},
                "amount": literal_q("damage", 2),
            }),
        };
        effects.insert(
            name.to_owned(),
            json!({
                "end_turn": passive,
                "evoke": evoke,
            }),
        );
    }
    json!({
        "supply": Value::Object(supply),
        "effects": Value::Object(effects),
    })
}

fn hidden_draw_copies(state: &State) -> BTreeSet<&str> {
    let mut hidden_cards = BTreeSet::new();
    for zones in state.zones.values() {
        let mut known: BTreeSet<&str> = zones.known_top.iter().map(String::as_str).collect();
        known.extend(zones.known_draw.iter().map(String::as_str));
        for copy in &zones.draw {
            if !known.contains(copy.as_str()) {
                hidden_cards.insert(copy.as_str());
            }
        }
    }

    hidden_cards
}

fn observe_reactions_public(state: &State, hidden_cards: &BTreeSet<&str>) -> Result<Value, String> {
    let mut hidden_ids = BTreeSet::new();
    for (id, trigger) in &state.reactions.triggers {
        if trigger.card.as_ref().is_some_and(
            |c| matches!(c, CardRef::Copy(copy) if hidden_cards.contains(copy.as_str())),
        ) {
            hidden_ids.insert(id.clone());
        }
    }

    let mut triggers = Map::new();
    for (id, trigger) in &state.reactions.triggers {
        if !hidden_ids.contains(id) {
            triggers.insert(id.clone(), trigger_mechanics(trigger)?);
        }
    }

    let pending: Vec<Value> = state
        .reactions
        .pending
        .iter()
        .map(|p| {
            Ok(json!({
                "id": p.id,
                "batch": p.batch,
                "trigger": p.trigger,
                "body": runtime_rule_mechanics(&p.body)?,
                "condition": condition_mechanics(&p.condition),
            }))
        })
        .collect::<Result<Vec<_>, String>>()?;

    let mut turn_uses = Map::new();
    for (k, v) in &state.reactions.turn_uses {
        if !hidden_ids.contains(k) {
            turn_uses.insert(k.clone(), json!(v));
        }
    }
    let mut combat_uses = Map::new();
    for (k, v) in &state.reactions.combat_uses {
        if !hidden_ids.contains(k) {
            combat_uses.insert(k.clone(), json!(v));
        }
    }
    let one_shots: Vec<String> = state
        .reactions
        .one_shots
        .iter()
        .filter(|id| !hidden_ids.contains(*id))
        .cloned()
        .collect();

    Ok(json!({
        "triggers": Value::Object(triggers),
        "pending": pending,
        "turn_uses": Value::Object(turn_uses),
        "combat_uses": Value::Object(combat_uses),
        "next_id": state.reactions.next_id,
        "next_batch": state.reactions.next_batch,
        "one_shots": one_shots,
        "next_schedule": state.reactions.next_schedule,
    }))
}

/// Public combat-state observation matching `Spire.State.observe/1` (`sim/lib/spire/state.ex:115-171`).
#[inline(never)]
pub fn state_observe(state: &State) -> Result<Value, String> {
    let mut actors = Map::new();
    for (id, actor) in &state.actors {
        actors.insert(
            id.clone(),
            serde_json::to_value(actor).map_err(|e| format!("actor serialize: {e}"))?,
        );
    }

    let mut summons = Map::new();
    for (id, entry) in &state.summons {
        summons.insert(id.clone(), json!({ "owner": entry.owner }));
    }

    let death_arrivals: Vec<String> = state.death_arrivals.keys().cloned().collect();
    let mut regrowing: Vec<String> = EnemyRegrowthOps::eligible(state)?
        .into_iter()
        .map(|(id, _)| id)
        .collect();
    regrowing.sort();

    let card_history: Vec<Value> = state
        .card_history
        .iter()
        .map(|entry| {
            Ok(json!({
                "id": entry.id,
                "owner": entry.owner,
                "source": entry.source,
                "fixed_zero": entry.fixed_zero,
                "x_energy": literal_q("energy", entry.x_energy),
                "card": card_mechanics(&entry.card)?,
            }))
        })
        .collect::<Result<Vec<_>, String>>()?;

    let mut card_attachments = Map::new();
    for (card, entry) in &state.card_attachments {
        card_attachments.insert(
            card.clone(),
            json!({
                "id": entry.id,
                "owner": entry.owner,
                "target": entry.target,
                "phase": entry.phase,
                "power": power_mechanics(&entry.power)?,
                "damage": literal_q("damage", entry.damage),
            }),
        );
    }

    let mut enemy_intents = Map::new();
    for (id, rule) in &state.enemy_intents {
        enemy_intents.insert(id.clone(), runtime_rule_mechanics(rule)?);
    }

    let mut stances = Map::new();
    for (id, stance) in &state.stances {
        let name = match stance {
            Stance::Neutral => "neutral",
            Stance::Calm => "calm",
            Stance::Wrath => "wrath",
        };
        stances.insert(
            id.clone(),
            json!({
                "stance": name,
                "hit_bonus": literal_q("damage", stance.hit_bonus()),
                "exit_energy": literal_q("energy", stance.exit_energy()),
                "end_turn_damage": literal_q("damage", stance.end_turn_damage()),
            }),
        );
    }

    let orb_rules = observe_orb_rules(state);
    let miracle_rules = json!({
        "capacity": literal_q("count", Actor::MIRACLE_CAP),
        "use": {
            "tokens_spent": literal_q("count", 1),
            "energy_gained": literal_q("energy", 1),
        },
        "ordinary_energy_cap": literal_q("energy", Actor::ENERGY_CAP),
        "direct_card_payment": "energy_first_then_miracles",
        "token_lifetime": "combat",
    });
    let poison_rules = json!({
        "resource": "poison",
        "capacity": literal_q("poison", PoisonOps::CAPACITY),
        "scope": "all_enemies",
        "scarce_area_allocation": "random_target_order",
        "end_turn": {
            "op": "proc_poison",
            "resource": "poison",
            "hp_per_token": literal_q("hp", 1),
            "consumes_tokens": false,
            "ignores_block": true,
        }
    });

    let mut zones = Map::new();
    for (id, piles) in &state.zones {
        let mut discounts = Map::new();
        for (copy, amt) in &piles.cost_discounts {
            discounts.insert(copy.clone(), literal_q("energy", *amt));
        }
        let mut discard = piles.discard.clone();
        discard.sort();
        zones.insert(
            id.clone(),
            json!({
                "draw_count": piles.draw.len(),
                "hand": piles.hand,
                "discard": discard,
                "discard_top": piles.discard.last(),
                "exhaust": piles.exhaust,
                "supply": piles.supply,
                "playing": piles.playing,
                "powers": piles.powers,
                "scry": piles.scry,
                "attached": piles.attached,
                "draw_blocked": piles.draw_blocked,
                "retained": piles.retained,
                "retain_grants": piles.retain_grants,
                "free_grants": piles.free_grants,
                "cost_discounts": Value::Object(discounts),
                "known_top": piles.known_top,
                "known_draw": piles.known_draw_tail().collect::<Vec<_>>(),
            }),
        );
    }

    let hidden_cards = hidden_draw_copies(state);
    let reactions = observe_reactions_public(state, &hidden_cards)?;
    let card_copies: std::collections::BTreeMap<_, _> = state
        .card_copies
        .iter()
        .filter(|(copy, _)| !hidden_cards.contains(copy.as_str()))
        .collect();
    let mut die_controls = Map::new();
    for (id, ctrl) in &state.die_controls {
        die_controls.insert(id.clone(), die_control_mechanics(ctrl));
    }

    let mut powers = Map::new();
    for (owner, owner_powers) in &state.powers {
        let mut inner = Map::new();
        for (key, entry) in owner_powers {
            let mut val = json!({
                "definition": power_mechanics(&entry.definition)?,
                "stacks": entry.stacks,
            });
            if entry.definition.active.is_some() {
                val.as_object_mut().unwrap().insert(
                    "active_uses_remaining".to_owned(),
                    json!(ActivePowerOps::remaining(state, owner, key)),
                );
            }
            inner.insert(key.clone(), val);
        }
        powers.insert(owner.clone(), Value::Object(inner));
    }

    let mut potions = Map::new();
    for (owner, inv) in &state.potions {
        let items: Vec<Value> = inv
            .items
            .iter()
            .map(potion_mechanics)
            .collect::<Result<Vec<_>, _>>()?;
        potions.insert(
            owner.clone(),
            json!({
                "limit": literal_q("count", inv.limit as i64),
                "items": items,
            }),
        );
    }

    let mut potion_offers = Map::new();
    for (owner, offers) in &state.potion_offers {
        let items: Vec<Value> = offers
            .iter()
            .map(potion_mechanics)
            .collect::<Result<Vec<_>, _>>()?;
        potion_offers.insert(owner.clone(), Value::Array(items));
    }

    let pending_choice = match &state.pending_choice {
        None => Value::Null,
        Some(ch) => json!({
            "spec": runtime_rule_mechanics(&ch.spec)?,
            "minimum": ch.minimum,
            "maximum": ch.maximum,
            "candidates": ch.candidates,
            "continuation": ch.continuation.iter().map(runtime_rule_mechanics).collect::<Result<Vec<_>, _>>()?,
            "completion": ch.completion.as_ref().map(|c| json!({
                "owner": c.owner,
                "copy": c.copy,
            })),
            "ethereal": ch.ethereal,
        }),
    };

    let reaction_continuations = state
        .reaction_continuations
        .iter()
        .map(|c| runtime_rule_mechanics(&c.body))
        .collect::<Result<Vec<_>, _>>()?;

    let mut turn_stats = Map::new();
    let mut combat_stats = Map::new();
    for id in state.actors.keys() {
        let ts = state.turn_stats.get(id).cloned().unwrap_or_default();
        turn_stats.insert(
            id.clone(),
            serde_json::to_value(ts).map_err(|e| format!("turn_stats: {e}"))?,
        );
        let cs = state.combat_stats.get(id).cloned().unwrap_or_default();
        combat_stats.insert(
            id.clone(),
            serde_json::to_value(cs).map_err(|e| format!("combat_stats: {e}"))?,
        );
    }

    let run_item_request = match &state.run_item_request {
        None => Value::Null,
        Some(req) => run_item_handoff_mechanics(req),
    };

    Ok(json!({
        "actors": Value::Object(actors),
        "enemy_layout": {
            "rows": state.enemy_layout.rows,
            "bosses": state.enemy_layout.bosses,
            "player_rows": state.enemy_layout.player_rows,
        },
        "escaped": state.escaped,
        "summons": Value::Object(summons),
        "death_arrivals": death_arrivals,
        "regrowing": regrowing,
        "card_copies": card_copies,
        "card_history": card_history,
        "play_stack": state.play_stack,
        "card_attachments": Value::Object(card_attachments),
        "hp_loss_guards": state.hp_loss_guards,
        "enemy_intents": Value::Object(enemy_intents),
        "stances": Value::Object(stances),
        "shivs": state.shivs,
        "orb_rules": orb_rules,
        "miracle_rules": miracle_rules,
        "poison": state.poison,
        "poison_rules": poison_rules,
        "zones": Value::Object(zones),
        "reactions": reactions,
        "die": state.die,
        "die_controls": Value::Object(die_controls),
        "die_control_uses": state.die_control_uses,
        "powers": Value::Object(powers),
        "potions": Value::Object(potions),
        "run_item_request": run_item_request,
        "potion_deck_count": state.potion_deck.as_ref().map_or(0, |d| d.len()),
        "potion_offers": Value::Object(potion_offers),
        "pending_choice": pending_choice,
        "reaction_continuations": reaction_continuations,
        "turn_stats": Value::Object(turn_stats),
        "combat_stats": Value::Object(combat_stats),
    }))
}

pub fn observe_combat_action(action: &CombatAction) -> Result<Value, String> {
    let encoded = crate::codec::encode_combat_action(action)?;
    serde_json::from_str(&encoded).map_err(|e| format!("parse encoded combat action: {e}"))
}

/// Public combat observation matching `Spire.Combat.observe/1` (`sim/lib/spire/combat.ex:421-466`).
#[inline(never)]
pub fn combat_observe(combat: &Combat) -> Result<Value, String> {
    let zones = combat.state.zones(&combat.player)?;
    let mut visible: Vec<&String> = Vec::new();
    for pile in [
        &zones.hand,
        &zones.discard,
        &zones.exhaust,
        &zones.playing,
        &zones.powers,
        &zones.scry,
        &zones.attached,
        &zones.known_top,
        &zones.known_draw,
        &zones.supply,
    ] {
        visible.extend(pile.iter());
    }

    let mut cards = Map::new();
    for copy in visible {
        let card = combat.catalog.card_in_state(&combat.state, copy)?;
        cards.insert(copy.clone(), card_mechanics(card)?);
    }

    let mut enemy_rules = Map::new();
    for (id, pattern) in &combat.enemy_rules {
        enemy_rules.insert(id.clone(), enemy_pattern_mechanics(pattern)?);
    }

    let mut enemy_tracks = Map::new();
    let mut enemy_intents = Map::new();
    for (id, track) in &combat.enemy_tracks {
        enemy_tracks.insert(
            id.clone(),
            serde_json::to_value(track).map_err(|e| format!("track serialize: {e}"))?,
        );
        let intent_val = match track.selection {
            None => Value::Null,
            Some(_) => {
                let mv = EnemyPatternOps::move_for(&combat.enemy_rules[id], track)?;
                let status = EnemyMoveOps::idle_status(
                    mv,
                    &combat.state,
                    &EnemyIntentOps::bindings(id, &combat.player),
                    &m2b_host(),
                )?;
                let mut val = enemy_move_mechanics(mv)?;
                if let Value::Object(ref mut m) = val {
                    m.insert("idle_status".to_owned(), json!(status));
                }
                val
            }
        };
        enemy_intents.insert(id.clone(), intent_val);
    }

    let legal_actions = combat
        .legal_actions()?
        .iter()
        .map(observe_combat_action)
        .collect::<Result<Vec<_>, _>>()?;

    Ok(json!({
        "state": state_observe(&combat.state)?,
        "phase": combat.phase,
        "turn": combat.turn,
        "player": combat.player,
        "encounter_reward": combat.encounter_reward.as_ref().map(encounter_reward_mechanics),
        "enemy_order": combat.enemy_order,
        "cards": Value::Object(cards),
        "enemy_rules": Value::Object(enemy_rules),
        "enemy_tracks": Value::Object(enemy_tracks),
        "pending_intents": combat.pending_intents,
        "end_protected": combat.end_protected,
        "ethereal_reactions": combat.ethereal_reactions,
        "wrath_end_pending": combat.wrath_end_pending,
        "enemy_intents": Value::Object(enemy_intents),
        "remaining_enemies": combat.remaining_enemies,
        "acting_enemy": combat.acting_enemy,
        "legal_actions": legal_actions,
    }))
}
