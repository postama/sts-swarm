//! Combat mechanics subsystems matching Elixir `:spire` (`Orbs`, `OrbModifier`,
//! `Shivs`, `Poison`, `StanceChange`, `Miracles`, `Scry`, `FinishScry`, `Draw`,
//! `DrawAndPlay`, `DrawBranch`, `DrawCallback`, `DrawControl`, `Shuffle`, `Potion`,
//! `PotionInventory`, `PotionReward`).

use std::collections::BTreeMap;

use crate::ast::{
    Autoplay, CardMove, CardRef, ChooseEnemy, ChooseOption, Condition, DrawAndPlay, DrawBranch,
    DrawControl, Effect, EffectTarget, EnemySelection, FinishScry, HitTargets, OrbModifier, Orbs,
    PotionReward, Program, Quantity, Rule, Scry, Shivs, Shuffle, StanceChange, StructTag, Target,
    Trigger, VirtualAttack,
};
use crate::card_play::CardMoveOps;
use crate::catalog::{Card, Catalog, Potion};
use crate::eval::{
    bind_quantity_play, bind_quantity_targets, eval_card_filter, eval_quantity, resolve_card_copy,
    resolve_enemy_selection, resolve_target_id, Bindings, EvalHost, PlayContext,
};
use crate::events::{simple_trigger, Event, EventType, Reactions};
use crate::powers::{DieControlOps, PowerOps};
use crate::program::{
    bind_quantity_counts, bind_rule_context, bind_rule_event, bind_rule_targets,
    preview_transition, run, HostRuleOutcome, RuleHost, RunOptions,
};
use crate::resolver::{
    BlockedEffect, DrawCallbackTrace, LethalRevival, PoisonAllocation, Resolver, TraceEvent,
    TransitionResult,
};
use crate::state::State;
use crate::types::{
    Actor, ActorRole, CombatAction, OrbType, Outcome, PendingChoice, PotionInventory, RuntimeRule,
    Stance,
};

/// Typed changes to Orb passive/evoke magnitude and targeting matching `Spire.OrbModifier`.
pub struct OrbModifierOps;

impl OrbModifierOps {
    pub fn applicable(
        state: &State,
        owner: &str,
        orb: &str,
        timing: &str,
    ) -> Vec<(OrbModifier, i64)> {
        let mut out = Vec::new();
        if let Some(powers) = state.powers.get(owner) {
            for entry in powers.values() {
                if entry.stacks <= 0 {
                    continue;
                }
                for modifier in &entry.definition.orb_modifiers {
                    if (modifier.orb == "all" || modifier.orb == orb)
                        && (modifier.timing == "both" || modifier.timing == timing)
                    {
                        out.push((modifier.clone(), entry.stacks));
                    }
                }
            }
        }
        out
    }

    pub fn amount(
        modifiers: &[(OrbModifier, i64)],
        unit: &str,
        owner: &str,
    ) -> Result<Vec<Quantity>, String> {
        let mut out = Vec::new();
        for (modifier, stacks) in modifiers {
            if modifier.op == "bonus" {
                if let Some(amt) = &modifier.amount {
                    let bound = bind_quantity_targets(amt, &Bindings::with_self(owner))?;
                    let played = bind_quantity_play(
                        &bound,
                        &PlayContext {
                            power_stacks: Some(*stacks),
                            ..PlayContext::default()
                        },
                    )?;
                    out.push(Quantity {
                        struct_tag: Default::default(),
                        unit: unit.to_owned(),
                        expression: crate::ast::QuantityExpr::As(Box::new(played)),
                    });
                }
            }
        }
        Ok(out)
    }

    pub fn is_row(modifiers: &[(OrbModifier, i64)]) -> bool {
        modifiers.iter().any(|(m, _)| m.op == "chosen_row")
    }
}

/// Orb supply, channeling, evoking, passives, and slot management matching `Spire.Orbs`.
pub struct OrbsOps;

impl OrbsOps {
    pub const SUPPLY_DARK: usize = 3;
    pub const SUPPLY_FROST: usize = 6;
    pub const SUPPLY_LIGHTNING: usize = 6;

    pub const OPERATIONS: [&'static str; 10] = [
        "evoke_orb",
        "remove_orb",
        "orb_evoke",
        "channel_orb",
        "place_orb",
        "orb_passive",
        "gain_orb_slots",
        "remove_all_orbs",
        "recurse_orb",
        "repeat_orb_passive",
    ];

    pub fn supply_cap(orb: OrbType) -> usize {
        match orb {
            OrbType::Dark => Self::SUPPLY_DARK,
            OrbType::Frost => Self::SUPPLY_FROST,
            OrbType::Lightning => Self::SUPPLY_LIGHTNING,
        }
    }

    pub fn parse_orb_type(name: &str) -> Result<OrbType, String> {
        match name {
            "dark" => Ok(OrbType::Dark),
            "frost" => Ok(OrbType::Frost),
            "lightning" => Ok(OrbType::Lightning),
            other => Err(format!("unknown orb type: {other}")),
        }
    }

    pub fn orb_type_name(orb: OrbType) -> &'static str {
        match orb {
            OrbType::Dark => "dark",
            OrbType::Frost => "frost",
            OrbType::Lightning => "lightning",
        }
    }

    pub fn setup(mut state: State, owner: &str) -> Result<State, String> {
        let mut actor = Self::owner_actor(&state, owner)?.clone();
        match actor.orb_board {
            Some(board) => {
                actor.orb_slots = board.initial_slots();
                actor.orbs.clear();
                state.put_actor(owner, actor)?;
                Ok(state)
            }
            None => Ok(state),
        }
    }

    pub fn finish(state: State, owner: &str) -> Result<State, String> {
        let actor = Self::owner_actor(&state, owner)?;
        if actor.orb_board.is_some() {
            Self::setup(state, owner)
        } else {
            Self::clear(state, owner)
        }
    }

    pub fn clear(state: State, owner: &str) -> Result<State, String> {
        let actor = Self::owner_actor(&state, owner)?.clone();
        Self::replace_held(state, owner, actor, Vec::new())
    }

    pub fn queue_passives(mut state: State, owner: &str) -> Result<State, String> {
        let orbs = Self::owner_actor(&state, owner)?.orbs.clone();
        for orb_type in orbs {
            if orb_type == OrbType::Dark {
                continue;
            }
            let body = RuntimeRule::Ast(Rule::Orbs(Orbs {
                op: "orb_passive".to_owned(),
                owner: Target::Id(owner.to_owned()),
                orb_type: Some(Self::orb_type_name(orb_type).to_owned()),
                count: Quantity::literal("count", 1),
            }));
            let trig = simple_trigger(
                EventType::TurnEnd,
                body,
                Some(Target::Id(owner.to_owned())),
                None,
            );
            let (next, _) = Reactions::schedule(state, trig)?;
            state = next;
        }
        Ok(state)
    }

    pub fn remaining(state: &State, orb_type: OrbType) -> usize {
        let held: usize = state
            .actors
            .values()
            .map(|a| a.orbs.iter().filter(|&&o| o == orb_type).count())
            .sum();
        Self::supply_cap(orb_type).saturating_sub(held)
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for orb_type in [OrbType::Dark, OrbType::Frost, OrbType::Lightning] {
            let held: usize = state
                .actors
                .values()
                .map(|a| a.orbs.iter().filter(|&&o| o == orb_type).count())
                .sum();
            if held > Self::supply_cap(orb_type) {
                return Err("Orb supply exceeded".to_owned());
            }
        }
        Ok(())
    }

    pub fn resolve(
        mut state: State,
        rule: &Orbs,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<(State, Vec<TraceEvent>, RuntimeRule), String> {
        if !Self::OPERATIONS.contains(&rule.op.as_str()) {
            return Err(format!("unknown Orbs op: {}", rule.op));
        }
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let actor = Self::owner_actor(&state, &owner)?.clone();

        match rule.op.as_str() {
            "recurse_orb" => {
                let body = Self::select(&state, &owner, |orb_type| {
                    let t_name = Self::orb_type_name(orb_type);
                    let evoke = Self::evoke_body(&owner, orb_type, 1);
                    let channel = RuntimeRule::Ast(Rule::Orbs(Orbs {
                        op: "channel_orb".to_owned(),
                        owner: Target::Id(owner.clone()),
                        orb_type: Some(t_name.to_owned()),
                        count: Quantity::literal("count", 1),
                    }));
                    RuntimeRule::sequence(vec![evoke, channel])
                })?;
                Ok((state, Vec::new(), body))
            }
            "repeat_orb_passive" => {
                let times = eval_quantity(&rule.count, &state, catalog, host)?;
                let types: Vec<OrbType> = actor
                    .orbs
                    .iter()
                    .copied()
                    .filter(|&t| t != OrbType::Dark)
                    .collect();
                let body = Self::select_types(&owner, &types, |orb_type| {
                    let passive = Rule::Orbs(Orbs {
                        op: "orb_passive".to_owned(),
                        owner: Target::Id(owner.clone()),
                        orb_type: Some(Self::orb_type_name(orb_type).to_owned()),
                        count: Quantity::literal("count", 1),
                    });
                    RuntimeRule::Ast(Rule::Program(Program::Repeat {
                        count: Quantity::literal("count", times),
                        body: Box::new(passive),
                    }))
                });
                Ok((state, Vec::new(), body))
            }
            "remove_all_orbs" => {
                let removed = actor.orbs.clone();
                state = Self::clear(state, &owner)?;
                let mut tr = TraceEvent::new("remove_all_orbs");
                tr.owner = Some(owner);
                tr.metadata = Some(serde_json::json!({
                    "orbs": removed.iter().map(|o| Self::orb_type_name(*o)).collect::<Vec<_>>()
                }));
                Ok((state, vec![tr], RuntimeRule::empty_sequence()))
            }
            "gain_orb_slots" => {
                let delta = eval_quantity(&rule.count, &state, catalog, host)?;
                let before_slots = actor.orb_slots;
                let next_slots = ((before_slots as i64) + delta).max(0) as usize;
                let mut next_actor = actor;
                next_actor.orb_slots = next_slots;
                state.put_actor(&owner, next_actor)?;
                let mut tr = TraceEvent::new("gain_orb_slots");
                tr.owner = Some(owner);
                tr.before_count = Some(before_slots as i64);
                tr.after_count = Some(next_slots as i64);
                Ok((state, vec![tr], RuntimeRule::empty_sequence()))
            }
            "channel_orb" => {
                let type_str = rule
                    .orb_type
                    .as_deref()
                    .ok_or_else(|| "channel_orb missing orb type".to_owned())?;
                let orb_type = Self::parse_orb_type(type_str)?;
                let place = RuntimeRule::Ast(Rule::Orbs(Orbs {
                    op: "place_orb".to_owned(),
                    owner: Target::Id(owner.clone()),
                    orb_type: Some(type_str.to_owned()),
                    count: Quantity::literal("count", 1),
                }));
                let body = if actor.orb_slots == 0 {
                    RuntimeRule::empty_sequence()
                } else if actor.orbs.len() < actor.orb_slots {
                    if Self::available(&state, orb_type) {
                        place
                    } else {
                        RuntimeRule::empty_sequence()
                    }
                } else {
                    Self::select(&state, &owner, |chosen| {
                        RuntimeRule::sequence(vec![
                            Self::evoke_body(&owner, chosen, 1),
                            place.clone(),
                        ])
                    })?
                };
                Ok((state, Vec::new(), body))
            }
            "place_orb" => {
                let type_str = rule
                    .orb_type
                    .as_deref()
                    .ok_or_else(|| "place_orb missing orb type".to_owned())?;
                let orb_type = Self::parse_orb_type(type_str)?;
                let can_place =
                    actor.orbs.len() < actor.orb_slots && Self::available(&state, orb_type);
                if can_place {
                    let mut next_actor = actor;
                    // Match Elixir `Spire.Orbs` (`[orb_type | actor.orbs]`).
                    next_actor.orbs.insert(0, orb_type);
                    state.put_actor(&owner, next_actor)?;
                }
                let mut tr = TraceEvent::new("channel_orb");
                tr.owner = Some(owner);
                tr.kind = Some(type_str.to_owned());
                tr.applied = Some(can_place);
                Ok((state, vec![tr], RuntimeRule::empty_sequence()))
            }
            "evoke_orb" => {
                let times = eval_quantity(&rule.count, &state, catalog, host)?;
                let body = if times == 0 {
                    RuntimeRule::empty_sequence()
                } else {
                    Self::select(&state, &owner, |orb_type| {
                        Self::evoke_body(&owner, orb_type, times)
                    })?
                };
                Ok((state, Vec::new(), body))
            }
            "remove_orb" => {
                let type_str = rule
                    .orb_type
                    .as_deref()
                    .ok_or_else(|| "remove_orb missing orb type".to_owned())?;
                let orb_type = Self::parse_orb_type(type_str)?;
                let Some(pos) = actor.orbs.iter().position(|&o| o == orb_type) else {
                    return Err("chosen Orb is absent".to_owned());
                };
                let mut next_orbs = actor.orbs.clone();
                next_orbs.remove(pos);
                state = Self::replace_held(state, &owner, actor, next_orbs)?;
                let mut tr = TraceEvent::new("remove_orb");
                tr.owner = Some(owner);
                tr.kind = Some(type_str.to_owned());
                Ok((state, vec![tr], RuntimeRule::empty_sequence()))
            }
            "orb_evoke" => {
                let type_str = rule
                    .orb_type
                    .as_deref()
                    .ok_or_else(|| "orb_evoke missing orb type".to_owned())?;
                let orb_type = Self::parse_orb_type(type_str)?;
                let mut tr = TraceEvent::new("orb_evoke");
                tr.owner = Some(owner.clone());
                tr.kind = Some(type_str.to_owned());
                let body = Self::effect(&state, &owner, orb_type, "evoke", host)?;
                Ok((state, vec![tr], body))
            }
            "orb_passive" => {
                let type_str = rule
                    .orb_type
                    .as_deref()
                    .ok_or_else(|| "orb_passive missing orb type".to_owned())?;
                let orb_type = Self::parse_orb_type(type_str)?;
                if actor.orbs.contains(&orb_type) {
                    let mut tr = TraceEvent::new("orb_passive");
                    tr.owner = Some(owner.clone());
                    tr.kind = Some(type_str.to_owned());
                    let body = Self::effect(&state, &owner, orb_type, "passive", host)?;
                    Ok((state, vec![tr], body))
                } else {
                    Ok((state, Vec::new(), RuntimeRule::empty_sequence()))
                }
            }
            _ => unreachable!(),
        }
    }

    fn replace_held(
        mut state: State,
        owner: &str,
        mut actor: Actor,
        orbs: Vec<OrbType>,
    ) -> Result<State, String> {
        let mut counts = BTreeMap::new();
        for &o in &orbs {
            *counts.entry(o).or_insert(0usize) += 1;
        }
        let mut filtered = Vec::with_capacity(state.reactions.pending.len());
        for reaction in state.reactions.pending {
            let keep = match &reaction.body {
                RuntimeRule::Ast(Rule::Orbs(o))
                    if o.op == "orb_passive"
                        && matches!(&o.owner, Target::Id(id) if id == owner) =>
                {
                    if let Some(t_str) = &o.orb_type {
                        if let Ok(t) = Self::parse_orb_type(t_str) {
                            let rem = counts.entry(t).or_insert(0);
                            if *rem > 0 {
                                *rem -= 1;
                                true
                            } else {
                                false
                            }
                        } else {
                            true
                        }
                    } else {
                        true
                    }
                }
                _ => true,
            };
            if keep {
                filtered.push(reaction);
            }
        }
        state.reactions.pending = filtered;
        actor.orbs = orbs;
        state.put_actor(owner, actor)?;
        Ok(state)
    }

    fn available(state: &State, orb_type: OrbType) -> bool {
        Self::remaining(state, orb_type) > 0
    }

    fn owner_actor<'a>(state: &'a State, owner: &str) -> Result<&'a Actor, String> {
        let actor = state.actor(owner)?;
        if actor.role != ActorRole::Player {
            return Err("Orb owners must be players".to_owned());
        }
        Ok(actor)
    }

    fn select<F>(state: &State, owner: &str, f: F) -> Result<RuntimeRule, String>
    where
        F: FnMut(OrbType) -> RuntimeRule,
    {
        let orbs = Self::owner_actor(state, owner)?.orbs.clone();
        Ok(Self::select_types(owner, &orbs, f))
    }

    fn select_types<F>(owner: &str, types: &[OrbType], mut f: F) -> RuntimeRule
    where
        F: FnMut(OrbType) -> RuntimeRule,
    {
        let mut unique = types.to_vec();
        unique.sort();
        unique.dedup();
        match unique.len() {
            0 => RuntimeRule::empty_sequence(),
            1 => f(unique[0]),
            _ => RuntimeRule::Ast(Rule::ChooseOption(ChooseOption {
                owner: Target::Id(owner.to_owned()),
                options: unique.into_iter().map(|t| Rule::from(f(t))).collect(),
            })),
        }
    }

    fn evoke_body(owner: &str, orb_type: OrbType, times: i64) -> RuntimeRule {
        let t_name = Self::orb_type_name(orb_type).to_owned();
        let remove = RuntimeRule::Ast(Rule::Orbs(Orbs {
            op: "remove_orb".to_owned(),
            owner: Target::Id(owner.to_owned()),
            orb_type: Some(t_name.clone()),
            count: Quantity::literal("count", 1),
        }));
        let evoke = Rule::Orbs(Orbs {
            op: "orb_evoke".to_owned(),
            owner: Target::Id(owner.to_owned()),
            orb_type: Some(t_name),
            count: Quantity::literal("count", 1),
        });
        RuntimeRule::sequence(vec![
            remove,
            RuntimeRule::Ast(Rule::Program(Program::Repeat {
                count: Quantity::literal("count", times),
                body: Box::new(evoke),
            })),
        ])
    }

    fn effect(
        state: &State,
        owner: &str,
        orb_type: OrbType,
        timing: &str,
        host: &dyn EvalHost,
    ) -> Result<RuntimeRule, String> {
        if orb_type == OrbType::Dark && timing == "passive" {
            return Ok(RuntimeRule::empty_sequence());
        }
        let type_str = Self::orb_type_name(orb_type);
        let modifiers = OrbModifierOps::applicable(state, owner, type_str, timing);
        let base = Self::base_amount(owner, orb_type, timing);
        let mut mod_amounts = OrbModifierOps::amount(&modifiers, &base.unit, owner)?;
        mod_amounts.sort_by_key(|q| serde_json::to_string(q).unwrap_or_default());
        let amount = mod_amounts.into_iter().fold(base, |acc, m| Quantity {
            struct_tag: Default::default(),
            unit: acc.unit.clone(),
            expression: crate::ast::QuantityExpr::Add(Box::new(acc), Box::new(m)),
        });
        if orb_type == OrbType::Frost {
            Ok(RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id(owner.to_owned())),
                amount,
                source: None,
            })))
        } else {
            Self::damage(
                state,
                owner,
                amount,
                OrbModifierOps::is_row(&modifiers),
                host,
            )
        }
    }

    fn base_amount(owner: &str, orb_type: OrbType, timing: &str) -> Quantity {
        match (orb_type, timing) {
            (OrbType::Frost, _) => Quantity::literal("block", 1),
            (OrbType::Lightning, "evoke") => Quantity::literal("damage", 2),
            (OrbType::Lightning, _) => Quantity::literal("damage", 1),
            (OrbType::Dark, _) => Quantity {
                struct_tag: Default::default(),
                unit: "damage".to_owned(),
                expression: crate::ast::QuantityExpr::Add(
                    Box::new(Quantity::literal("damage", 3)),
                    Box::new(Quantity {
                        struct_tag: Default::default(),
                        unit: "damage".to_owned(),
                        expression: crate::ast::QuantityExpr::As(Box::new(Quantity {
                            struct_tag: Default::default(),
                            unit: "count".to_owned(),
                            expression: crate::ast::QuantityExpr::Resource(
                                Target::Id(owner.to_owned()),
                                "power_count".to_owned(),
                            ),
                        })),
                    }),
                ),
            },
        }
    }

    fn damage(
        state: &State,
        owner: &str,
        amount: Quantity,
        row: bool,
        host: &dyn EvalHost,
    ) -> Result<RuntimeRule, String> {
        let all = EnemySelection {
            struct_tag: StructTag::default(),
            scope: "all_enemies".to_owned(),
            anchor: None,
            trait_name: None,
        };
        let enemies = resolve_enemy_selection(state, &all, host)?;
        if enemies.is_empty() {
            return Ok(RuntimeRule::empty_sequence());
        }
        if enemies.len() == 1 {
            return Ok(RuntimeRule::Ast(Rule::Effect(Effect {
                op: "damage".to_owned(),
                target: EffectTarget::Target(Target::Id(enemies[0].clone())),
                amount,
                source: Some(Target::Id(owner.to_owned())),
            })));
        }
        let chosen = Target::Binding("chosen_enemy".to_owned());
        let eff_target = if row {
            EffectTarget::Selection(EnemySelection {
                struct_tag: StructTag::default(),
                scope: "enemy_row".to_owned(),
                anchor: Some(chosen),
                trait_name: None,
            })
        } else {
            EffectTarget::Target(chosen)
        };
        Ok(RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
            owner: Target::Id(owner.to_owned()),
            scope: if row { "enemy_row" } else { "enemy" }.to_owned(),
            exclude: Vec::new(),
            optional: false,
            body: Box::new(Rule::Effect(Effect {
                op: "damage".to_owned(),
                target: eff_target,
                amount,
                source: Some(Target::Id(owner.to_owned())),
            })),
            if_none: Box::new(Rule::empty_sequence()),
        })))
    }
}

/// Player Shiv tokens, separate non-card attacks, and overflow decisions matching `Spire.Shivs`.
pub struct ShivsOps;

impl ShivsOps {
    pub const CAPACITY: i64 = 5;

    pub fn count(state: &State, owner: &str) -> Result<i64, String> {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("only players hold Shivs".to_owned());
        }
        state
            .shivs
            .get(owner)
            .copied()
            .ok_or_else(|| format!("missing shivs entry for {owner}"))
    }

    pub fn put(mut state: State, owner: &str, count: i64) -> Result<State, String> {
        if !(0..=Self::CAPACITY).contains(&count) {
            return Err("invalid shiv count".to_owned());
        }
        let _ = Self::count(&state, owner)?;
        state.shivs.insert(owner.to_owned(), count);
        Ok(state)
    }

    pub fn clear(mut state: State) -> State {
        for val in state.shivs.values_mut() {
            *val = 0;
        }
        state
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let players: Vec<String> = state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Player)
            .map(|(id, _)| id.clone())
            .collect();
        let keys: Vec<String> = state.shivs.keys().cloned().collect();
        if keys != players
            || state
                .shivs
                .values()
                .any(|&v| !(0..=Self::CAPACITY).contains(&v))
        {
            return Err("Shiv pools must cover players with counts from zero to five".to_owned());
        }
        Ok(())
    }

    pub fn targets(state: &State, owner: &str, host: &dyn EvalHost) -> Result<Vec<String>, String> {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("shiv owner must be a player".to_owned());
        }
        let all = EnemySelection {
            struct_tag: StructTag::default(),
            scope: "all_enemies".to_owned(),
            anchor: None,
            trait_name: None,
        };
        resolve_enemy_selection(state, &all, host)
    }

    pub fn expand(
        mut state: State,
        rule: &Shivs,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<(State, RuntimeRule, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        match rule.op.as_str() {
            "gain_shivs" => {
                let before = Self::count(&state, &owner)?;
                let count_q = rule
                    .count
                    .as_ref()
                    .ok_or_else(|| "gain_shivs missing count".to_owned())?;
                let amount = eval_quantity(count_q, &state, catalog, host)?;
                let after = Self::CAPACITY.min(before + amount);
                let excess = (before + amount - Self::CAPACITY).max(0);
                state = Self::put(state, &owner, after)?;
                let body = if excess > 0 {
                    RuntimeRule::Ast(Rule::Shivs(Shivs {
                        op: "shiv_overflow".to_owned(),
                        owner: Target::Id(owner.clone()),
                        target: None,
                        count: Some(Quantity::literal("count", excess)),
                        bonus_damage: None,
                    }))
                } else {
                    RuntimeRule::empty_sequence()
                };
                let mut tr = TraceEvent::new("gain_shivs");
                tr.owner = Some(owner);
                tr.amount = Some(amount);
                tr.before_count = Some(before);
                tr.after_count = Some(after);
                tr.overflow = Some(excess);
                Ok((state, body, tr))
            }
            "shiv_overflow" => {
                if state.pending_choice.is_some() {
                    return Err("cannot suspend shiv overflow while choice is pending".to_owned());
                }
                if Self::count(&state, &owner)? != Self::CAPACITY {
                    return Err("Shiv overflow requires full storage".to_owned());
                }
                let candidates = Self::targets(&state, &owner, host)?;
                let count_q = rule
                    .count
                    .as_ref()
                    .ok_or_else(|| "shiv_overflow missing count".to_owned())?;
                let excess = eval_quantity(count_q, &state, catalog, host)?;
                if !candidates.is_empty() {
                    state.pending_choice = Some(PendingChoice {
                        spec: RuntimeRule::Ast(Rule::Shivs(rule.clone())),
                        minimum: 0,
                        maximum: 1,
                        candidates: candidates
                            .iter()
                            .cloned()
                            .map(crate::types::ChoiceCandidate::Id)
                            .collect(),
                        continuation: Vec::new(),
                        completion: None,
                        catalog: catalog.cloned(),
                        ethereal: false,
                    });
                }
                let mut tr = TraceEvent::new("shiv_overflow_requested");
                tr.owner = Some(owner);
                tr.amount = Some(excess);
                tr.targets = candidates;
                Ok((state, RuntimeRule::empty_sequence(), tr))
            }
            "use_shiv" | "use_excess_shiv" => {
                let target_ref = rule
                    .target
                    .as_ref()
                    .ok_or_else(|| "use_shiv missing target".to_owned())?;
                let target = resolve_target_id(target_ref)?.to_owned();
                if !Self::targets(&state, &owner, host)?.contains(&target) {
                    return Err("invalid Shiv target".to_owned());
                }
                let before = Self::count(&state, &owner)?;
                if rule.op == "use_shiv" && before == 0 {
                    return Err("no Shiv token to spend".to_owned());
                }
                if rule.op == "use_shiv" {
                    state = Self::put(state, &owner, before - 1)?;
                }
                let bonus_q = rule
                    .bonus_damage
                    .clone()
                    .unwrap_or_else(|| Quantity::literal("damage", 0));
                let bonus_val = eval_quantity(&bonus_q, &state, catalog, host)?;
                let scoped_bonus = PowerOps::hit_bonus(&state, &owner, "shiv_token", None, host)?
                    - PowerOps::hit_bonus(&state, &owner, "ordinary", None, host)?;
                let dmg = 1 + bonus_val + scoped_bonus;
                let history = Self::surrogate("@shiv-token", Quantity::literal("damage", dmg));
                let attack = RuntimeRule::Ast(Rule::VirtualAttack(VirtualAttack {
                    op: "virtual_attack".to_owned(),
                    owner: Target::Id(owner.clone()),
                    body: Box::new(Self::attack_hits(
                        Target::Id(owner.clone()),
                        Target::Id(target.clone()),
                        bonus_q,
                    )),
                    history: Some(Box::new(history)),
                }));
                let after = Self::count(&state, &owner)?;
                let mut tr = TraceEvent::new(&rule.op);
                tr.owner = Some(owner);
                tr.target = Some(target);
                tr.before_count = Some(before);
                tr.after_count = Some(after);
                Ok((state, attack, tr))
            }
            other => Err(format!("unknown Shivs op: {other}")),
        }
    }

    pub fn after_selection(rule: &Shivs, selected: &[String]) -> Result<Vec<RuntimeRule>, String> {
        let count_q = rule
            .count
            .as_ref()
            .ok_or_else(|| "shiv_overflow missing count".to_owned())?;
        let crate::ast::QuantityExpr::Literal(amount) = count_q.expression else {
            return Err("shiv_overflow count must be literal".to_owned());
        };
        let remaining = amount - 1;
        let mut rules = Vec::new();
        match selected {
            [] => {}
            [target] => {
                rules.push(RuntimeRule::Ast(Rule::Shivs(Shivs {
                    op: "use_excess_shiv".to_owned(),
                    owner: rule.owner.clone(),
                    target: Some(Target::Id(target.clone())),
                    count: None,
                    bonus_damage: Some(Quantity::literal("damage", 0)),
                })));
            }
            _ => return Err("shiv overflow accepts at most 1 target".to_owned()),
        }
        if remaining > 0 {
            rules.push(RuntimeRule::Ast(Rule::Shivs(Shivs {
                op: "shiv_overflow".to_owned(),
                owner: rule.owner.clone(),
                target: None,
                count: Some(Quantity::literal("count", remaining)),
                bonus_damage: None,
            })));
        }
        Ok(rules)
    }

    pub fn virtual_attacks(owner: Target, count: Quantity) -> RuntimeRule {
        let target = Target::Binding("chosen_enemy".to_owned());
        let damage = Quantity::literal("damage", 1);
        let history = Self::surrogate("@shiv-token", damage.clone());
        let hits = Rule::Program(Program::Hits {
            source: owner.clone(),
            targets: HitTargets::Targets(vec![target]),
            amounts: vec![damage],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        });
        let attack = Rule::VirtualAttack(VirtualAttack {
            op: "virtual_attack".to_owned(),
            owner: owner.clone(),
            body: Box::new(hits),
            history: Some(Box::new(history)),
        });
        let choose = Rule::ChooseEnemy(ChooseEnemy {
            owner,
            scope: "enemy".to_owned(),
            exclude: Vec::new(),
            optional: false,
            body: Box::new(attack),
            if_none: Box::new(Rule::empty_sequence()),
        });
        let seq = Rule::Program(Program::Sequence(vec![
            choose,
            Rule::Program(Program::ReactionCheckpoint),
        ]));
        RuntimeRule::Ast(Rule::Program(Program::Repeat {
            count,
            body: Box::new(seq),
        }))
    }

    pub fn surrogate(key: &str, damage: Quantity) -> Card {
        let zero = Quantity::literal("energy", 0);
        let body = Rule::Program(Program::Hits {
            source: Target::Binding("self".to_owned()),
            targets: HitTargets::Targets(vec![Target::Binding("target".to_owned())]),
            amounts: vec![damage],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        });
        Card {
            struct_tag: StructTag::default(),
            key: key.to_owned(),
            cost: crate::ast::CardCostSpec::Fixed(zero.clone()),
            printed_cost: Some(crate::ast::CardCostSpec::Fixed(zero)),
            kind: "attack".to_owned(),
            body: Box::new(body),
            upgrade: None,
            rarity: Some("special".to_owned()),
            character: None,
            on_scry_discard: None,
            on_draw: None,
            on_master_deck_remove: None,
            target: "enemy".to_owned(),
            destination: "exhaust".to_owned(),
            playable: true,
            copyable: false,
            replayable: true,
            copyable_by_history: true,
            unplayable_destination: "discard".to_owned(),
            play_condition: Condition::always(),
            retain: false,
            ethereal: false,
            exhaust_destination: "exhaust".to_owned(),
            intrinsic: Vec::new(),
            tags: vec!["shiv".to_owned()],
            contains_strike: false,
            recoverable_from_exhaust: true,
            purgeable: true,
        }
    }

    fn attack_hits(owner: Target, target: Target, bonus: Quantity) -> Rule {
        let amt = Quantity {
            struct_tag: Default::default(),
            unit: "damage".to_owned(),
            expression: crate::ast::QuantityExpr::Add(
                Box::new(Quantity::literal("damage", 1)),
                Box::new(bonus),
            ),
        };
        Rule::Program(Program::Hits {
            source: owner,
            targets: HitTargets::Targets(vec![target]),
            amounts: vec![amt],
            count: Quantity::literal("count", 1),
            kind: "shiv_token".to_owned(),
        })
    }
}

/// Shared 30-token Poison pool & end-turn proc matching `Spire.Poison`.
pub struct PoisonOps;

impl PoisonOps {
    pub const CAPACITY: i64 = 30;
    pub const TRIGGER_ID: &'static str = "@poison/proc";

    pub fn remaining(state: &State) -> i64 {
        let used: i64 = state.poison.values().sum();
        Self::CAPACITY - used
    }

    pub fn count(state: &State, target: &str) -> Result<i64, String> {
        if state.actor(target)?.role != ActorRole::Enemy {
            return Err("only enemies hold Poison".to_owned());
        }
        Ok(state.poison.get(target).copied().unwrap_or(0))
    }

    fn proc_trigger() -> Trigger {
        simple_trigger(
            EventType::TurnEnd,
            RuntimeRule::Poison(crate::ast::Poison {}),
            None,
            None,
        )
    }

    pub fn apply(
        mut state: State,
        effect: &Effect,
        host: &dyn EvalHost,
    ) -> Result<(State, TraceEvent), String> {
        let crate::ast::EffectTarget::Target(target_ref) = &effect.target else {
            return Err("apply_poison requires resolved target".to_owned());
        };
        let target = resolve_target_id(target_ref)?.to_owned();
        let before = Self::count(&state, &target)?;
        let amount = eval_quantity(&effect.amount, &state, None, host)?;
        let remaining = Self::remaining(&state);
        let defeated = state.actor(&target)?.hp == 0;
        let change = if defeated { 0 } else { amount.min(remaining) };
        state = Self::put(state, &target, before + change);

        let mut tr = TraceEvent::new("apply_poison");
        tr.target = Some(target);
        tr.amount = Some(amount);
        tr.change = Some(change);
        tr.before_count = Some(before);
        tr.after_count = Some(before + change);
        tr.ignored_defeated_target = Some(defeated);
        Ok((state, tr))
    }

    fn put(mut state: State, target: &str, n: i64) -> State {
        if n == 0 {
            state.poison.remove(target);
        } else {
            state.poison.insert(target.to_owned(), n);
        }
        state.reactions.triggers.remove(Self::TRIGGER_ID);
        if !state.poison.is_empty() {
            state
                .reactions
                .triggers
                .insert(Self::TRIGGER_ID.to_owned(), Self::proc_trigger());
        }
        state
    }

    pub fn selection_uncertain(
        state: &State,
        effect: &Effect,
        host: &dyn EvalHost,
    ) -> Result<bool, String> {
        let EffectTarget::Selection(sel) = &effect.target else {
            return Ok(false);
        };
        let targets = resolve_enemy_selection(state, sel, host)?;
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let remaining = Self::remaining(state);
        Ok(targets.len() > 1 && remaining > 0 && amount * (targets.len() as i64) > remaining)
    }

    pub fn selection_chance(
        state: &State,
        effect: &Effect,
        host: &dyn EvalHost,
    ) -> Result<BlockedEffect, String> {
        let EffectTarget::Selection(sel) = &effect.target else {
            return Err("poison_selection_chance requires EnemySelection".to_owned());
        };
        let targets = resolve_enemy_selection(state, sel, host)?;
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        let remaining = Self::remaining(state);
        Ok(BlockedEffect {
            op: "apply_poison".to_owned(),
            allocation: Some(PoisonAllocation {
                pool_remaining: remaining,
                amount_per_target: amount,
                targets,
            }),
            ..Default::default()
        })
    }

    pub fn resolve_selection(
        mut state: State,
        effect: &Effect,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let EffectTarget::Selection(sel) = &effect.target else {
            return Err("resolve_poison_selection requires EnemySelection".to_owned());
        };
        let mut targets = resolve_enemy_selection(&state, sel, host)?;
        let amount_val = eval_quantity(&effect.amount, &state, None, host)?;
        let amount = Quantity::literal(&effect.amount.unit, amount_val);

        let mut prefix = Vec::new();
        if Self::selection_uncertain(&state, effect, host)? {
            let remaining = Self::remaining(&state);
            state.rng.shuffle(&mut targets);
            let mut alloc = TraceEvent::new("allocate_poison");
            alloc.targets = targets.clone();
            alloc.amount = Some(amount_val);
            alloc.before_count = Some(remaining);
            prefix.push(alloc);
        }

        let effects: Vec<Effect> = targets
            .into_iter()
            .map(|id| Effect {
                op: effect.op.clone(),
                target: EffectTarget::Target(Target::Id(id)),
                amount: amount.clone(),
                source: effect.source.clone(),
            })
            .collect();
        let (next, results) = Resolver::resolve_batch(state, &effects, host)?;
        prefix.extend(results);
        Ok((next, prefix))
    }

    pub fn resolve(state: State, host: &dyn RuleHost) -> Result<(State, Vec<TraceEvent>), String> {
        let effects: Vec<Effect> = state
            .poison
            .iter()
            .map(|(id, &n)| Effect {
                op: "lose_hp".to_owned(),
                target: EffectTarget::Target(Target::Id(id.clone())),
                amount: Quantity::literal("hp", n),
                source: None,
            })
            .collect();
        let mut marker = TraceEvent::new("proc_poison");
        marker.targets = state.poison.keys().cloned().collect();
        let (next, trace) = Resolver::resolve_batch(state, &effects, host)?;
        let mut full = Vec::with_capacity(1 + trace.len());
        full.push(marker);
        full.extend(trace);
        Ok((next, full))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let sum: i64 = state.poison.values().sum();
        if sum > Self::CAPACITY {
            return Err("invalid shared Poison pool".to_owned());
        }
        for (id, &n) in &state.poison {
            let actor = state.actor(id)?;
            if actor.role != ActorRole::Enemy || actor.hp <= 0 || !(1..=Self::CAPACITY).contains(&n)
            {
                return Err("invalid shared Poison pool".to_owned());
            }
        }
        let expected = if state.poison.is_empty() {
            None
        } else {
            Some(Self::proc_trigger())
        };
        if state.reactions.triggers.get(Self::TRIGGER_ID) != expected.as_ref() {
            return Err("Poison pool and end-turn ability disagree".to_owned());
        }
        Ok(())
    }
}

/// Stance transitions matching `Spire.StanceChange`.
pub struct StanceChangeOps;

impl StanceChangeOps {
    pub fn parse_stance(name: &str) -> Result<Stance, String> {
        match name {
            "neutral" => Ok(Stance::Neutral),
            "calm" => Ok(Stance::Calm),
            "wrath" => Ok(Stance::Wrath),
            other => Err(format!("unknown stance: {other}")),
        }
    }

    pub fn stance_name(stance: Stance) -> &'static str {
        match stance {
            Stance::Neutral => "neutral",
            Stance::Calm => "calm",
            Stance::Wrath => "wrath",
        }
    }

    pub fn resolve(
        mut state: State,
        rule: &StanceChange,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let to = Self::parse_stance(&rule.stance)?;
        let from = state.stance(&owner)?;
        let changed = from != to;
        let exit_energy = if changed { from.exit_energy() } else { 0 };
        let mut trace = Vec::new();
        if exit_energy > 0 {
            let gain = Effect {
                op: "gain_energy".to_owned(),
                target: EffectTarget::Target(Target::Id(owner.clone())),
                amount: Quantity::literal("energy", exit_energy),
                source: None,
            };
            let (next, res) = Resolver::resolve(state, &gain, None, host)?;
            state = next;
            trace.push(res);
        }
        if changed {
            state.put_stance(&owner, to)?;
            state = Reactions::record(
                state,
                &Event::count(EventType::StanceChanged, &owner, 1)?,
                host,
            )?;
        }
        let mut tr = TraceEvent::new("change_stance");
        tr.owner = Some(owner);
        tr.from = Some(Self::stance_name(from).to_owned());
        tr.to = Some(rule.stance.clone());
        tr.applied = Some(changed);
        tr.energy_change = Some(exit_energy);
        trace.push(tr);
        Ok((state, trace))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        let players: Vec<String> = state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Player)
            .map(|(id, _)| id.clone())
            .collect();
        let keys: Vec<String> = state.stances.keys().cloned().collect();
        if keys != players {
            return Err("stances must cover exactly the players".to_owned());
        }
        Ok(())
    }
}

/// Shared Miracle helpers matching `Spire.Miracles`.
pub struct MiraclesOps;

impl MiraclesOps {
    pub const MIRACLE_CAP: i64 = Actor::MIRACLE_CAP;

    pub fn card_gain(owner: Target, count: Quantity) -> Effect {
        Effect {
            op: "gain_miracles".to_owned(),
            target: EffectTarget::Target(owner),
            amount: count,
            source: None,
        }
    }
}

/// Draw-top Scry matching `Spire.Scry` and `Spire.FinishScry`.
pub struct ScryOps;

impl ScryOps {
    pub fn candidates(
        state: &State,
        rule: &Scry,
        host: &dyn EvalHost,
    ) -> Result<Vec<String>, String> {
        let owner = resolve_target_id(&rule.owner)?;
        let count = eval_quantity(&rule.count, state, None, host)?;
        Ok(state
            .zones(owner)?
            .draw
            .iter()
            .rev()
            .take(count.max(0) as usize)
            .cloned()
            .collect())
    }

    pub fn uncertain(state: &State, rule: &Scry, host: &dyn EvalHost) -> Result<bool, String> {
        let owner = resolve_target_id(&rule.owner)?;
        let zones = state.zones(owner)?;
        let count = eval_quantity(&rule.count, state, None, host)?.max(0) as usize;
        Ok(zones.draw.len().min(count) > zones.known_top.len())
    }

    pub fn suspend(
        mut state: State,
        rule: &Scry,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_some() {
            return Err("cannot suspend scry while choice is pending".to_owned());
        }
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let cards = Self::candidates(&state, rule, host)?;
        let count = eval_quantity(&rule.count, &state, None, host)?;
        if cards.is_empty() {
            let mut tr = TraceEvent::new("scry");
            tr.owner = Some(owner);
            tr.amount = Some(count);
            Ok((state, tr))
        } else {
            let mut zones = state.zones(&owner)?.clone();
            if cards.len() > zones.known_top.len() {
                zones.known_top = cards.clone();
            }
            state.put_zones(&owner, zones)?;
            state = Reactions::record(state, &Event::count(EventType::Scry, &owner, 1)?, host)?;
            state.pending_choice = Some(PendingChoice {
                spec: RuntimeRule::Ast(Rule::Scry(rule.clone())),
                minimum: 0,
                maximum: cards.len(),
                candidates: cards
                    .iter()
                    .cloned()
                    .map(crate::types::ChoiceCandidate::Id)
                    .collect(),
                continuation: Vec::new(),
                completion: None,
                catalog: catalog.cloned(),
                ethereal: false,
            });
            let mut tr = TraceEvent::new("scry");
            tr.owner = Some(owner);
            tr.amount = Some(count);
            tr.cards = cards;
            Ok((state, tr))
        }
    }

    pub fn discard(
        mut state: State,
        rule: &Scry,
        cards: &[String],
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let mut trace = Vec::with_capacity(cards.len());
        let mut events = Vec::new();
        for copy in cards {
            let mv = CardMove {
                owner: Target::Id(owner.clone()),
                card: CardRef::Copy(copy.clone()),
                from: "draw".to_owned(),
                to: "discard".to_owned(),
                reason: "scry".to_owned(),
            };
            let (next, tr, evs) = CardMoveOps::transition(state, &mv, None, None)?;
            state = next;
            trace.push(tr);
            events.extend(evs);
        }
        if !events.is_empty() {
            state = Reactions::record_window(state, &events, host)?;
        }
        Ok((state, trace))
    }

    pub fn prepare_discards(
        mut state: State,
        rule: &Scry,
        cards: &[String],
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<RuntimeRule>, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let inline = if let Some(cat) = catalog {
            let mut any_cb = false;
            for copy in cards {
                if cat.card_in_state(&state, copy)?.on_scry_discard.is_some() {
                    any_cb = true;
                    break;
                }
            }
            any_cb
        } else {
            false
        };

        if inline {
            let cat = catalog.expect("checked above");
            let mut zones = state.zones(&owner)?.clone();
            zones.draw.retain(|c| !cards.contains(c));
            zones.known_draw.retain(|c| !cards.contains(c));
            zones.known_top.retain(|c| !cards.contains(c));
            zones.scry.extend(cards.iter().cloned());
            state.put_zones(&owner, zones)?;

            let mut rules = Vec::new();
            for copy in cards {
                if let Some(cb) = &cat.card_in_state(&state, copy)?.on_scry_discard {
                    let bound_t = bind_rule_targets(
                        &RuntimeRule::from((**cb).clone()),
                        &Bindings {
                            self_actor: Some(owner.clone()),
                            source_card: Some(copy.clone()),
                            ..Bindings::default()
                        },
                    )?;
                    let bound_ev = bind_rule_event(&bound_t, &Quantity::literal("count", 1))?;
                    let bound_ctx = bind_rule_context(
                        &bound_ev,
                        &PlayContext {
                            retained_last_turn: Some(0),
                            selection_count: Some(cards.len() as i64),
                            ..PlayContext::default()
                        },
                    )?;
                    rules.push(bound_ctx);
                }
                rules.push(RuntimeRule::FinishScry(FinishScry {
                    owner: Target::Id(owner.clone()),
                    cards: vec![CardRef::Copy(copy.clone())],
                }));
            }
            rules.push(RuntimeRule::FinishScry(FinishScry {
                owner: Target::Id(owner.clone()),
                cards: cards.iter().cloned().map(CardRef::Copy).collect(),
            }));
            let mut tr = TraceEvent::new("scry_discards_staged");
            tr.owner = Some(owner);
            tr.cards = cards.to_vec();
            Ok((state, rules, vec![tr]))
        } else {
            let (next, trace) = Self::discard(state, rule, cards, host)?;
            Ok((next, Vec::new(), trace))
        }
    }
}

pub struct FinishScryOps;

impl FinishScryOps {
    pub fn resolve(
        mut state: State,
        rule: &FinishScry,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let scry_zone = state.zones(&owner)?.scry.clone();
        let mut remaining = Vec::new();
        for c_ref in &rule.cards {
            let copy = resolve_card_copy(c_ref)?;
            if scry_zone.iter().any(|c| c == copy) {
                remaining.push(copy.to_owned());
            }
        }
        let mut trace = Vec::new();
        let mut events = Vec::new();
        for copy in &remaining {
            let mv = CardMove {
                owner: Target::Id(owner.clone()),
                card: CardRef::Copy(copy.clone()),
                from: "scry".to_owned(),
                to: "discard".to_owned(),
                reason: "scry".to_owned(),
            };
            let (next, tr, evs) = CardMoveOps::transition(state, &mv, None, None)?;
            state = next;
            trace.push(tr);
            events.extend(evs);
        }
        if !events.is_empty() {
            state = Reactions::record_window(state, &events, host)?;
        }
        let mut marker = TraceEvent::new("finish_scry_discards");
        marker.owner = Some(owner);
        marker.cards = remaining;
        let mut full = Vec::with_capacity(1 + trace.len());
        full.push(marker);
        full.extend(trace);
        Ok((state, full))
    }
}

/// Immediate draw callbacks matching `Spire.DrawCallback`.
pub struct DrawCallbackOps;

impl DrawCallbackOps {
    pub fn resolve(
        state: State,
        owner: &str,
        copy: &str,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let Some(cat) = catalog else {
            return Ok((state, Vec::new()));
        };
        let Some(body) = cat.card_in_state(&state, copy)?.on_draw.clone() else {
            return Ok((state, Vec::new()));
        };
        let bound = bind_rule_targets(
            &RuntimeRule::from(*body),
            &Bindings {
                self_actor: Some(owner.to_owned()),
                source_card: Some(copy.to_owned()),
                ..Bindings::default()
            },
        )?;
        let TransitionResult::Ok { state, trace } = run(
            state,
            &bound,
            RunOptions {
                combat: true,
                catalog: Some(cat),
            },
            host,
        )?
        else {
            return Err("draw callback cannot trigger chance".to_owned());
        };
        Ok((state, trace))
    }
}

/// Card draw, discard reshuffle, and preview chance matching `Spire.Draw`.
pub struct DrawOps;

impl DrawOps {
    pub fn uncertain(state: &State, effect: &Effect, host: &dyn EvalHost) -> Result<bool, String> {
        let EffectTarget::Target(t) = &effect.target else {
            return Err("draw requires target actor".to_owned());
        };
        let id = resolve_target_id(t)?;
        let zones = state.zones(id)?;
        let known = zones.known_top.len() as i64;
        let amount = eval_quantity(&effect.amount, state, None, host)?;
        Ok(!zones.draw_blocked
            && amount > known
            && ((zones.draw.len() + zones.discard.len()) as i64) > known)
    }

    pub fn preview_transition(
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let EffectTarget::Target(t) = &effect.target else {
            return Err("draw requires target actor".to_owned());
        };
        let target = resolve_target_id(t)?.to_owned();
        let count = eval_quantity(&effect.amount, &state, catalog, host)?;
        let available = if state.zones(&target)?.draw_blocked {
            0
        } else {
            count
        };
        let mut cards = Vec::new();
        let mut callbacks = Vec::new();
        let mut reshuffles = 0usize;
        match Self::draw_loop(
            state,
            &target,
            available,
            &mut cards,
            &mut reshuffles,
            &mut callbacks,
            catalog,
            true,
            host,
        )? {
            DrawOutcome::Done(next) => {
                let tr = Self::build_result(&target, count, cards, reshuffles, callbacks);
                Ok(TransitionResult::Ok {
                    state: next,
                    trace: vec![tr],
                })
            }
            DrawOutcome::Chance(next, remaining) => {
                let mut tr = Self::build_result(&target, count, cards, reshuffles, callbacks);
                let prefix = if tr.drawn.unwrap_or(0) == 0 {
                    Vec::new()
                } else {
                    tr.amount = tr.drawn.map(|d| d as i64);
                    vec![tr]
                };
                Ok(TransitionResult::Chance {
                    state: next,
                    trace: prefix,
                    blocked_effect: BlockedEffect {
                        op: "draw".to_owned(),
                        target: Some(target),
                        amount: Some(remaining),
                        ..Default::default()
                    },
                })
            }
        }
    }

    pub fn resolve(
        state: State,
        effect: &Effect,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let EffectTarget::Target(t) = &effect.target else {
            return Err("draw requires target actor".to_owned());
        };
        let target = resolve_target_id(t)?.to_owned();
        let count = eval_quantity(&effect.amount, &state, catalog, host)?;
        let available = if state.zones(&target)?.draw_blocked {
            0
        } else {
            count
        };
        let mut cards = Vec::new();
        let mut callbacks = Vec::new();
        let mut reshuffles = 0usize;
        match Self::draw_loop(
            state,
            &target,
            available,
            &mut cards,
            &mut reshuffles,
            &mut callbacks,
            catalog,
            false,
            host,
        )? {
            DrawOutcome::Done(next) => {
                let tr = Self::build_result(&target, count, cards, reshuffles, callbacks);
                Ok((next, tr))
            }
            DrawOutcome::Chance(_, _) => Err("unexpected chance boundary during draw".to_owned()),
        }
    }

    fn build_result(
        target: &str,
        count: i64,
        cards: Vec<String>,
        reshuffles: usize,
        callbacks: Vec<DrawCallbackTrace>,
    ) -> TraceEvent {
        let drawn = cards.len();
        let mut tr = TraceEvent::new("draw");
        tr.target = Some(target.to_owned());
        tr.amount = Some(count);
        tr.cards = cards;
        tr.drawn = Some(drawn);
        tr.reshuffles = Some(reshuffles);
        tr.callbacks = callbacks;
        tr
    }

    #[allow(clippy::too_many_arguments)]
    fn draw_loop(
        mut state: State,
        id: &str,
        mut count: i64,
        cards: &mut Vec<String>,
        reshuffles: &mut usize,
        callbacks: &mut Vec<DrawCallbackTrace>,
        catalog: Option<&Catalog>,
        preview: bool,
        host: &dyn RuleHost,
    ) -> Result<DrawOutcome, String> {
        while count > 0 {
            let zones = state.zones(id)?.clone();
            if zones.draw.is_empty() && zones.discard.is_empty() {
                return Ok(DrawOutcome::Done(state));
            }
            if preview && zones.known_top.is_empty() {
                return Ok(DrawOutcome::Chance(state, count));
            }
            if zones.draw.is_empty() {
                let mut pile = zones.discard.clone();
                state.rng.shuffle(&mut pile);
                let mut known_draw = zones.discard.clone();
                known_draw.sort();
                let mut next_zones = zones;
                next_zones.draw = pile;
                next_zones.discard.clear();
                next_zones.known_draw = known_draw;
                next_zones.known_top.clear();
                state.put_zones(id, next_zones)?;
                state = Reactions::record(
                    state,
                    &Event::count(EventType::DrawPileShuffled, id, 1)?,
                    host,
                )?;
                *reshuffles += 1;
                continue;
            }

            let mut next_zones = zones;
            let card = next_zones.draw.pop().expect("draw non-empty");
            next_zones.hand.push(card.clone());
            next_zones.known_draw.retain(|c| c != &card);
            if !next_zones.known_top.is_empty() {
                next_zones.known_top.remove(0);
            }
            state.put_zones(id, next_zones)?;

            let ongoing = state.outcome() == Outcome::Ongoing;
            let (next_state, effects) = DrawCallbackOps::resolve(state, id, &card, catalog, host)?;
            state = next_state;
            if !effects.is_empty() {
                callbacks.push(DrawCallbackTrace {
                    card: card.clone(),
                    effects,
                });
            }

            let mut ev = Event::new(
                EventType::CardDrawn,
                id,
                Quantity::literal("count", 1),
                Some(card.clone()),
                None,
            )?;
            if let Some(cat) = catalog {
                let def = cat.card_in_state(&state, &card)?;
                ev = ev.with_card_definition(def)?;
            }
            state = Reactions::record(state, &ev, host)?;
            cards.push(card);
            count -= 1;

            if ongoing && state.outcome() != Outcome::Ongoing {
                return Ok(DrawOutcome::Done(state));
            }
        }
        Ok(DrawOutcome::Done(state))
    }
}

enum DrawOutcome {
    Done(State),
    Chance(State, i64),
}

/// Bounded draw-and-play group matching `Spire.DrawAndPlay`.
pub struct DrawAndPlayOps;

impl DrawAndPlayOps {
    pub fn expand(
        state: State,
        rule: &DrawAndPlay,
        preview: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<HostRuleOutcome, String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        if let Some(drawn) = &rule.drawn {
            let hand = &state.zones(&owner)?.hand;
            let held: Vec<String> = drawn.iter().filter(|c| hand.contains(c)).cloned().collect();
            let options: Vec<RuntimeRule> = held
                .iter()
                .map(|copy| {
                    let rest: Vec<String> = held.iter().filter(|c| *c != copy).cloned().collect();
                    let autoplay = RuntimeRule::Ast(Rule::Autoplay(Autoplay {
                        owner: Target::Id(owner.clone()),
                        from: "hand".to_owned(),
                        card: CardRef::Copy(copy.clone()),
                        target: None,
                        body: None,
                        cleanup: "normal".to_owned(),
                        on_skip: "discard".to_owned(),
                        copies: 0,
                    }));
                    let next = RuntimeRule::Ast(Rule::DrawAndPlay(DrawAndPlay {
                        owner: Target::Id(owner.clone()),
                        count: rule.count.clone(),
                        drawn: Some(rest),
                    }));
                    RuntimeRule::sequence(vec![
                        autoplay,
                        RuntimeRule::Ast(Rule::Program(Program::ReactionCheckpoint)),
                        next,
                    ])
                })
                .collect();
            let body = match options.len() {
                0 => RuntimeRule::empty_sequence(),
                1 => options.into_iter().next().expect("checked len == 1"),
                _ => RuntimeRule::Ast(Rule::ChooseOption(ChooseOption {
                    owner: Target::Id(owner),
                    options: options.into_iter().map(Rule::from).collect(),
                })),
            };
            Ok(HostRuleOutcome::Expand {
                state,
                trace: Vec::new(),
                body,
            })
        } else {
            let count = bind_quantity_counts(&rule.count, &state, catalog, host)?;
            let draw_eff = Effect {
                op: "draw".to_owned(),
                target: EffectTarget::Target(Target::Id(owner.clone())),
                amount: count,
                source: None,
            };
            let res = if preview {
                DrawOps::preview_transition(state, &draw_eff, catalog, host)?
            } else {
                let (next, tr) = DrawOps::resolve(state, &draw_eff, catalog, host)?;
                TransitionResult::Ok {
                    state: next,
                    trace: vec![tr],
                }
            };
            match res {
                TransitionResult::Chance {
                    state,
                    trace,
                    blocked_effect,
                } => Ok(HostRuleOutcome::Chance {
                    state,
                    trace,
                    blocked_effect: BlockedEffect {
                        op: "draw_and_play".to_owned(),
                        target: Some(owner),
                        pending_draw: Some(Box::new(blocked_effect)),
                        ..Default::default()
                    },
                }),
                TransitionResult::Ok { state, trace } => {
                    let drawn: Vec<String> = trace.iter().flat_map(|t| t.cards.clone()).collect();
                    let next = RuntimeRule::Ast(Rule::DrawAndPlay(DrawAndPlay {
                        owner: Target::Id(owner),
                        count: rule.count.clone(),
                        drawn: Some(drawn),
                    }));
                    let body = RuntimeRule::sequence(vec![
                        RuntimeRule::Ast(Rule::Program(Program::ReactionCheckpoint)),
                        next,
                    ]);
                    Ok(HostRuleOutcome::Expand { state, trace, body })
                }
            }
        }
    }
}

/// Draw one card and branch on its immutable traits matching `Spire.DrawBranch`.
pub struct DrawBranchOps;

impl DrawBranchOps {
    pub fn expand(
        state: State,
        rule: &DrawBranch,
        preview: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<HostRuleOutcome, String> {
        let cat = catalog.ok_or_else(|| "draw branches require catalog context".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let draw_eff = Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(Target::Id(owner.clone())),
            amount: Quantity::literal("count", 1),
            source: None,
        };
        let res = if preview {
            DrawOps::preview_transition(state, &draw_eff, Some(cat), host)?
        } else {
            let (next, tr) = DrawOps::resolve(state, &draw_eff, Some(cat), host)?;
            TransitionResult::Ok {
                state: next,
                trace: vec![tr],
            }
        };
        match res {
            TransitionResult::Chance {
                state,
                trace,
                blocked_effect,
            } => Ok(HostRuleOutcome::Chance {
                state,
                trace,
                blocked_effect: BlockedEffect {
                    op: "draw_branch".to_owned(),
                    target: Some(owner),
                    pending_draw: Some(Box::new(blocked_effect)),
                    ..Default::default()
                },
            }),
            TransitionResult::Ok { state, mut trace } => {
                let mut matched_copy: Option<String> = None;
                for t in &trace {
                    for copy in &t.cards {
                        let card = cat.card_in_state(&state, copy)?;
                        if eval_card_filter(&rule.filter, card)? {
                            matched_copy = Some(copy.clone());
                            break;
                        }
                    }
                    if matched_copy.is_some() {
                        break;
                    }
                }
                let matched = matched_copy.is_some();
                let body = match matched_copy {
                    Some(copy) => bind_rule_targets(
                        &RuntimeRule::from((*rule.matched).clone()),
                        &Bindings {
                            drawn_card: Some(CardRef::Copy(copy)),
                            ..Bindings::default()
                        },
                    )?,
                    None => RuntimeRule::from((*rule.unmatched).clone()),
                };
                let mut marker = TraceEvent::new("draw_branch_result");
                marker.owner = Some(owner);
                marker.matched = Some(matched);
                trace.push(marker);
                Ok(HostRuleOutcome::Expand { state, trace, body })
            }
        }
    }
}

/// Ordinary-draw blocking matching `Spire.DrawControl`.
pub struct DrawControlOps;

impl DrawControlOps {
    pub fn resolve(mut state: State, rule: &DrawControl) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let mut zones = state.zones(&owner)?.clone();
        zones.draw_blocked = rule.blocked;
        state.put_zones(&owner, zones)?;
        let mut tr = TraceEvent::new("set_draw_blocked");
        tr.owner = Some(owner);
        tr.applied = Some(rule.blocked);
        Ok((state, tr))
    }
}

/// Explicit draw-pile shuffle matching `Spire.Shuffle`.
pub struct ShuffleOps;

impl ShuffleOps {
    pub fn uncertain(state: &State, rule: &Shuffle) -> Result<bool, String> {
        let owner = resolve_target_id(&rule.owner)?;
        Ok(state.zones(owner)?.draw.len() > 1)
    }

    pub fn resolve(
        mut state: State,
        rule: &Shuffle,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        if state.actor(&owner)?.role != ActorRole::Player {
            return Err("shuffle requires a player's draw pile".to_owned());
        }
        let mut zones = state.zones(&owner)?.clone();
        state.rng.shuffle(&mut zones.draw);
        let mut contents = zones.known_draw.clone();
        for c in &zones.known_top {
            if !contents.contains(c) {
                contents.push(c.clone());
            }
        }
        contents.sort();
        let known_top = if zones.draw.len() == 1 && contents.contains(&zones.draw[0]) {
            zones.draw.clone()
        } else {
            Vec::new()
        };
        let draw_count = zones.draw.len();
        zones.known_top = known_top;
        zones.known_draw = contents;
        state.put_zones(&owner, zones)?;
        state = Reactions::record(
            state,
            &Event::count(EventType::DrawPileShuffled, &owner, 1)?,
            host,
        )?;
        let mut tr = TraceEvent::new("shuffle_draw_pile");
        tr.owner = Some(owner);
        tr.amount = Some(draw_count as i64);
        Ok((state, tr))
    }
}

/// Potion binding matching `Spire.Potion`.
pub struct PotionOps;

impl PotionOps {
    pub fn bind(potion: &Potion, owner: &str) -> Result<RuntimeRule, String> {
        let body = potion
            .body
            .as_ref()
            .ok_or_else(|| "potion has no activation body".to_owned())?;
        bind_rule_targets(
            &RuntimeRule::from((**body).clone()),
            &Bindings {
                self_actor: Some(owner.to_owned()),
                target: Some(owner.to_owned()),
                chosen_player: Some(Target::Binding("chosen_player".to_owned())),
                chosen_enemy: Some(Target::Binding("chosen_enemy".to_owned())),
                ..Bindings::default()
            },
        )
    }
}

/// Potion inventory, offers, die controls, and combat usage matching `Spire.PotionInventory`.
pub struct PotionInventoryOps;

impl PotionInventoryOps {
    pub fn validate_state(state: &State) -> Result<(), String> {
        for (owner, inv) in &state.potions {
            if state.actor(owner)?.role != ActorRole::Player {
                return Err("only players can own potions".to_owned());
            }
            let _ = PotionInventory::new(inv.items.clone(), inv.limit)?;
        }
        for (owner, offers) in &state.potion_offers {
            if state.actor(owner)?.role != ActorRole::Player || offers.is_empty() {
                return Err("invalid potion reward offers".to_owned());
            }
        }
        Ok(())
    }

    pub fn put_deck(mut state: State, deck: Vec<Potion>) -> State {
        state.potion_deck = Some(deck.into());
        state
    }

    pub fn get(state: &State, owner: &str) -> PotionInventory {
        state.potions.get(owner).cloned().unwrap_or_default()
    }

    pub fn put(mut state: State, owner: &str, inventory: PotionInventory) -> Result<State, String> {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("only players have potion inventories".to_owned());
        }
        let validated = PotionInventory::new(inventory.items, inventory.limit)?;
        state.potions.insert(owner.to_owned(), validated);
        Ok(state)
    }

    pub fn gain(
        state: State,
        owner: &str,
        potion: Potion,
    ) -> Result<(&'static str, State), String> {
        let mut inv = Self::get(&state, owner);
        if PowerOps::blocks_gain(&state, owner, "potions") {
            Ok(("blocked", state))
        } else if inv.items.len() >= inv.limit {
            Ok(("full", state))
        } else {
            inv.items.push(potion);
            let next = Self::put(state, owner, inv)?;
            Ok(("ok", next))
        }
    }

    pub fn discard(state: State, owner: &str, index: usize) -> Result<(State, Potion), String> {
        let mut inv = Self::get(&state, owner);
        if index >= inv.items.len() {
            return Err("potion index out of bounds".to_owned());
        }
        let potion = inv.items.remove(index);
        let mut next = Self::put(state, owner, inv)?;
        if let Some(deck) = &mut next.potion_deck {
            deck.push(potion.clone());
        }
        Ok((next, potion))
    }

    pub fn reveal_for_purchase(mut state: State) -> (Option<Potion>, State) {
        if let Some(deck) = &mut state.potion_deck {
            if !deck.is_empty() {
                let p = deck.remove(0);
                return (Some(p), state);
            }
        }
        (None, state)
    }

    pub fn return_to_deck(mut state: State, potion: Potion) -> State {
        if let Some(deck) = &mut state.potion_deck {
            deck.push(potion);
        }
        state
    }

    pub fn offers<'a>(state: &'a State, owner: &str) -> &'a [Potion] {
        state
            .potion_offers
            .get(owner)
            .map(Vec::as_slice)
            .unwrap_or(&[])
    }

    pub fn offerable_count(state: &State, owner: &str, count: i64) -> Result<usize, String> {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("only players can receive potion offers".to_owned());
        }
        if PowerOps::blocks_gain(state, owner, "potions") {
            Ok(0)
        } else {
            let deck_len = state.potion_deck.as_ref().map_or(0, |d| d.len());
            Ok((count.max(0) as usize).min(deck_len))
        }
    }

    pub fn offer(
        mut state: State,
        owner: &str,
        count: usize,
    ) -> Result<(State, TraceEvent), String> {
        if count == 0 {
            let mut tr = TraceEvent::new("potions_offered");
            tr.amount = Some(0);
            return Ok((state, tr));
        }
        let mut deck = state
            .potion_deck
            .take()
            .ok_or_else(|| "potion offer requires potion_deck".to_owned())?;
        let split_at = count.min(deck.len());
        let drawn: Vec<Potion> = deck.drain(..split_at).collect();
        let drawn_len = drawn.len();
        state.potion_deck = Some(deck);
        state
            .potion_offers
            .entry(owner.to_owned())
            .or_default()
            .extend(drawn);
        let mut tr = TraceEvent::new("potions_offered");
        tr.owner = Some(owner.to_owned());
        tr.amount = Some(drawn_len as i64);
        Ok((state, tr))
    }

    pub fn reward_actions(state: &State, owner: &str) -> Vec<CombatAction> {
        let inv = Self::get(state, owner);
        let offers = Self::offers(state, owner);
        let declines: Vec<CombatAction> = (0..offers.len())
            .map(CombatAction::SkipPotionOffer)
            .collect();
        if PowerOps::blocks_gain(state, owner, "potions") {
            declines
        } else if inv.items.len() < inv.limit {
            let mut out: Vec<CombatAction> = (0..offers.len())
                .map(CombatAction::ClaimPotionOffer)
                .collect();
            out.extend(declines);
            out
        } else {
            let mut out: Vec<CombatAction> = (0..inv.items.len())
                .map(CombatAction::DiscardPotion)
                .collect();
            out.extend(declines);
            out
        }
    }

    pub fn resolve_reward(
        mut state: State,
        owner: &str,
        action: &CombatAction,
    ) -> Result<(State, TraceEvent), String> {
        match action {
            CombatAction::DiscardPotion(index) => {
                let (next, potion) = Self::discard(state, owner, *index)?;
                let mut tr = TraceEvent::new("potion_discarded");
                tr.owner = Some(owner.to_owned());
                tr.metadata = Some(serde_json::json!({ "potion": potion.key }));
                Ok((next, tr))
            }
            CombatAction::ClaimPotionOffer(index) | CombatAction::SkipPotionOffer(index) => {
                let claim = matches!(action, CombatAction::ClaimPotionOffer(_));
                let mut offers = state.potion_offers.remove(owner).unwrap_or_default();
                if *index >= offers.len() {
                    return Err("potion offer index out of bounds".to_owned());
                }
                let potion = offers.remove(*index);
                if !offers.is_empty() {
                    state.potion_offers.insert(owner.to_owned(), offers);
                }
                if claim {
                    let (status, next) = Self::gain(state, owner, potion.clone())?;
                    if status != "ok" {
                        return Err("cannot claim potion offer when full or blocked".to_owned());
                    }
                    state = next;
                } else {
                    state = Self::return_to_deck(state, potion.clone());
                }
                let op = if claim {
                    "claim_potion_offer"
                } else {
                    "skip_potion_offer"
                };
                let mut tr = TraceEvent::new(op);
                tr.owner = Some(owner.to_owned());
                tr.metadata = Some(serde_json::json!({ "potion": potion.key }));
                Ok((state, tr))
            }
            _ => Err("unsupported potion reward action".to_owned()),
        }
    }

    pub fn available(state: &State, owner: &str, outside_combat: bool) -> Vec<CombatAction> {
        Self::get(state, owner)
            .items
            .iter()
            .enumerate()
            .filter_map(|(index, potion)| {
                if potion.body.is_some() && (!outside_combat || potion.outside_combat) {
                    Some(CombatAction::UsePotion(index))
                } else {
                    None
                }
            })
            .collect()
    }

    pub fn register_die_controls(mut state: State, owner: &str) -> Result<State, String> {
        for (id, _index, potion) in Self::die_controls(&state, owner) {
            if let Some(ctrl) = potion.die_control {
                state = DieControlOps::register(state, id, ctrl)?;
            }
        }
        Ok(state)
    }

    pub fn commit_die_control(
        mut state: State,
        owner: &str,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let controls = Self::die_controls(&state, owner);
        let ids: Vec<String> = controls.iter().map(|(id, _, _)| id.clone()).collect();
        let used = controls
            .iter()
            .find(|(id, _, _)| state.die_control_uses.contains_key(id))
            .cloned();
        let trace = if let Some((_, index, potion)) = used {
            let (next, _) = Self::discard(state, owner, index)?;
            state = next;
            vec![Self::use_marker(owner, index, &potion)]
        } else {
            Vec::new()
        };
        for id in &ids {
            state.die_controls.remove(id);
            state.die_control_uses.remove(id);
        }
        Ok((state, trace))
    }

    fn die_controls(state: &State, owner: &str) -> Vec<(String, usize, Potion)> {
        Self::get(state, owner)
            .items
            .into_iter()
            .enumerate()
            .filter_map(|(index, potion)| {
                if potion.die_control.is_some() {
                    Some((format!("@potion-die/{index}"), index, potion))
                } else {
                    None
                }
            })
            .collect()
    }

    pub fn use_potion(
        state: State,
        owner: &str,
        index: usize,
        preview: bool,
        options: RunOptions<'_>,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (state, potion) = Self::discard(state, owner, index)?;
        let rule = PotionOps::bind(&potion, owner)?;
        let marker = Self::use_marker(owner, index, &potion);
        let res = if preview {
            preview_transition(state, &rule, options, host)?
        } else {
            run(state, &rule, options, host)?
        };
        match res {
            TransitionResult::Ok { state, trace } => {
                let mut full = Vec::with_capacity(1 + trace.len());
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Ok { state, trace: full })
            }
            TransitionResult::Chance {
                state,
                trace,
                blocked_effect,
            } => {
                let mut full = Vec::with_capacity(1 + trace.len());
                full.push(marker);
                full.extend(trace);
                Ok(TransitionResult::Chance {
                    state,
                    trace: full,
                    blocked_effect,
                })
            }
        }
    }

    fn use_marker(owner: &str, index: usize, potion: &Potion) -> TraceEvent {
        let mut tr = TraceEvent::new("potion_used");
        tr.owner = Some(owner.to_owned());
        tr.option = Some(index);
        tr.metadata = Some(serde_json::json!({ "potion": potion.key }));
        tr
    }

    pub fn revive(
        state: State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<(State, Option<LethalRevival>), String> {
        let inv = Self::get(&state, owner);
        let Some(index) = inv.items.iter().position(|p| p.lethal_revival.is_some()) else {
            return Ok((state, None));
        };
        let max_hp = state.actor(owner)?.max_hp;
        let (next, potion) = Self::discard(state, owner, index)?;
        let qty = potion
            .lethal_revival
            .as_ref()
            .ok_or_else(|| "missing potion lethal_revival".to_owned())?;
        let hp = eval_quantity(qty, &next, None, host)?;
        Ok((
            next,
            Some(LethalRevival {
                source: potion.key,
                restored_hp: hp.min(max_hp),
            }),
        ))
    }
}

/// Potion reward offer matching `Spire.PotionReward`.
pub struct PotionRewardOps;

impl PotionRewardOps {
    pub fn resolve(
        state: State,
        rule: &PotionReward,
        preview: bool,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<HostRuleOutcome, String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let count = eval_quantity(&rule.count, &state, catalog, host)?;
        let available = PotionInventoryOps::offerable_count(&state, &owner, count)?;
        if preview && available > 0 {
            Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: BlockedEffect {
                    op: "offer_potions".to_owned(),
                    target: Some(owner),
                    offer_count: Some(available as i64),
                    ..Default::default()
                },
            })
        } else {
            let (next, tr) = PotionInventoryOps::offer(state, &owner, available)?;
            Ok(HostRuleOutcome::Done {
                state: next,
                trace: vec![tr],
            })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use crate::choices::Choices;
    use crate::powers::tests::MockEnemyHost;
    use crate::powers::M2bHost;
    use crate::resolver::PreviewResult;
    use crate::state::Zones;
    use crate::types::OrbBoard;

    fn orb_state() -> State {
        let mut actors = BTreeMap::new();
        let p = Actor::with_orb_board(ActorRole::Player, 30, 30, Some(OrbBoard::Defect)).unwrap();
        actors.insert("p".to_owned(), p);
        actors.insert(
            "e1".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        actors.insert(
            "e2".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut s = State::new(actors, 11).unwrap();
        s.put_zones("p", Zones::new()).unwrap();
        s
    }

    #[test]
    fn orbs_setup_channel_sorted_and_choose_option_when_full() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let state = orb_state();
        assert_eq!(state.actor("p").unwrap().orb_slots, 3);

        // Channel Lightning, Frost, Dark -> stored sorted [Dark, Frost, Lightning]
        let seq = RuntimeRule::sequence(vec![
            RuntimeRule::Ast(Rule::Orbs(Orbs {
                op: "channel_orb".to_owned(),
                owner: Target::Id("p".to_owned()),
                orb_type: Some("lightning".to_owned()),
                count: Quantity::literal("count", 1),
            })),
            RuntimeRule::Ast(Rule::Orbs(Orbs {
                op: "channel_orb".to_owned(),
                owner: Target::Id("p".to_owned()),
                orb_type: Some("frost".to_owned()),
                count: Quantity::literal("count", 1),
            })),
            RuntimeRule::Ast(Rule::Orbs(Orbs {
                op: "channel_orb".to_owned(),
                owner: Target::Id("p".to_owned()),
                orb_type: Some("dark".to_owned()),
                count: Quantity::literal("count", 1),
            })),
        ]);
        let TransitionResult::Ok { state, .. } =
            run(state, &seq, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(
            state.actor("p").unwrap().orbs,
            vec![OrbType::Dark, OrbType::Frost, OrbType::Lightning]
        );

        // Channeling a 4th orb when full opens ChooseOption (NO evoke_oldest!)
        let ch4 = RuntimeRule::Ast(Rule::Orbs(Orbs {
            op: "channel_orb".to_owned(),
            owner: Target::Id("p".to_owned()),
            orb_type: Some("frost".to_owned()),
            count: Quantity::literal("count", 1),
        }));
        let TransitionResult::Ok { state: s2, .. } =
            run(state, &ch4, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert!(s2.pending_choice.is_some());
        assert_eq!(Choices::action_tag(&s2), Some("choose_option"));
        assert_eq!(Choices::available(&s2).len(), 3);
    }

    #[test]
    fn shivs_cap_5_overflow_and_virtual_attack() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let mut state = orb_state();
        state = ShivsOps::put(state, "p", 4).unwrap();

        let gain2 = RuntimeRule::Ast(Rule::Shivs(Shivs {
            op: "gain_shivs".to_owned(),
            owner: Target::Id("p".to_owned()),
            target: None,
            count: Some(Quantity::literal("count", 2)),
            bonus_damage: None,
        }));
        let TransitionResult::Ok { state: s1, .. } =
            run(state, &gain2, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(ShivsOps::count(&s1, "p").unwrap(), 5);
        assert_eq!(Choices::action_tag(&s1), Some("choose_shiv_overflow"));
        assert_eq!(
            Choices::available(&s1),
            vec![
                CombatAction::ChooseShivOverflow(vec![]),
                CombatAction::ChooseShivOverflow(vec!["e1".to_owned()]),
                CombatAction::ChooseShivOverflow(vec!["e2".to_owned()]),
            ]
        );

        let TransitionResult::Ok { state: s2, .. } = Choices::resolve(
            s1,
            &CombatAction::ChooseShivOverflow(vec!["e1".to_owned()]),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert_eq!(s2.actor("e1").unwrap().hp, 19);
        assert_eq!(ShivsOps::count(&s2, "p").unwrap(), 5);
        assert_eq!(s2.card_history.len(), 1);
    }

    #[test]
    fn poison_pool_30_scarce_preview_and_proc() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let mut state = orb_state();
        // Give e1 25 poison -> 5 remaining in pool
        let eff1 = Effect {
            op: "apply_poison".to_owned(),
            target: EffectTarget::Target(Target::Id("e1".to_owned())),
            amount: Quantity::literal("poison", 25),
            source: None,
        };
        let (s1, _) = Resolver::resolve(state, &eff1, None, &host).unwrap();
        state = s1;
        assert_eq!(PoisonOps::remaining(&state), 5);
        assert!(state.reactions.triggers.contains_key("@poison/proc"));

        // AoE apply_poison of 4 across 2 living enemies (4*2=8 > 5 remaining) -> preview RequiresChance
        let aoe = RuntimeRule::Ast(Rule::Effect(Effect {
            op: "apply_poison".to_owned(),
            target: EffectTarget::Selection(EnemySelection {
                struct_tag: StructTag::default(),
                scope: "all_enemies".to_owned(),
                anchor: None,
                trait_name: None,
            }),
            amount: Quantity::literal("poison", 4),
            source: None,
        }));
        let prev =
            crate::program::preview(state.clone(), &aoe, RunOptions::default(), &host).unwrap();
        assert!(matches!(prev, PreviewResult::RequiresChance { .. }));

        // Execute allocates all 5 remaining
        let TransitionResult::Ok { state: s2, .. } =
            run(state, &aoe, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(PoisonOps::remaining(&s2), 0);

        // Proc poison deals HP loss
        let TransitionResult::Ok { state: s3, .. } = run(
            s2,
            &RuntimeRule::Poison(crate::ast::Poison {}),
            RunOptions::default(),
            &host,
        )
        .unwrap() else {
            panic!("expected Ok");
        };
        assert!(s3.actor("e1").unwrap().hp < 20);
    }

    #[test]
    fn stance_draw_reshuffle_scry_and_potions_work() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let state = orb_state();

        // Stance: Calm -> Wrath grants +2 energy
        let enter_calm = RuntimeRule::Ast(Rule::StanceChange(StanceChange {
            owner: Target::Id("p".to_owned()),
            stance: "calm".to_owned(),
        }));
        let enter_wrath = RuntimeRule::Ast(Rule::StanceChange(StanceChange {
            owner: Target::Id("p".to_owned()),
            stance: "wrath".to_owned(),
        }));
        let TransitionResult::Ok { state, .. } =
            run(state, &enter_calm, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        let TransitionResult::Ok { mut state, .. } =
            run(state, &enter_wrath, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(state.actor("p").unwrap().energy, 2);
        assert_eq!(state.stance("p").unwrap(), Stance::Wrath);

        // Draw reshuffle updates combat_stats.shuffles
        let mut z = Zones::new();
        z.discard = vec!["c1".to_owned(), "c2".to_owned()];
        state.put_zones("p", z).unwrap();
        let draw2 = RuntimeRule::Ast(Rule::Effect(Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(Target::Id("p".to_owned())),
            amount: Quantity::literal("count", 2),
            source: None,
        }));
        // Preview is RequiresChance when draw/discard unknown
        let prev =
            crate::program::preview(state.clone(), &draw2, RunOptions::default(), &host).unwrap();
        assert!(matches!(prev, PreviewResult::RequiresChance { .. }));

        let TransitionResult::Ok { mut state, .. } =
            run(state, &draw2, RunOptions::default(), &host).unwrap()
        else {
            panic!("expected Ok");
        };
        assert_eq!(state.zones("p").unwrap().hand.len(), 2);
        assert_eq!(state.combat_stats["p"].shuffles, 1);

        // Potion ascension limit & reward preview
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let pot = bg.potions.values().next().unwrap().clone();
        let inv = PotionInventory::for_ascension(vec![pot.clone()], 4).unwrap();
        assert_eq!(inv.limit, 2);
        state = PotionInventoryOps::put(state, "p", inv).unwrap();
        state = PotionInventoryOps::put_deck(state, vec![pot]);
        let pr = RuntimeRule::Ast(Rule::PotionReward(PotionReward {
            owner: Target::Id("p".to_owned()),
            count: Quantity::literal("count", 1),
        }));
        let prev_pot = crate::program::preview(state, &pr, RunOptions::default(), &host).unwrap();
        assert!(matches!(prev_pot, PreviewResult::RequiresChance { .. }));
    }
}
