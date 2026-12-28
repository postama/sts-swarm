//! Card play lifecycle, costs, rules, moves, history, copies, replay, autoplay,
//! attachments, supply, economy, abilities, and completion matching Elixir `:spire`
//! (`Card`, `CardPlay`, `CardCost`, `CardCostGrant`, `CardPlayRule`, `CardBonus`,
//! `CardRetention`, `CardMove`, `CardAbilities`, `CardHistory`, `CardCopy`, `CardReplay`,
//! `HistoryCopy`, `Autoplay`, `CardAttachment`, `CardSupply`, `CardEconomy`, `FinishCard`).

#[cfg(test)]
use crate::resolver::PreviewResult;
use std::collections::{BTreeMap, BTreeSet};

use crate::ast::{
    Autoplay, CardAttachment, CardCopy, CardCost, CardCostGrant, CardCostSpec, CardEconomy,
    CardFilter, CardHistory, CardMove, CardPlayRule, CardPlayRuleConsume, CardPlayRuleCost,
    CardRef, CardReplay, CardRetention, CardSupply, ChooseEnemy, ChooseOption, ChoosePlayer,
    Condition, DefeatBonus, Deferred, DieAbilityCopy, DrawBranch, Effect, EffectTarget, FinishCard,
    HistoryCopy, Program, Quantity, QuantityExpr, Rule, Target, Trigger, VirtualAttack,
};
use crate::catalog::{Card, Catalog, EnemyPattern, Potion, Power, ResetRetention};
use crate::eval::{
    bind_condition_play, bind_condition_targets, bind_quantity_play, bind_quantity_targets,
    eval_card_filter, eval_condition, eval_quantity, resolve_card_copy, resolve_target_id,
    Bindings, CardBonusContext, CardTraits, EvalHost, PlayContext,
};
use crate::events::{simple_trigger, Event, EventType, Reactions};
use crate::powers::{base64_url_encode, PowerChangeOps, PowerOps};
use crate::program::{
    append_completion, bind_quantity_counts, bind_rule_context, bind_rule_targets,
    preview_transition, run, HostRuleOutcome, RuleHost, RunOptions,
};
use crate::resolver::{BlockedEffect, Resolver, TraceEvent, TransitionResult};
use crate::state::{State, Zones};
use crate::types::{
    Action, ActorRole, AttachmentPhase, CardAttachmentEntry, CardCompletion, CardCopyEntry,
    CardHistoryEntry, CardPlaySnapshot, Outcome, PowerEntry, RuntimeRule,
};

pub fn replay_eligible_filter() -> CardFilter {
    CardFilter::All(vec![
        CardFilter::Any(vec![
            CardFilter::Kind("attack".to_owned()),
            CardFilter::Kind("skill".to_owned()),
        ]),
        CardFilter::Flag("copyable".to_owned(), true),
        CardFilter::Flag("replayable".to_owned(), true),
    ])
}

pub fn history_copy_eligible_filter() -> CardFilter {
    CardFilter::All(vec![
        CardFilter::Any(vec![
            CardFilter::Kind("attack".to_owned()),
            CardFilter::Kind("skill".to_owned()),
        ]),
        CardFilter::Any(vec![
            CardFilter::Flag("copyable".to_owned(), true),
            CardFilter::Flag("copyable_by_history".to_owned(), true),
        ]),
    ])
}

/// Card definition helpers matching `Spire.Card`.
pub struct CardOps;

impl CardOps {
    pub fn play_condition_met(
        card: &Card,
        state: &State,
        catalog: Option<&Catalog>,
        owner: &str,
        copy: &str,
        x_energy: i64,
        manual_play: i64,
        retained_override: Option<i64>,
        host: &dyn EvalHost,
    ) -> Result<bool, String> {
        let retained_last_turn = match retained_override {
            Some(v) => v,
            None => {
                if state.zones(owner)?.retained.iter().any(|c| c == copy) {
                    1
                } else {
                    0
                }
            }
        };
        let bound_targets = bind_condition_targets(
            &card.play_condition,
            &Bindings {
                self_actor: Some(owner.to_owned()),
                source_card: Some(copy.to_owned()),
                ..Bindings::default()
            },
        )?;
        let ctx = PlayContext {
            retained_last_turn: Some(retained_last_turn),
            x_energy: Some(x_energy),
            manual_play: Some(manual_play),
            ..PlayContext::default()
        };
        let bound_play = bind_condition_play(&bound_targets, &ctx)?;
        eval_condition(&bound_play, state, catalog, host)
    }
}

/// Card cost binding, effective cost, payment, and ordering matching `Spire.CardCost`.
pub struct CardCostOps;

impl CardCostOps {
    pub fn bind_targets(cost: &CardCostSpec, bindings: &Bindings) -> Result<CardCostSpec, String> {
        match cost {
            CardCostSpec::XCost(xc) => Ok(CardCostSpec::XCost(xc.clone())),
            CardCostSpec::Fixed(q) => Ok(CardCostSpec::Fixed(bind_quantity_targets(q, bindings)?)),
        }
    }

    pub fn bind_play(cost: &CardCostSpec, ctx: &PlayContext) -> Result<CardCostSpec, String> {
        match cost {
            CardCostSpec::XCost(xc) => Ok(CardCostSpec::XCost(xc.clone())),
            CardCostSpec::Fixed(q) => Ok(CardCostSpec::Fixed(bind_quantity_play(q, ctx)?)),
        }
    }

    pub fn bind_counts(
        cost: &CardCostSpec,
        state: &State,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<CardCostSpec, String> {
        match cost {
            CardCostSpec::XCost(xc) => Ok(CardCostSpec::XCost(xc.clone())),
            CardCostSpec::Fixed(q) => Ok(CardCostSpec::Fixed(bind_quantity_counts(
                q, state, catalog, host,
            )?)),
        }
    }

    pub fn choices(
        cost: &CardCostSpec,
        state: &State,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<Vec<(Option<i64>, i64)>, String> {
        let avail = Self::available(state, owner)?;
        match cost {
            CardCostSpec::XCost(xc) => {
                if xc.waived {
                    return Ok(vec![(Some(0), 0)]);
                }
                if let Some(forced_q) = &xc.forced {
                    let amt = eval_quantity(forced_q, state, None, host)?;
                    return if amt <= avail {
                        Ok(vec![(Some(amt), amt)])
                    } else {
                        Ok(Vec::new())
                    };
                }
                let low = eval_quantity(&xc.minimum, state, None, host)?;
                if low <= avail {
                    Ok((low..=avail).map(|x| (Some(x), x)).collect())
                } else {
                    Ok(Vec::new())
                }
            }
            CardCostSpec::Fixed(q) => {
                let amt = eval_quantity(q, state, None, host)?;
                if amt <= avail {
                    Ok(vec![(None, amt)])
                } else {
                    Ok(Vec::new())
                }
            }
        }
    }

    pub fn effective(
        cost: &CardCostSpec,
        state: &State,
        owner: &str,
        card: &Card,
        copy: Option<&str>,
        host: &dyn EvalHost,
    ) -> Result<CardCostSpec, String> {
        let replacement = CardPlayRuleOps::cost(state, owner, card, host)?;
        let free_grant = copy.is_some_and(|c| {
            state
                .zones(owner)
                .is_ok_and(|z| z.free_grants.iter().any(|g| g == c))
        });

        match replacement {
            CardPlayRuleCost::Quantity(q) => {
                let val = eval_quantity(&q, state, None, host)?;
                match cost {
                    CardCostSpec::XCost(xc) => {
                        let mut next = xc.clone();
                        next.forced = Some(Quantity::literal("energy", val));
                        Ok(CardCostSpec::XCost(next))
                    }
                    CardCostSpec::Fixed(_) => {
                        Ok(CardCostSpec::Fixed(Quantity::literal("energy", val)))
                    }
                }
            }
            CardPlayRuleCost::Keyword(kw) if kw == "free" => Ok(Self::waive(cost)),
            _ if free_grant => Ok(Self::waive(cost)),
            _ => Self::discounted(cost, state, owner, copy),
        }
    }

    fn waive(cost: &CardCostSpec) -> CardCostSpec {
        match cost {
            CardCostSpec::XCost(_) => CardCostSpec::XCost(CardCost {
                struct_tag: Default::default(),
                minimum: Quantity::literal("energy", 0),
                forced: None,
                waived: true,
            }),
            CardCostSpec::Fixed(_) => CardCostSpec::Fixed(Quantity::literal("energy", 0)),
        }
    }

    pub fn discounted(
        cost: &CardCostSpec,
        state: &State,
        owner: &str,
        copy: Option<&str>,
    ) -> Result<CardCostSpec, String> {
        match cost {
            CardCostSpec::XCost(_) => Ok(cost.clone()),
            CardCostSpec::Fixed(q) => {
                let discount = copy
                    .and_then(|c| state.zones(owner).ok()?.cost_discounts.get(c).copied())
                    .unwrap_or(0);
                if discount == 0 {
                    Ok(cost.clone())
                } else {
                    Ok(CardCostSpec::Fixed(Quantity {
                        struct_tag: Default::default(),
                        unit: "energy".to_owned(),
                        expression: QuantityExpr::Subtract(
                            Box::new(q.clone()),
                            Box::new(Quantity::literal("energy", discount)),
                        ),
                    }))
                }
            }
        }
    }

    pub fn available(state: &State, owner: &str) -> Result<i64, String> {
        let actor = state.actor(owner)?;
        Ok(actor.energy + actor.miracles)
    }

    /// Pays Energy first, then Miracles directly.
    pub fn pay(
        state: State,
        owner: &str,
        cost: &Quantity,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        if cost.unit != "energy" {
            return Err("card payment requires energy unit".to_owned());
        }
        let amount = eval_quantity(cost, &state, None, host)?;
        if amount > Self::available(&state, owner)? {
            return Err("insufficient card payment".to_owned());
        }
        let energy = amount.min(state.actor(owner)?.energy);
        let spend_e = Effect {
            op: "spend_energy".to_owned(),
            target: EffectTarget::Target(Target::Id(owner.to_owned())),
            amount: Quantity::literal("energy", energy),
            source: None,
        };
        let (next, trace) = Resolver::resolve(state, &spend_e, None, host)?;
        if amount > energy {
            let spend_m = Effect {
                op: "spend_miracles".to_owned(),
                target: EffectTarget::Target(Target::Id(owner.to_owned())),
                amount: Quantity::literal("count", amount - energy),
                source: None,
            };
            let (done, tokens) = Resolver::resolve(next, &spend_m, None, host)?;
            Ok((done, vec![trace, tokens]))
        } else {
            Ok((next, vec![trace]))
        }
    }

    pub fn payment(cost: &CardCostSpec, chosen: Option<i64>) -> Result<Quantity, String> {
        match (cost, chosen) {
            (CardCostSpec::XCost(_), Some(c)) => Ok(Quantity::literal("energy", c)),
            (CardCostSpec::Fixed(q), None) => Ok(q.clone()),
            _ => Err("card payment does not match cost spec".to_owned()),
        }
    }

    pub fn play_context(state: &State, owner: &str, copy: &str) -> Result<PlayContext, String> {
        let retained = state.zones(owner)?.retained.iter().any(|c| c == copy);
        Ok(PlayContext {
            retained_last_turn: Some(if retained { 1 } else { 0 }),
            x_energy: Some(0),
            manual_play: Some(0),
            ..PlayContext::default()
        })
    }

    fn sort_key(
        cost: &CardCostSpec,
        state: &State,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<i64, String> {
        match cost {
            CardCostSpec::XCost(xc) if xc.waived => Ok(0),
            CardCostSpec::XCost(xc) => match &xc.forced {
                Some(q) => eval_quantity(q, state, catalog, host),
                None => Ok(11),
            },
            CardCostSpec::Fixed(q) => eval_quantity(q, state, catalog, host),
        }
    }

    pub fn order_copies(
        copies: &[String],
        state: &State,
        catalog: &Catalog,
        owner: &str,
        host: &dyn EvalHost,
    ) -> Result<Vec<String>, String> {
        let mut keyed: Vec<(i64, String)> = Vec::with_capacity(copies.len());
        for copy in copies {
            let card = catalog.card_in_state(state, copy)?;
            let bindings = Bindings {
                self_actor: Some(owner.to_owned()),
                target: Some(owner.to_owned()),
                source_card: Some(copy.clone()),
                ..Bindings::default()
            };
            let ctx = Self::play_context(state, owner, copy)?;
            let bound = Self::bind_targets(&card.cost, &bindings)?;
            let played = Self::bind_play(&bound, &ctx)?;
            let eff = Self::effective(&played, state, owner, card, Some(copy), host)?;
            let key = Self::sort_key(&eff, state, Some(catalog), host)?;
            keyed.push((key, copy.clone()));
        }
        // Stable descending sort matching Elixir `Enum.sort_by(..., :desc)`
        keyed.sort_by(|(ka, _), (kb, _)| kb.cmp(ka));
        Ok(keyed.into_iter().map(|(_, c)| c).collect())
    }
}

/// Filtered Power rules for card cost, destination, and consumption matching `Spire.CardPlayRule`.
pub struct CardPlayRuleOps;

impl CardPlayRuleOps {
    pub fn matching(
        state: &State,
        owner: &str,
        card: &Card,
    ) -> Result<Vec<(String, PowerEntry, CardPlayRule)>, String> {
        let mut out = Vec::new();
        for (key, entry) in PowerChangeOps::sources(state, owner) {
            if entry.stacks <= 0 {
                continue;
            }
            for rule in &entry.definition.card_rules {
                if entry.stacks >= Self::consumption(rule, entry)
                    && eval_card_filter(&rule.filter, card)?
                {
                    out.push((key.to_owned(), entry.clone(), rule.clone()));
                }
            }
        }
        Ok(out)
    }

    pub fn consumption(rule: &CardPlayRule, entry: &PowerEntry) -> i64 {
        match &rule.consume {
            CardPlayRuleConsume::Keyword(k) if k == "all" => entry.stacks,
            CardPlayRuleConsume::Count(c) => *c,
            CardPlayRuleConsume::Keyword(_) => 0,
        }
    }

    pub fn cost(
        state: &State,
        owner: &str,
        card: &Card,
        host: &dyn EvalHost,
    ) -> Result<CardPlayRuleCost, String> {
        let rules = Self::matching(state, owner, card)?;
        let mut replacements = Vec::new();
        let mut any_free = false;
        for (_, entry, rule) in &rules {
            match &rule.cost {
                CardPlayRuleCost::Quantity(q) => {
                    let bound = bind_quantity_targets(q, &Bindings::with_self(owner))?;
                    let bound = bind_quantity_play(
                        &bound,
                        &PlayContext {
                            power_stacks: Some(entry.stacks),
                            ..PlayContext::default()
                        },
                    )?;
                    replacements.push(eval_quantity(&bound, state, None, host)?);
                }
                CardPlayRuleCost::Keyword(k) if k == "free" => any_free = true,
                _ => {}
            }
        }
        if let Some(&max_val) = replacements.iter().max() {
            Ok(CardPlayRuleCost::Quantity(Quantity::literal(
                "energy", max_val,
            )))
        } else if any_free {
            Ok(CardPlayRuleCost::Keyword("free".to_owned()))
        } else {
            Ok(CardPlayRuleCost::Keyword("unchanged".to_owned()))
        }
    }

    pub fn destination(state: &State, owner: &str, card: &Card) -> Result<String, String> {
        let rules = Self::matching(state, owner, card)?;
        if rules.iter().any(|(_, _, r)| r.destination == "exhaust") {
            Ok("exhaust".to_owned())
        } else {
            Ok(card.destination.clone())
        }
    }
}

/// Per-copy free-cost or discount grants matching `Spire.CardCostGrant`.
pub struct CardCostGrantOps;

impl CardCostGrantOps {
    pub fn resolve(
        mut state: State,
        rule: &CardCostGrant,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let mut zones = state.zones(&owner)?.clone();
        let copies: Vec<String> = match rule.scope.as_str() {
            "card" => {
                let c = rule
                    .card
                    .as_ref()
                    .ok_or_else(|| "card cost grant missing card".to_owned())?;
                vec![resolve_card_copy(c)?.to_owned()]
            }
            "hand" => zones.hand.clone(),
            "retained" => zones
                .hand
                .iter()
                .filter(|c| zones.retained.contains(c))
                .cloned()
                .collect(),
            other => return Err(format!("unknown card cost grant scope: {other}")),
        };

        if !copies.iter().all(|c| zones.hand.contains(c)) {
            return Err("free-cost grants require held copies".to_owned());
        }

        if let Some(amount_q) = &rule.amount {
            let amount = eval_quantity(amount_q, &state, catalog, host)?;
            if amount != 0 {
                for copy in &copies {
                    *zones.cost_discounts.entry(copy.clone()).or_insert(0) += amount;
                }
            }
            state.put_zones(&owner, zones)?;
            let mut tr = TraceEvent::new("discount_card_cost");
            tr.owner = Some(owner);
            tr.amount = Some(amount);
            tr.cards = copies;
            Ok((state, tr))
        } else {
            for copy in &copies {
                if !zones.free_grants.contains(copy) {
                    zones.free_grants.push(copy.clone());
                }
            }
            zones.free_grants.sort();
            state.put_zones(&owner, zones)?;
            let mut tr = TraceEvent::new("waive_card_cost");
            tr.owner = Some(owner);
            tr.cards = copies;
            Ok((state, tr))
        }
    }
}

/// Temporary Retain grant matching `Spire.CardRetention`.
pub struct CardRetentionOps;

impl CardRetentionOps {
    pub fn resolve(mut state: State, rule: &CardRetention) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        let mut zones = state.zones(&owner)?.clone();
        if !zones.hand.contains(&copy) {
            return Err("Retain grant requires a hand copy".to_owned());
        }
        if !zones.retain_grants.contains(&copy) {
            zones.retain_grants.push(copy.clone());
            zones.retain_grants.sort();
        }
        state.put_zones(&owner, zones)?;
        let mut tr = TraceEvent::new("retain_card");
        tr.owner = Some(owner);
        tr.card = Some(copy);
        Ok((state, tr))
    }
}

/// Shared physical card movement matching `Spire.CardMove`.
pub struct CardMoveOps;

impl CardMoveOps {
    fn card_ref_is_copy(r: &CardRef, copy: &str) -> bool {
        matches!(r, CardRef::Copy(id) if id == copy)
    }

    fn quantity_references_copy(q: &Quantity, copy: &str) -> bool {
        match &q.expression {
            QuantityExpr::As(inner) | QuantityExpr::Scale(inner, _) => {
                Self::quantity_references_copy(inner, copy)
            }
            QuantityExpr::Add(a, b)
            | QuantityExpr::Subtract(a, b)
            | QuantityExpr::Multiply(a, b) => {
                Self::quantity_references_copy(a, copy) || Self::quantity_references_copy(b, copy)
            }
            QuantityExpr::Conditional(condition, yes, no) => {
                Self::condition_references_copy(condition, copy)
                    || Self::quantity_references_copy(yes, copy)
                    || Self::quantity_references_copy(no, copy)
            }
            QuantityExpr::Literal(_)
            | QuantityExpr::Resource(_, _)
            | QuantityExpr::EventAmount
            | QuantityExpr::Saved
            | QuantityExpr::SelectionCount
            | QuantityExpr::TurnStat(_, _)
            | QuantityExpr::CombatStat(_, _)
            | QuantityExpr::Shared(_)
            | QuantityExpr::IntendedHits(_)
            | QuantityExpr::LivingSummons(_)
            | QuantityExpr::PlayedCard(_)
            | QuantityExpr::Power(_)
            | QuantityExpr::CardBonus(_, _, _)
            | QuantityExpr::CardCount(_, _, _) => false,
        }
    }

    fn condition_references_copy(c: &Condition, copy: &str) -> bool {
        match c {
            Condition::Eq(a, b)
            | Condition::Lt(a, b)
            | Condition::Lte(a, b)
            | Condition::Gt(a, b)
            | Condition::Gte(a, b) => {
                Self::quantity_references_copy(a, copy) || Self::quantity_references_copy(b, copy)
            }
            Condition::HistoryMatch(_, cost, card) => {
                Self::quantity_references_copy(cost, copy)
                    || card
                        .as_ref()
                        .is_some_and(|r| Self::card_ref_is_copy(r, copy))
            }
            Condition::CardIn(_, r, _) | Condition::CardRetentionGranted(_, r) => {
                Self::card_ref_is_copy(r, copy)
            }
            Condition::All(items) | Condition::Any(items) => items
                .iter()
                .any(|item| Self::condition_references_copy(item, copy)),
            Condition::Not(inner) => Self::condition_references_copy(inner, copy),
            Condition::DieRolled | Condition::DefeatedAlly(_) | Condition::StanceIs(_, _) => false,
        }
    }

    fn runtime_rule_references_copy(r: &RuntimeRule, copy: &str) -> bool {
        match r {
            RuntimeRule::Ast(rule) => Self::rule_references_copy(rule, copy),
            RuntimeRule::CardCopy(rule) => {
                rule.source
                    .as_ref()
                    .is_some_and(|r| Self::card_ref_is_copy(r, copy))
                    || rule
                        .copy
                        .as_ref()
                        .is_some_and(|r| Self::card_ref_is_copy(r, copy))
                    || rule
                        .x_energy
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
                    || rule
                        .retained_last_turn
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
            }
            RuntimeRule::CardHistory(rule) => Self::card_ref_is_copy(&rule.card, copy),
            RuntimeRule::CardReplay(rule) => {
                Self::card_ref_is_copy(&rule.card, copy)
                    || Self::runtime_rule_references_copy(&rule.body, copy)
            }
            RuntimeRule::FinishScry(rule) => {
                rule.cards.iter().any(|r| Self::card_ref_is_copy(r, copy))
            }
            RuntimeRule::FinishCard(rule) => Self::card_ref_is_copy(&rule.card, copy),
            RuntimeRule::Poison(_) => false,
        }
    }

    fn rule_references_copy(r: &Rule, copy: &str) -> bool {
        match r {
            Rule::Program(program) => match program {
                Program::Sequence(rules) => {
                    rules.iter().any(|r| Self::rule_references_copy(r, copy))
                }
                Program::Conditional { condition, yes, no } => {
                    Self::condition_references_copy(condition, copy)
                        || Self::rule_references_copy(yes, copy)
                        || Self::rule_references_copy(no, copy)
                }
                Program::EachEnemy { body, .. } => Self::rule_references_copy(body, copy),
                Program::Repeat { count, body } => {
                    Self::quantity_references_copy(count, copy)
                        || Self::rule_references_copy(body, copy)
                }
                Program::Snapshot { quantity, body } => {
                    Self::quantity_references_copy(quantity, copy)
                        || Self::rule_references_copy(body, copy)
                }
                Program::Hits { amounts, count, .. } => {
                    amounts
                        .iter()
                        .any(|q| Self::quantity_references_copy(q, copy))
                        || Self::quantity_references_copy(count, copy)
                }
                Program::TransferAll { .. } | Program::ReactionCheckpoint => false,
            },
            Rule::Effect(rule) => Self::quantity_references_copy(&rule.amount, copy),
            Rule::Autoplay(rule) => {
                Self::card_ref_is_copy(&rule.card, copy)
                    || rule
                        .body
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
            }
            Rule::CardAttachment(rule) => {
                Self::card_ref_is_copy(&rule.card, copy)
                    || rule
                        .damage
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
                    || rule
                        .power
                        .as_ref()
                        .is_some_and(|p| Self::power_references_copy(p, copy))
            }
            Rule::CardCostGrant(rule) => {
                rule.card
                    .as_ref()
                    .is_some_and(|r| Self::card_ref_is_copy(r, copy))
                    || rule
                        .amount
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
            }
            Rule::CardEconomy(rule) => {
                rule.card
                    .as_ref()
                    .is_some_and(|r| Self::card_ref_is_copy(r, copy))
                    || rule
                        .body
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
                    || rule
                        .otherwise
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
                    || rule
                        .cost
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
            }
            Rule::CardMove(rule) => Self::card_ref_is_copy(&rule.card, copy),
            Rule::CardRetention(rule) => Self::card_ref_is_copy(&rule.card, copy),
            Rule::CardSupply(rule) => {
                Self::card_references_copy(&rule.template, copy)
                    || Self::quantity_references_copy(&rule.count, copy)
            }
            Rule::ChooseCards(rule) => {
                Self::condition_references_copy(&rule.condition, copy)
                    || Self::quantity_references_copy(&rule.minimum, copy)
                    || Self::quantity_references_copy(&rule.maximum, copy)
                    || Self::rule_references_copy(&rule.body, copy)
                    || rule
                        .after_selection
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
            }
            Rule::ChooseEnemy(rule) => {
                Self::rule_references_copy(&rule.body, copy)
                    || Self::rule_references_copy(&rule.if_none, copy)
            }
            Rule::ChooseOption(ChooseOption { options, .. }) => {
                options.iter().any(|r| Self::rule_references_copy(r, copy))
            }
            Rule::ChoosePlayer(ChoosePlayer { body, .. }) => Self::rule_references_copy(body, copy),
            Rule::DefeatBonus(DefeatBonus {
                hit,
                condition,
                bonus,
            }) => {
                Self::rule_references_copy(hit, copy)
                    || Self::condition_references_copy(condition, copy)
                    || Self::rule_references_copy(bonus, copy)
            }
            Rule::Deferred(Deferred { trigger }) => Self::trigger_references_copy(trigger, copy),
            Rule::DieAbilityCopy(DieAbilityCopy { fallback, .. }) => {
                Self::rule_references_copy(fallback, copy)
            }
            Rule::DrawBranch(DrawBranch {
                matched, unmatched, ..
            }) => {
                Self::rule_references_copy(matched, copy)
                    || Self::rule_references_copy(unmatched, copy)
            }
            Rule::DrawAndPlay(rule) => Self::quantity_references_copy(&rule.count, copy),
            Rule::HistoryCopy(rule) => Self::quantity_references_copy(&rule.cost, copy),
            Rule::HpLossGuard(rule) => {
                Self::card_ref_is_copy(&rule.card, copy)
                    || Self::quantity_references_copy(&rule.count, copy)
            }
            Rule::Orbs(rule) => Self::quantity_references_copy(&rule.count, copy),
            Rule::PotionReward(rule) => Self::quantity_references_copy(&rule.count, copy),
            Rule::PowerChange(rule) => {
                Self::power_references_copy(&rule.power, copy)
                    || Self::quantity_references_copy(&rule.amount, copy)
            }
            Rule::RunItemEffect(rule) => rule
                .amount
                .as_ref()
                .is_some_and(|q| Self::quantity_references_copy(q, copy)),
            Rule::RunItemHandoff(rule) => rule
                .effect
                .amount
                .as_ref()
                .is_some_and(|q| Self::quantity_references_copy(q, copy)),
            Rule::Scry(rule) => Self::quantity_references_copy(&rule.count, copy),
            Rule::SelectedHits(rule) => rule
                .amounts
                .iter()
                .any(|q| Self::quantity_references_copy(q, copy)),
            Rule::Shivs(rule) => {
                rule.count
                    .as_ref()
                    .is_some_and(|q| Self::quantity_references_copy(q, copy))
                    || rule
                        .bonus_damage
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
            }
            Rule::Summon(rule) => {
                rule.on_arrival
                    .as_ref()
                    .is_some_and(|r| Self::rule_references_copy(r, copy))
                    || Self::quantity_references_copy(&rule.count, copy)
                    || rule
                        .roster
                        .iter()
                        .any(|def| Self::enemy_pattern_references_copy(&def.pattern, copy))
            }
            Rule::TimedPower(rule) => {
                Self::power_references_copy(&rule.power, copy)
                    || rule
                        .expiry
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
                    || Self::quantity_references_copy(&rule.remaining, copy)
            }
            Rule::VirtualAttack(VirtualAttack { body, history, .. }) => {
                Self::rule_references_copy(body, copy)
                    || history
                        .as_ref()
                        .is_some_and(|card| Self::card_references_copy(card, copy))
            }
            Rule::Runtime(inner) => Self::runtime_rule_references_copy(inner, copy),
            Rule::DrawControl(_)
            | Rule::EnemyEscape(_)
            | Rule::Shuffle(_)
            | Rule::StanceChange(_) => false,
        }
    }

    fn card_cost_references_copy(cost: &CardCostSpec, copy: &str) -> bool {
        match cost {
            CardCostSpec::Fixed(q) => Self::quantity_references_copy(q, copy),
            CardCostSpec::XCost(x) => {
                Self::quantity_references_copy(&x.minimum, copy)
                    || x.forced
                        .as_ref()
                        .is_some_and(|q| Self::quantity_references_copy(q, copy))
            }
        }
    }

    fn card_references_copy(card: &Card, copy: &str) -> bool {
        Self::card_cost_references_copy(&card.cost, copy)
            || card
                .printed_cost
                .as_ref()
                .is_some_and(|cost| Self::card_cost_references_copy(cost, copy))
            || Self::rule_references_copy(&card.body, copy)
            || card
                .upgrade
                .as_ref()
                .is_some_and(|c| Self::card_references_copy(c, copy))
            || card
                .on_scry_discard
                .as_ref()
                .is_some_and(|r| Self::rule_references_copy(r, copy))
            || card
                .on_draw
                .as_ref()
                .is_some_and(|r| Self::rule_references_copy(r, copy))
            || card
                .on_master_deck_remove
                .as_ref()
                .is_some_and(|r| Self::rule_references_copy(r, copy))
            || Self::condition_references_copy(&card.play_condition, copy)
            || card
                .intrinsic
                .iter()
                .any(|t| Self::trigger_references_copy(t, copy))
    }

    fn enemy_pattern_references_copy(pattern: &EnemyPattern, copy: &str) -> bool {
        Self::rule_references_copy(&pattern.setup, copy)
            || pattern.script.iter().chain(&pattern.die_moves).any(|mv| {
                Self::rule_references_copy(&mv.body, copy)
                    || Self::rule_references_copy(&mv.intent, copy)
                    || mv
                        .facing
                        .as_ref()
                        .is_some_and(|r| Self::rule_references_copy(r, copy))
                    || mv
                        .sleep_until
                        .as_ref()
                        .is_some_and(|c| Self::condition_references_copy(c, copy))
                    || mv
                        .branches
                        .iter()
                        .any(|branch| Self::condition_references_copy(&branch.items.0, copy))
            })
    }

    fn potion_references_copy(potion: &Potion, copy: &str) -> bool {
        potion
            .body
            .as_ref()
            .is_some_and(|r| Self::rule_references_copy(r, copy))
            || potion
                .lethal_revival
                .as_ref()
                .is_some_and(|q| Self::quantity_references_copy(q, copy))
            || potion
                .die_control
                .as_ref()
                .is_some_and(|dc| Self::condition_references_copy(&dc.condition, copy))
            || potion
                .price
                .as_ref()
                .is_some_and(|q| Self::quantity_references_copy(q, copy))
    }

    fn power_references_copy(power: &Power, copy: &str) -> bool {
        power.triggers.iter()
            .any(|t| Self::trigger_references_copy(t, copy))
            || power.card_rules.iter().any(|r| {
                matches!(&r.cost, CardPlayRuleCost::Quantity(q) if Self::quantity_references_copy(q, copy))
            })
            || power.card_bonuses.iter().any(|b| Self::quantity_references_copy(&b.amount, copy))
            || power.hit_bonuses.iter().any(|b| {
                Self::condition_references_copy(&b.condition, copy)
                    || Self::quantity_references_copy(&b.amount, copy)
            })
            || power.orb_modifiers.iter().any(|m| {
                m.amount.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            })
            || power.card_block_bonus.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.hp_loss_cap.as_ref().is_some_and(|cap| Self::quantity_references_copy(&cap.limit, copy))
            || power.hp_floor.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.incoming_hit_cap.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.outgoing_damage_cap.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.incoming_hit_bonus.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.block_after_damage.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.reset_retention.iter().any(|r| matches!(r, ResetRetention::Quantity(q) if Self::quantity_references_copy(q, copy)))
            || power.turn_bonuses.iter().any(|q| Self::quantity_references_copy(q, copy))
            || power.lethal_revival.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.enemy_recovery.as_ref().is_some_and(|r| {
                Self::quantity_references_copy(&r.heal, copy)
                    || r.strength.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            })
            || power.regrowth.as_ref().is_some_and(|r| Self::quantity_references_copy(&r.hp, copy))
            || power.escape_gold_cost.as_ref().is_some_and(|q| Self::quantity_references_copy(q, copy))
            || power.attack_retaliation.as_ref().is_some_and(|r| Self::quantity_references_copy(&r.damage, copy))
            || power
                .active
                .as_ref()
                .is_some_and(|t| Self::trigger_references_copy(t, copy))
            || power
                .expiry
                .as_ref()
                .is_some_and(|r| Self::rule_references_copy(r, copy))
            || power
                .death_arrival
                .iter()
                .any(|r| Self::rule_references_copy(r, copy))
    }

    fn trigger_references_copy(t: &Trigger, copy: &str) -> bool {
        t.card
            .as_ref()
            .is_some_and(|r| Self::card_ref_is_copy(r, copy))
            || Self::condition_references_copy(&t.condition, copy)
            || Self::condition_references_copy(&t.resolution_condition, copy)
            || Self::rule_references_copy(&t.body, copy)
    }

    pub(crate) fn copy_has_special_binding(
        state: &State,
        catalog: Option<&Catalog>,
        enemy_rules: Option<&BTreeMap<String, EnemyPattern>>,
        zones: &Zones,
        copy: &str,
    ) -> bool {
        zones.known_top.iter().any(|c| c == copy)
            || state.card_attachments.contains_key(copy)
            || state.card_play_snapshots.contains_key(copy)
            || state
                .card_play_snapshots
                .values()
                .any(|s| Self::card_references_copy(&s.card, copy))
            || state.card_copies.contains_key(copy)
            || state
                .card_copies
                .values()
                .any(|e| e.source.as_deref() == Some(copy))
            || state.card_history.iter().any(|e| {
                e.source.as_deref() == Some(copy) || Self::card_references_copy(&e.card, copy)
            })
            || state
                .hp_loss_guards
                .values()
                .flatten()
                .any(|e| e.card == copy)
            || state
                .reactions
                .triggers
                .values()
                .any(|t| Self::trigger_references_copy(t, copy))
            || state.reactions.pending.iter().any(|p| {
                Self::runtime_rule_references_copy(&p.body, copy)
                    || Self::condition_references_copy(&p.condition, copy)
            })
            || state
                .reaction_continuations
                .iter()
                .any(|c| Self::runtime_rule_references_copy(&c.body, copy))
            || state.pending_choice.as_ref().is_some_and(|p| {
                Self::runtime_rule_references_copy(&p.spec, copy)
                    || p.continuation
                        .iter()
                        .any(|r| Self::runtime_rule_references_copy(r, copy))
            })
            || state
                .death_arrivals
                .values()
                .flatten()
                .any(|r| Self::runtime_rule_references_copy(r, copy))
            || state
                .powers
                .values()
                .flat_map(|m| m.values())
                .any(|p| Self::power_references_copy(&p.definition, copy))
            || state
                .die_controls
                .values()
                .any(|dc| Self::condition_references_copy(&dc.condition, copy))
            || state
                .regrowing
                .values()
                .any(|p| Self::power_references_copy(p, copy))
            || state
                .play_stack
                .iter()
                .any(|e| e.copy.as_deref() == Some(copy))
            || state
                .pending_choice
                .as_ref()
                .and_then(|p| p.completion.as_ref())
                .is_some_and(|c| c.copy == copy || Self::card_references_copy(&c.card, copy))
            || state
                .potions
                .values()
                .flat_map(|inv| &inv.items)
                .chain(state.potion_offers.values().flatten())
                .any(|p| Self::potion_references_copy(p, copy))
            || state
                .enemy_intents
                .values()
                .any(|r| Self::runtime_rule_references_copy(r, copy))
            || state
                .enemy_die_intents
                .values()
                .flatten()
                .any(|d| Self::runtime_rule_references_copy(&d.body, copy))
            || state
                .summons
                .values()
                .any(|s| Self::enemy_pattern_references_copy(&s.definition.pattern, copy))
            || enemy_rules.is_some_and(|rules| {
                rules
                    .values()
                    .any(|p| Self::enemy_pattern_references_copy(p, copy))
            })
            || catalog.is_some_and(|cat| {
                zones
                    .hand
                    .iter()
                    .chain(&zones.discard)
                    .chain(&zones.exhaust)
                    .chain(&zones.supply)
                    .chain(&zones.playing)
                    .chain(&zones.powers)
                    .chain(&zones.scry)
                    .chain(&zones.attached)
                    .chain(&zones.known_top)
                    .chain(&zones.known_draw)
                    .any(|visible_copy| {
                        cat.card_in_state(state, visible_copy)
                            .ok()
                            .is_some_and(|card| Self::card_references_copy(card, copy))
                    })
            })
    }

    pub(crate) fn sort_unordered_copies(
        state: &State,
        catalog: Option<&Catalog>,
        owner: &str,
        copies: &mut Vec<String>,
    ) -> Result<(), String> {
        let Some(cat) = catalog else {
            copies.sort();
            return Ok(());
        };
        let zones = state.zones(owner)?;
        let mut keyed = copies
            .iter()
            .map(|copy| {
                Ok((
                    cat.card_in_state(state, copy)?.key.clone(),
                    Self::copy_has_special_binding(state, Some(cat), None, zones, copy),
                    zones.discard.last().is_some_and(|c| c == copy),
                    zones.retained.iter().any(|c| c == copy),
                    zones.retain_grants.iter().any(|c| c == copy),
                    zones.free_grants.iter().any(|c| c == copy),
                    zones.cost_discounts.get(copy).copied().unwrap_or(0),
                    copy.clone(),
                ))
            })
            .collect::<Result<Vec<_>, String>>()?;
        keyed.sort();
        copies.clear();
        copies.extend(keyed.into_iter().map(|(_, _, _, _, _, _, _, copy)| copy));
        Ok(())
    }

    pub(crate) fn batch_exposes_concealed_discard(
        state: &State,
        moves: &[CardMove],
    ) -> Result<bool, String> {
        let mut by_owner: BTreeMap<&str, Vec<&str>> = BTreeMap::new();
        for move_rule in moves.iter().filter(|move_rule| move_rule.from == "discard") {
            let owner = resolve_target_id(&move_rule.owner)?;
            let copy = resolve_card_copy(&move_rule.card)?;
            by_owner.entry(owner).or_default().push(copy);
        }
        for (owner, copies) in by_owner {
            if Self::exposes_concealed_discard(state.zones(owner)?, &copies) {
                return Ok(true);
            }
        }
        Ok(false)
    }

    /// True when removing copies from discard exposes concealed order underneath.
    pub(crate) fn exposes_concealed_discard(zones: &Zones, moved_copies: &[&str]) -> bool {
        let top_moved = zones
            .discard
            .last()
            .is_some_and(|top| moved_copies.contains(&top.as_str()));
        top_moved
            && zones
                .discard
                .iter()
                .filter(|card| !moved_copies.contains(&card.as_str()))
                .count()
                >= 2
    }

    fn uncertain_zone_copy(
        state: &State,
        owner: &str,
        from: &str,
        copy: &str,
    ) -> Result<bool, String> {
        let zones = state.zones(owner)?;
        Ok(match from {
            "discard" => Self::exposes_concealed_discard(zones, &[copy]),
            "draw" => {
                !zones.known_top.iter().any(|c| c == copy)
                    && !zones.known_draw.iter().any(|c| c == copy)
            }
            _ => false,
        })
    }

    pub fn uncertain(state: &State, move_rule: &CardMove) -> Result<bool, String> {
        let owner = resolve_target_id(&move_rule.owner)?;
        let copy = resolve_card_copy(&move_rule.card)?;
        Self::uncertain_zone_copy(state, owner, &move_rule.from, copy)
    }

    pub fn resolve(
        state: State,
        move_rule: &CardMove,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&move_rule.owner)?.to_owned();
        let copy = resolve_card_copy(&move_rule.card)?.to_owned();
        let (mut next, result, mut events) = Self::transition(state, move_rule, catalog, None)?;
        if move_rule.reason == "manual_discard" {
            events.push(Event::count(EventType::DiscardAction, &owner, 1)?);
        }
        next = Reactions::record_window(next, &events, host)?;
        if result.destination.as_deref() == Some("supply") {
            next = CardAbilitiesOps::retire(next, &owner, &copy);
        }
        Ok((next, result))
    }

    pub fn resolve_batch(
        mut state: State,
        moves: &[CardMove],
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let Some(first) = moves.first() else {
            return Ok((state, Vec::new()));
        };
        let valid_pub = matches!(first.from.as_str(), "hand" | "discard" | "exhaust")
            && matches!(first.to.as_str(), "discard" | "exhaust");
        let valid_draw = first.from == "draw" && first.to == "exhaust" && first.reason == "effect";
        if !valid_pub && !valid_draw {
            return Err(
                "batch movement requires distinct copies with one public-zone transfer rule"
                    .to_owned(),
            );
        }
        let mut seen = BTreeSet::new();
        for m in moves {
            if m.owner != first.owner
                || m.from != first.from
                || m.to != first.to
                || m.reason != first.reason
                || !seen.insert(resolve_card_copy(&m.card)?)
            {
                return Err(
                    "batch movement requires distinct copies with one public-zone transfer rule"
                        .to_owned(),
                );
            }
        }

        let mut trace = Vec::with_capacity(moves.len());
        let mut events = Vec::new();
        for m in moves {
            let (next, res, evs) = Self::transition(state, m, catalog, None)?;
            state = next;
            trace.push(res);
            events.extend(evs);
        }
        if first.reason == "manual_discard" {
            let owner = resolve_target_id(&first.owner)?;
            events.push(Event::count(EventType::DiscardAction, owner, 1)?);
        }
        if !events.is_empty() {
            state = Reactions::record_window(state, &events, host)?;
        }
        for res in &trace {
            if res.destination.as_deref() == Some("supply") {
                if let (Some(owner), Some(copy)) = (&res.owner, &res.card) {
                    state = CardAbilitiesOps::retire(state, owner, copy);
                }
            }
        }
        Ok((state, trace))
    }

    pub fn transition(
        mut state: State,
        move_rule: &CardMove,
        catalog: Option<&Catalog>,
        exhaust_destination_override: Option<&str>,
    ) -> Result<(State, TraceEvent, Vec<Event>), String> {
        let owner = resolve_target_id(&move_rule.owner)?.to_owned();
        let copy = resolve_card_copy(&move_rule.card)?.to_owned();
        if !Zones::ALL_ZONES.contains(&move_rule.from.as_str())
            || !Zones::ALL_ZONES.contains(&move_rule.to.as_str())
        {
            return Err("invalid card movement zone".to_owned());
        }

        let destination = if move_rule.to == "exhaust" {
            match catalog {
                Some(cat) => cat
                    .card_in_state(&state, &copy)?
                    .exhaust_destination
                    .clone(),
                None => exhaust_destination_override.unwrap_or("exhaust").to_owned(),
            }
        } else {
            move_rule.to.clone()
        };
        if !Zones::ALL_ZONES.contains(&destination.as_str())
            || (move_rule.to == "exhaust" && !matches!(destination.as_str(), "exhaust" | "supply"))
        {
            return Err("invalid physical destination".to_owned());
        }

        let before = state.zones(&owner)?.clone();
        if !before.zone(&move_rule.from)?.contains(&copy) {
            return Err("card is not in the source zone".to_owned());
        }

        let mut zones = before.clone();
        if move_rule.from == "hand" {
            zones.remove_hand(&copy)?;
        } else {
            zones.zone_mut(&move_rule.from)?.retain(|c| c != &copy);
        }
        zones.zone_mut(&destination)?.push(copy.clone());

        let mut known = if move_rule.from == "draw" {
            before
                .known_top
                .iter()
                .filter(|c| *c != &copy)
                .cloned()
                .collect()
        } else {
            before.known_top.clone()
        };
        let mut contents = if move_rule.from == "draw" {
            before
                .known_draw
                .iter()
                .filter(|c| *c != &copy)
                .cloned()
                .collect()
        } else {
            before.known_draw.clone()
        };
        if destination == "draw" {
            if !contents.contains(&copy) {
                contents.push(copy.clone());
                contents.sort();
            }
            known.insert(0, copy.clone());
        }
        zones.known_top = known;
        zones.known_draw = contents;
        state.put_zones(&owner, zones)?;

        let mut result = TraceEvent::new("move_card");
        result.owner = Some(owner.clone());
        result.card = Some(copy.clone());
        result.from = Some(move_rule.from.clone());
        result.to = Some(move_rule.to.clone());
        result.destination = Some(destination.clone());
        result.reason = Some(move_rule.reason.clone());

        let mut events = vec![Event::new(
            EventType::CardMoved,
            &owner,
            Quantity::literal("count", 1),
            Some(copy.clone()),
            None,
        )?];
        if move_rule.to == "exhaust" && move_rule.from != "exhaust" {
            events.push(Event::new(
                EventType::CardExhausted,
                &owner,
                Quantity::literal("count", 1),
                Some(copy.clone()),
                None,
            )?);
        }
        if move_rule.to == "discard" && move_rule.from != "discard" && move_rule.reason != "cleanup"
        {
            events.push(Event::new(
                EventType::CardDiscarded,
                &owner,
                Quantity::literal("count", 1),
                Some(copy.clone()),
                None,
            )?);
        }
        if move_rule.reason == "manual_discard" {
            events.push(Event::new(
                EventType::ManualCardDiscarded,
                &owner,
                Quantity::literal("count", 1),
                Some(copy.clone()),
                None,
            )?);
        }
        if move_rule.reason == "scry" {
            events.push(Event::new(
                EventType::ScryDiscarded,
                &owner,
                Quantity::literal("count", 1),
                Some(copy),
                None,
            )?);
        }

        Ok((state, result, events))
    }
}

/// Copy-bound intrinsic abilities (Ethereal, etc.) matching `Spire.CardAbilities`.
pub struct CardAbilitiesOps;

impl CardAbilitiesOps {
    pub fn sync(mut state: State, catalog: &Catalog, owner: &str) -> Result<State, String> {
        let zones = state.zones(owner)?;
        let owner_prefix = Self::prefix(owner);
        let mut expected = Vec::new();
        for zone_name in Zones::ALL_ZONES {
            if zone_name == "supply" {
                continue;
            }
            for copy in zones.zone(zone_name)? {
                let card = catalog.card_in_state(&state, copy)?;
                let abilities = Self::abilities(card);
                for (index, trigger) in abilities.into_iter().enumerate() {
                    let bound = crate::events::bind_trigger_targets(
                        &trigger,
                        &Bindings {
                            self_actor: Some(owner.to_owned()),
                            source_card: Some(copy.clone()),
                            ..Bindings::default()
                        },
                    )?;
                    expected.push((Self::id(owner, copy, index), bound));
                }
            }
        }
        state
            .reactions
            .triggers
            .retain(|id, _| !id.starts_with(&owner_prefix));
        for (id, trigger) in expected {
            state.reactions.triggers.insert(id, trigger);
        }
        Ok(state)
    }

    pub fn retire(mut state: State, owner: &str, copy: &str) -> State {
        let prefix = Self::copy_prefix(owner, copy);
        state
            .reactions
            .triggers
            .retain(|id, _| !id.starts_with(&prefix));
        state
    }

    fn abilities(card: &Card) -> Vec<Trigger> {
        let owner = Target::Binding("self".to_owned());
        let copy = CardRef::Binding("source".to_owned());
        let mut list = card.intrinsic.clone();
        if card.ethereal {
            let mv = Rule::CardMove(CardMove {
                owner: owner.clone(),
                card: copy.clone(),
                from: "hand".to_owned(),
                to: "exhaust".to_owned(),
                reason: "ethereal".to_owned(),
            });
            list.push(simple_trigger(
                EventType::CardTurnEnd,
                RuntimeRule::Ast(mv),
                Some(owner.clone()),
                Some(copy.clone()),
            ));
        }
        list.into_iter()
            .map(|mut trig| {
                if trig.event == "card_turn_end" {
                    trig.resolution_condition = Condition::All(vec![
                        Condition::CardIn(owner.clone(), copy.clone(), "hand".to_owned()),
                        trig.resolution_condition,
                    ]);
                }
                trig
            })
            .collect()
    }

    fn prefix(owner: &str) -> String {
        format!("@intrinsic/{}/", base64_url_encode(owner))
    }

    fn copy_prefix(owner: &str, copy: &str) -> String {
        format!("{}{}/", Self::prefix(owner), base64_url_encode(copy))
    }

    fn id(owner: &str, copy: &str, index: usize) -> String {
        format!("{}{index}", Self::copy_prefix(owner, copy))
    }
}

/// Turn card-body play history and snapshots matching `Spire.CardHistory`.
pub struct CardHistoryOps;

impl CardHistoryOps {
    pub fn enter(mut state: State, rule: &CardHistory) -> Result<State, String> {
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        let snapshot = state
            .card_play_snapshots
            .get(&copy)
            .cloned()
            .ok_or_else(|| "missing card play snapshot".to_owned())?;
        if snapshot.owner != owner || snapshot.entered {
            return Err("card body already entered or owner mismatch".to_owned());
        }
        state = Self::record(
            state,
            &owner,
            Some(&copy),
            &snapshot.card,
            snapshot.x_energy,
            snapshot.fixed_zero,
        )?;
        if let Some(snap) = state.card_play_snapshots.get_mut(&copy) {
            snap.entered = true;
        }
        Ok(crate::resolver::AttackPlay::enter(
            state,
            owner,
            Some(copy),
            snapshot.card.kind,
        ))
    }

    pub fn fetch(state: &State, id: i64) -> Result<&CardHistoryEntry, String> {
        state
            .card_history
            .iter()
            .find(|e| e.id == id)
            .ok_or_else(|| "unknown card history entry".to_owned())
    }

    pub fn last_match(
        state: &State,
        owner: &str,
        cost: i64,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<Option<CardHistoryEntry>, String> {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("history copier must be a player".to_owned());
        }
        let filter = history_copy_eligible_filter();
        for entry in state.card_history.iter().rev() {
            if eval_card_filter(&filter, &entry.card)?
                && Self::current_cost(state, owner, entry, catalog, host)? == Some(cost)
            {
                return Ok(Some(entry.clone()));
            }
        }
        Ok(None)
    }

    pub fn current_cost(
        state: &State,
        owner: &str,
        entry: &CardHistoryEntry,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<Option<i64>, String> {
        let bindings = Bindings {
            self_actor: Some(owner.to_owned()),
            source_card: Some(
                entry
                    .source
                    .clone()
                    .unwrap_or_else(|| "@nonphysical-history".to_owned()),
            ),
            ..Bindings::default()
        };
        let ctx = PlayContext {
            x_energy: Some(0),
            retained_last_turn: Some(0),
            manual_play: Some(0),
            ..PlayContext::default()
        };
        let bound = CardCostOps::bind_targets(&entry.card.cost, &bindings)?;
        let played = CardCostOps::bind_play(&bound, &ctx)?;
        let eff = CardCostOps::effective(&played, state, owner, &entry.card, None, host)?;
        match eff {
            CardCostSpec::XCost(_) => Ok(None),
            CardCostSpec::Fixed(q) => Ok(Some(eval_quantity(&q, state, catalog, host)?)),
        }
    }

    /// Evaluates `Condition::HistoryMatch` with card-play consumption & hand->playing projection.
    pub fn eval_history_match(
        state: &State,
        catalog: Option<&Catalog>,
        owner: &str,
        cost: i64,
        current_card: Option<&str>,
        host: &dyn EvalHost,
    ) -> Result<bool, String> {
        let projected = if let Some(card_copy) = current_card {
            let cat =
                catalog.ok_or_else(|| "history_match with card requires catalog".to_owned())?;
            let definition = cat.card_in_state(state, card_copy)?;
            let (p1, _) = PowerChangeOps::consume_card_play(state.clone(), owner, definition)?;
            let (mut p2, _) = PowerChangeOps::consume_card_rules(p1, owner, definition, host)?;
            let mut zones = p2.zones(owner)?.clone();
            if zones.hand.iter().any(|c| c == card_copy) {
                zones.remove_hand(card_copy)?;
                zones.playing.push(card_copy.to_owned());
                p2.put_zones(owner, zones)?;
            }
            p2
        } else {
            state.clone()
        };
        Ok(Self::last_match(&projected, owner, cost, catalog, host)?.is_some())
    }

    pub fn start(
        mut state: State,
        owner: &str,
        copy: &str,
        card: &Card,
        x_energy: i64,
        fixed_zero: bool,
    ) -> Result<State, String> {
        if state.actor(owner)?.role != ActorRole::Player
            || state.card_play_snapshots.contains_key(copy)
            || x_energy < 0
        {
            return Err("card play already active or invalid owner".to_owned());
        }
        state.card_play_snapshots.insert(
            copy.to_owned(),
            CardPlaySnapshot {
                owner: owner.to_owned(),
                card: card.clone(),
                x_energy,
                entered: false,
                fixed_zero,
            },
        );
        Ok(state)
    }

    pub fn complete(
        mut state: State,
        owner: &str,
        copy: &str,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        let Some(snap) = state.card_play_snapshots.remove(copy) else {
            return Ok(state);
        };
        if snap.owner != owner {
            return Err("card history owner mismatch".to_owned());
        }
        if snap.entered {
            state = crate::resolver::AttackPlay::leave(state, owner, Some(copy), host)?;
        }
        Ok(state)
    }

    pub fn record(
        mut state: State,
        owner: &str,
        source: Option<&str>,
        card: &Card,
        x_energy: i64,
        fixed_zero: bool,
    ) -> Result<State, String> {
        if state.actor(owner)?.role != ActorRole::Player || x_energy < 0 {
            return Err("invalid history source".to_owned());
        }
        Catalog::validate_card(card)?;
        let entry = CardHistoryEntry {
            id: state.next_card_history,
            owner: owner.to_owned(),
            source: source.map(str::to_owned),
            card: card.clone(),
            x_energy,
            fixed_zero,
        };
        state.card_history.push(entry);
        state.next_card_history += 1;
        Ok(state)
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        if state.next_card_history <= 0 {
            return Err("invalid card history storage".to_owned());
        }
        for (copy, snap) in &state.card_play_snapshots {
            if copy.is_empty()
                || snap.x_energy < 0
                || state.actor(&snap.owner)?.role != ActorRole::Player
                || !state.zones(&snap.owner)?.contains_any(copy)
            {
                return Err("active play snapshot needs its owned physical copy".to_owned());
            }
            Catalog::validate_card(&snap.card)?;
        }
        let mut prev_id = 0i64;
        for entry in &state.card_history {
            if entry.x_energy < 0
                || entry.id <= prev_id
                || entry.id >= state.next_card_history
                || state.actor(&entry.owner)?.role != ActorRole::Player
            {
                return Err("invalid completed card history entry".to_owned());
            }
            Catalog::validate_card(&entry.card)?;
            prev_id = entry.id;
        }
        Ok(())
    }
}

/// Card play lifecycle matching `Spire.CardPlay`.
pub struct CardPlayOps;

impl CardPlayOps {
    pub fn legal_actions(
        state: &State,
        catalog: &Catalog,
        player: &str,
        host: &dyn EvalHost,
    ) -> Result<Vec<Action>, String> {
        if !Self::play_open(state, player)? {
            return Ok(Vec::new());
        }
        let mut out = Vec::new();
        for copy in &state.zones(player)?.hand {
            out.extend(Self::actions_for_copy(state, catalog, player, copy, host)?);
        }
        Ok(out)
    }

    pub fn legal_action(
        state: &State,
        catalog: &Catalog,
        player: &str,
        action: &Action,
        host: &dyn EvalHost,
    ) -> Result<bool, String> {
        if !Self::play_open(state, player)? {
            return Ok(false);
        }
        if !state.zones(player)?.hand.contains(&action.copy) {
            return Ok(false);
        }
        Ok(Self::actions_for_copy(state, catalog, player, &action.copy, host)?.contains(action))
    }

    fn play_open(state: &State, player: &str) -> Result<bool, String> {
        if state.actor(player)?.role != ActorRole::Player {
            return Err("card owner must be a player".to_owned());
        }
        Ok(state.pending_choice.is_none()
            && state.reactions.pending.is_empty()
            && state.reaction_continuations.is_empty()
            && state.outcome() == Outcome::Ongoing)
    }

    fn actions_for_copy(
        state: &State,
        catalog: &Catalog,
        player: &str,
        copy: &str,
        host: &dyn EvalHost,
    ) -> Result<Vec<Action>, String> {
        let card = catalog.card_in_state(state, copy)?;
        let mut out = Vec::new();
        for target in Self::playable_targets(state, player, card) {
            let cost =
                Self::effective_cost(state, catalog, player, card, copy, target.as_deref(), host)?;
            for (x_energy, _) in CardCostOps::choices(&cost, state, player, host)? {
                if CardOps::play_condition_met(
                    card,
                    state,
                    Some(catalog),
                    player,
                    copy,
                    x_energy.unwrap_or(0),
                    1,
                    None,
                    host,
                )? {
                    out.push(Action::play_card(copy, target.clone(), x_energy)?);
                }
            }
        }
        Ok(out)
    }

    fn effective_cost(
        state: &State,
        catalog: &Catalog,
        player: &str,
        card: &Card,
        copy: &str,
        target: Option<&str>,
        host: &dyn EvalHost,
    ) -> Result<CardCostSpec, String> {
        let bound = CardCostOps::bind_targets(&card.cost, &Self::bindings(player, target, copy))?;
        let ctx = CardCostOps::play_context(state, player, copy)?;
        let played = CardCostOps::bind_play(&bound, &ctx)?;
        let eff = CardCostOps::effective(&played, state, player, card, Some(copy), host)?;
        CardCostOps::bind_counts(&eff, state, Some(catalog), host)
    }

    pub fn play(
        state: State,
        catalog: &Catalog,
        player: &str,
        action: &Action,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let (state, card, body, mut trace) = Self::prepare(state, catalog, player, action, host)?;
        let opts = RunOptions {
            combat: true,
            catalog: Some(catalog),
        };
        let TransitionResult::Ok {
            state,
            trace: body_trace,
        } = run(state, &body, opts, host)?
        else {
            return Err("unexpected chance boundary in play".to_owned());
        };
        let (state, cleanup) = Self::complete_or_wait(state, player, &action.copy, &card, host)?;
        trace.extend(body_trace);
        trace.push(cleanup);
        Ok((state, trace))
    }

    pub fn preview_transition(
        state: State,
        catalog: &Catalog,
        player: &str,
        action: &Action,
        host: &dyn RuleHost,
    ) -> Result<TransitionResult, String> {
        let (state, card, body, mut trace) = Self::prepare(state, catalog, player, action, host)?;
        let opts = RunOptions {
            combat: true,
            catalog: Some(catalog),
        };
        match preview_transition(state, &body, opts, host)? {
            TransitionResult::Ok {
                state,
                trace: body_trace,
            } => {
                let (state, cleanup) =
                    Self::complete_or_wait(state, player, &action.copy, &card, host)?;
                trace.extend(body_trace);
                trace.push(cleanup);
                Ok(TransitionResult::Ok { state, trace })
            }
            TransitionResult::Chance {
                state,
                trace: body_trace,
                blocked_effect,
            } => {
                trace.extend(body_trace);
                Ok(TransitionResult::Chance {
                    state,
                    trace,
                    blocked_effect,
                })
            }
        }
    }

    fn prepare(
        state: State,
        catalog: &Catalog,
        player: &str,
        action: &Action,
        host: &dyn RuleHost,
    ) -> Result<(State, Card, RuntimeRule, Vec<TraceEvent>), String> {
        if !Self::legal_action(&state, catalog, player, action, host)? {
            return Err("illegal card play".to_owned());
        }
        let mut card = catalog.card_in_state(&state, &action.copy)?.clone();
        card.destination = CardPlayRuleOps::destination(&state, player, &card)?;
        let cost = Self::effective_cost(
            &state,
            catalog,
            player,
            &card,
            &action.copy,
            action.target.as_deref(),
            host,
        )?;
        let fixed_zero = match &cost {
            CardCostSpec::Fixed(q) => eval_quantity(q, &state, Some(catalog), host)? == 0,
            CardCostSpec::XCost(_) => false,
        };
        let pay_qty = CardCostOps::payment(&cost, action.x_energy)?;
        let (state, mut payment) = CardCostOps::pay(state, player, &pay_qty, host)?;
        let (state, body, budgets) = Self::begin(
            state,
            catalog,
            player,
            &action.copy,
            "hand",
            action.target.as_deref(),
            None,
            action.x_energy.unwrap_or(0),
            fixed_zero,
            1,
            0,
            host,
        )?;
        payment.extend(budgets);
        let mut started = TraceEvent::new("card_started");
        started.card = Some(action.copy.clone());
        payment.push(started);
        Ok((state, card, body, payment))
    }

    #[allow(clippy::too_many_arguments)]
    pub fn begin(
        mut state: State,
        catalog: &Catalog,
        owner: &str,
        copy: &str,
        from: &str,
        target: Option<&str>,
        override_body: Option<&RuntimeRule>,
        x_energy: i64,
        fixed_zero: bool,
        manual_play: i64,
        forced_copies: i64,
        host: &dyn EvalHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        state = CardAbilitiesOps::sync(state, catalog, owner)?;
        let card = catalog.card_in_state(&state, copy)?.clone();
        if forced_copies < 0 {
            return Err("invalid forced-copy count".to_owned());
        }

        let mut context = CardCostOps::play_context(&state, owner, copy)?;
        context.x_energy = Some(x_energy);
        context.manual_play = Some(manual_play);
        context.card_bonus_context = Some(CardBonusContext {
            owner: owner.to_owned(),
            traits: CardTraits::from_card(&card),
            fixed_zero,
        });

        let (state, budgets) = PowerChangeOps::consume_card_play(state, owner, &card)?;
        let (state, copies, replay_trace) = if forced_copies > 0 {
            if !eval_card_filter(&replay_eligible_filter(), &card)? {
                return Err("forced multiplication requires an eligible original".to_owned());
            }
            let mut tr = TraceEvent::new("explicit_copies_reserved");
            tr.card = Some(copy.to_owned());
            tr.amount = Some(forced_copies);
            (state, forced_copies, vec![tr])
        } else {
            PowerChangeOps::consume_replay(state, owner, &card, host)?
        };
        let (mut state, modifiers) = PowerChangeOps::consume_card_rules(state, owner, &card, host)?;

        let mut zones = state.zones(owner)?.clone();
        if !zones.zone(from)?.iter().any(|c| c == copy) {
            return Err("card is not in play source".to_owned());
        }
        if from == "hand" {
            zones.remove_hand(copy)?;
        } else {
            zones.zone_mut(from)?.retain(|c| c != copy);
        }
        if from == "draw" {
            zones.known_top.retain(|c| c != copy);
            zones.known_draw.retain(|c| c != copy);
        }
        zones.playing.push(copy.to_owned());
        state.put_zones(owner, zones)?;

        state = CardHistoryOps::start(state, owner, copy, &card, x_energy, fixed_zero)?;

        let body_rt = match override_body {
            Some(b) => b.clone(),
            None => RuntimeRule::from((*card.body).clone()),
        };
        let body = if copies > 0 {
            CardReplayOps::sequence(
                owner,
                copy,
                target,
                &body_rt,
                x_energy,
                context.retained_last_turn.unwrap_or(0),
                manual_play,
                copies,
            )?
        } else {
            Self::bind_body(&body_rt, owner, target, copy, &context)?
        };

        let mut trace = budgets;
        trace.extend(replay_trace);
        trace.extend(modifiers);
        Ok((state, body, trace))
    }

    pub fn bind_body(
        body: &RuntimeRule,
        owner: &str,
        target: Option<&str>,
        copy: &str,
        context: &PlayContext,
    ) -> Result<RuntimeRule, String> {
        let bound_targets = bind_rule_targets(body, &Self::bindings(owner, target, copy))?;
        let bound = bind_rule_context(&bound_targets, context)?;
        let hist = RuntimeRule::CardHistory(CardHistory {
            owner: Target::Id(owner.to_owned()),
            card: CardRef::Copy(copy.to_owned()),
        });
        Ok(RuntimeRule::sequence(vec![hist, bound]))
    }

    pub fn complete_or_wait(
        mut state: State,
        player: &str,
        copy: &str,
        card: &Card,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        if state.pending_choice.is_none() && !state.reaction_continuations.is_empty() {
            let rule = RuntimeRule::FinishCard(FinishCard {
                owner: Target::Id(player.to_owned()),
                card: CardRef::Copy(copy.to_owned()),
                kind: card.kind.clone(),
                destination: card.destination.clone(),
                force_destination: false,
            });
            state = append_completion(state, rule)?;
            let mut tr = TraceEvent::new("card_waiting");
            tr.card = Some(copy.to_owned());
            Ok((state, tr))
        } else if state.pending_choice.is_none() {
            Self::finish(
                state,
                player,
                copy,
                &card.kind,
                &card.destination,
                &card.exhaust_destination,
                false,
                host,
            )
        } else {
            if let Some(pc) = state.pending_choice.as_mut() {
                pc.completion = Some(CardCompletion {
                    owner: player.to_owned(),
                    copy: copy.to_owned(),
                    card: card.clone(),
                });
            }
            let mut tr = TraceEvent::new("card_waiting");
            tr.card = Some(copy.to_owned());
            Ok((state, tr))
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn finish(
        state: State,
        player: &str,
        copy: &str,
        kind: &str,
        destination: &str,
        exhaust_destination: &str,
        force_destination: bool,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let (mut state, effective_dest, effective_force) =
            CardAttachmentOps::finish(state, player, copy, destination, force_destination)?;
        let zones = state.zones(player)?;
        let from = Zones::ALL_ZONES
            .iter()
            .find(|&&z| {
                zones
                    .zone(z)
                    .is_ok_and(|pile| pile.iter().any(|c| c == copy))
            })
            .copied();

        let (next_state, _movement, events) = if zones.playing.iter().any(|c| c == copy) {
            let mv = CardMove {
                owner: Target::Id(player.to_owned()),
                card: CardRef::Copy(copy.to_owned()),
                from: "playing".to_owned(),
                to: effective_dest,
                reason: "cleanup".to_owned(),
            };
            let (s, tr, evs) =
                CardMoveOps::transition(state, &mv, None, Some(exhaust_destination))?;
            (s, Some(tr), evs)
        } else if let Some(from_zone) = from {
            if effective_force && from_zone != exhaust_destination {
                let mv = CardMove {
                    owner: Target::Id(player.to_owned()),
                    card: CardRef::Copy(copy.to_owned()),
                    from: from_zone.to_owned(),
                    to: "exhaust".to_owned(),
                    reason: "effect".to_owned(),
                };
                let (s, tr, evs) =
                    CardMoveOps::transition(state, &mv, None, Some(exhaust_destination))?;
                (s, Some(tr), evs)
            } else {
                (state, None, Vec::new())
            }
        } else {
            return Err("played card has no physical location".to_owned());
        };
        state = next_state;

        let zones_after = state.zones(player)?;
        let final_dest = Zones::ALL_ZONES
            .iter()
            .find(|&&z| {
                zones_after
                    .zone(z)
                    .is_ok_and(|pile| pile.iter().any(|c| c == copy))
            })
            .copied()
            .ok_or_else(|| "played card has no physical location".to_owned())?;

        state = Self::record_completion(state, player, copy, kind, events, host)?;
        if final_dest == "supply" {
            state = CardAbilitiesOps::retire(state, player, copy);
        }
        let mut tr = TraceEvent::new("card_cleanup");
        tr.card = Some(copy.to_owned());
        tr.destination = Some(final_dest.to_owned());
        Ok((state, tr))
    }

    pub fn record_completion(
        mut state: State,
        player: &str,
        copy: &str,
        kind: &str,
        mut events: Vec<Event>,
        host: &dyn RuleHost,
    ) -> Result<State, String> {
        state = CardHistoryOps::complete(state, player, copy, host)?;
        events.push(Event::new(
            EventType::CardPlayed,
            player,
            Quantity::literal("count", 1),
            Some(copy.to_owned()),
            None,
        )?);
        let kind_ev = match kind {
            "attack" => Some(EventType::AttackPlayed),
            "skill" => Some(EventType::SkillPlayed),
            "power" => Some(EventType::PowerPlayed),
            _ => None,
        };
        if let Some(ev_t) = kind_ev {
            events.push(Event::new(
                ev_t,
                player,
                Quantity::literal("count", 1),
                Some(copy.to_owned()),
                None,
            )?);
        }
        Reactions::record_window(state, &events, host)
    }

    fn playable_targets(state: &State, player: &str, card: &Card) -> Vec<Option<String>> {
        if !card.playable || PowerOps::card_play_blocked(state, player, card) {
            return Vec::new();
        }
        match card.target.as_str() {
            "none" => vec![None],
            "enemy" => state
                .actors
                .iter()
                .filter(|(_, a)| a.role == ActorRole::Enemy && a.hp > 0)
                .map(|(id, _)| Some(id.clone()))
                .collect(),
            _ => Vec::new(),
        }
    }

    fn bindings(player: &str, target: Option<&str>, copy: &str) -> Bindings {
        Bindings {
            self_actor: Some(player.to_owned()),
            target: target.map(str::to_owned),
            source_card: Some(copy.to_owned()),
            ..Bindings::default()
        }
    }
}

/// Non-copyable Attack/Skill copy execution matching `Spire.CardCopy`.
pub struct CardCopyOps;

impl CardCopyOps {
    pub fn uncertain(state: &State, rule: &CardCopy) -> Result<bool, String> {
        if rule.op == "play_history_card_copy" {
            return Ok(false);
        }
        let owner = resolve_target_id(&rule.owner)?;
        let source_ref = rule
            .source
            .as_ref()
            .ok_or_else(|| "card copy missing source".to_owned())?;
        let source = resolve_card_copy(source_ref)?;
        let zones = state.zones(owner)?;
        Ok(zones.draw.iter().any(|c| c == source)
            && !zones.known_top.iter().any(|c| c == source)
            && !zones.known_draw.iter().any(|c| c == source))
    }

    pub fn execute(
        state: State,
        rule: &CardCopy,
        preview: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<HostRuleOutcome, String> {
        if rule.op == "finish_card_copy" {
            let (next, tr) = Self::complete(state, rule, catalog, host)?;
            return Ok(HostRuleOutcome::Done {
                state: next,
                trace: vec![tr],
            });
        }
        if preview && Self::uncertain(&state, rule)? {
            let owner = resolve_target_id(&rule.owner)?.to_owned();
            return Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: BlockedEffect {
                    op: rule.op.clone(),
                    target: Some(owner),
                    unknown_source: true,
                    ..Default::default()
                },
            });
        }
        let (next, body, prefix) = Self::expand(state, rule, catalog, host)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: prefix,
            body,
        })
    }

    pub fn expand(
        state: State,
        rule: &CardCopy,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let cat = catalog.ok_or_else(|| "card copy requires catalog context".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        if state.actor(&owner)?.role != ActorRole::Player {
            return Err("card copy owner must be a player".to_owned());
        }
        if rule.op == "play_history_card_copy" {
            let hist_id = rule
                .history
                .ok_or_else(|| "history card copy missing history id".to_owned())?;
            let entry = CardHistoryOps::fetch(&state, hist_id)?.clone();
            let mut copy_rule = rule.clone();
            copy_rule.source = entry.source.map(CardRef::Copy);
            Self::expand_card(state, &copy_rule, &entry.card, cat, host)
        } else {
            let source_ref = rule
                .source
                .as_ref()
                .ok_or_else(|| "card copy missing source".to_owned())?;
            let source = resolve_card_copy(source_ref)?;
            if !state.zones(&owner)?.contains_any(source) {
                return Err("copy source must be an owned card".to_owned());
            }
            let card = cat.card_in_state(&state, source)?.clone();
            Self::expand_card(state, rule, &card, cat, host)
        }
    }

    fn expand_card(
        state: State,
        rule: &CardCopy,
        card: &Card,
        catalog: &Catalog,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let eligibility = rule
            .eligibility
            .as_ref()
            .ok_or_else(|| "card copy missing eligibility filter".to_owned())?;
        let source_str = rule
            .source
            .as_ref()
            .and_then(|s| resolve_card_copy(s).ok())
            .map(str::to_owned);

        let skip_reason = if state.outcome() != Outcome::Ongoing {
            Some("combat_finished")
        } else if !matches!(card.kind.as_str(), "attack" | "skill")
            || !(card.copyable || card.copyable_by_history)
            || !eval_card_filter(eligibility, card)?
        {
            Some("ineligible")
        } else if !card.playable {
            Some("unplayable")
        } else if PowerOps::card_play_blocked(&state, owner, card) {
            Some("card_play_blocked")
        } else {
            None
        };

        let enemies: Vec<String> = state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy && a.hp > 0)
            .map(|(id, _)| id.clone())
            .collect();

        if let Some(reason) = skip_reason {
            return Ok(Self::skip(state, source_str, reason));
        }
        let target_id = match &rule.target {
            Some(t) => Some(resolve_target_id(t)?.to_owned()),
            None => None,
        };
        if card.target == "enemy" && target_id.is_none() && enemies.len() > 1 {
            let mut next_rule = rule.clone();
            next_rule.target = Some(Target::Binding("chosen_enemy".to_owned()));
            let choose = RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
                owner: Target::Id(owner.to_owned()),
                scope: "enemy".to_owned(),
                exclude: Vec::new(),
                optional: false,
                body: Box::new(Rule::from(RuntimeRule::CardCopy(next_rule))),
                if_none: Box::new(Rule::empty_sequence()),
            }));
            let mut tr = TraceEvent::new("copy_target_requested");
            tr.source = source_str;
            return Ok((state, choose, vec![tr]));
        }
        if card.target == "enemy" {
            let candidate = target_id.as_ref().or(enemies.first());
            if !candidate.is_some_and(|c| enemies.contains(c)) {
                return Ok(Self::skip(state, source_str, "target_unavailable"));
            }
        } else if target_id.is_some() {
            return Err("untargeted copy cannot choose an enemy".to_owned());
        }

        let resolved_target = if card.target == "enemy" {
            target_id.or_else(|| enemies.into_iter().next())
        } else {
            None
        };
        Self::start(
            state,
            rule,
            card,
            catalog,
            resolved_target.as_deref(),
            source_str,
            host,
        )
    }

    fn start(
        mut state: State,
        rule: &CardCopy,
        card: &Card,
        catalog: &Catalog,
        target: Option<&str>,
        source_str: Option<String>,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let original_state = state.clone();
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let mut copied = card.clone();
        copied.copyable = false;
        copied.copyable_by_history = false;
        let copy = catalog.instantiate(&mut state, copied.clone())?;
        let x = match &rule.x_energy {
            Some(q) => eval_quantity(q, &state, Some(catalog), host)?,
            None => 0,
        };
        let retained = match &rule.retained_last_turn {
            Some(q) => eval_quantity(q, &state, Some(catalog), host)?,
            None => 0,
        };

        if !CardOps::play_condition_met(
            &copied,
            &state,
            Some(catalog),
            &owner,
            &copy,
            x,
            0,
            Some(retained),
            host,
        )? {
            return Ok(Self::skip(original_state, source_str, "hand_requirement"));
        }
        if retained != 0 && retained != 1 {
            return Err("retained copy context must be zero or one".to_owned());
        }

        let mut zones = state.zones(&owner)?.clone();
        zones.playing.push(copy.clone());
        state.put_zones(&owner, zones)?;

        state.card_copies.insert(
            copy.clone(),
            CardCopyEntry {
                owner: owner.clone(),
                source: source_str.clone(),
                history: rule.history,
            },
        );

        let fixed_zero = Self::original_cost_was_zero(&state, rule, card);
        let (state, body, mut budgets) = CardPlayOps::begin(
            state, catalog, &owner, &copy, "playing", target, None, x, fixed_zero, 0, 0, host,
        )?;
        let finish = RuntimeRule::CardCopy(CardCopy {
            op: "finish_card_copy".to_owned(),
            owner: Target::Id(owner),
            source: None,
            target: None,
            copy: Some(CardRef::Copy(copy.clone())),
            kind: Some(card.kind.clone()),
            x_energy: None,
            retained_last_turn: None,
            eligibility: None,
            history: None,
        });
        let mut tr = TraceEvent::new("copy_started");
        tr.copy = Some(copy);
        tr.source = source_str;
        budgets.push(tr);
        Ok((state, RuntimeRule::sequence(vec![body, finish]), budgets))
    }

    fn original_cost_was_zero(state: &State, rule: &CardCopy, card: &Card) -> bool {
        if let Some(hist_id) = rule.history {
            if let Ok(entry) = CardHistoryOps::fetch(state, hist_id) {
                return entry.fixed_zero;
            }
        }
        if let Some(CardRef::Copy(src)) = &rule.source {
            if let Some(snap) = state.card_play_snapshots.get(src) {
                return snap.fixed_zero;
            }
        }
        matches!(
            &card.cost,
            CardCostSpec::Fixed(q) if q.unit == "energy" && q.expression == QuantityExpr::Literal(0)
        )
    }

    fn skip(
        state: State,
        source: Option<String>,
        reason: &str,
    ) -> (State, RuntimeRule, Vec<TraceEvent>) {
        let mut tr = TraceEvent::new("copy_skipped");
        tr.source = source;
        tr.reason = Some(reason.to_owned());
        (state, RuntimeRule::empty_sequence(), vec![tr])
    }

    pub fn complete(
        mut state: State,
        rule: &CardCopy,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let cat = catalog.ok_or_else(|| "card copy complete requires catalog".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy_ref = rule
            .copy
            .as_ref()
            .ok_or_else(|| "finish_card_copy missing copy".to_owned())?;
        let copy = resolve_card_copy(copy_ref)?.to_owned();
        let entry = state
            .card_copies
            .get(&copy)
            .cloned()
            .ok_or_else(|| "unknown active card copy".to_owned())?;
        let card = cat.card_in_state(&state, &copy)?.clone();
        if entry.owner != owner || Some(card.kind.as_str()) != rule.kind.as_deref() {
            return Err("invalid copy completion owner or kind".to_owned());
        }

        let mut zones = state.zones(&owner)?.clone();
        if zones.hand.contains(&copy) {
            zones.remove_hand(&copy)?;
        }
        for zone_name in Zones::ALL_ZONES {
            zones.zone_mut(zone_name)?.retain(|c| c != &copy);
        }
        zones.known_top.retain(|c| c != &copy);
        zones.known_draw.retain(|c| c != &copy);
        state.put_zones(&owner, zones)?;
        state.card_copies.remove(&copy);

        let kind = rule
            .kind
            .as_deref()
            .ok_or_else(|| "finish_card_copy missing kind".to_owned())?;
        state = CardPlayOps::record_completion(state, &owner, &copy, kind, Vec::new(), host)?;
        state = CardAbilitiesOps::sync(state, cat, &owner)?;
        let mut tr = TraceEvent::new("copy_finished");
        tr.copy = Some(copy);
        tr.source = entry.source;
        tr.destination = Some("vanished".to_owned());
        Ok((state, tr))
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        for (copy, entry) in &state.card_copies {
            if copy.is_empty()
                || entry.owner.is_empty()
                || state.actor(&entry.owner)?.role != ActorRole::Player
                || entry.source.as_deref() == Some(copy.as_str())
            {
                return Err("invalid active copy relationship".to_owned());
            }
            let Some(card) = state.card_instances.get(copy) else {
                return Err("active copy missing local definition".to_owned());
            };
            let zones = state.zones(&entry.owner)?;
            let source_valid = if let Some(hist_id) = entry.history {
                let hist = CardHistoryOps::fetch(state, hist_id)?;
                hist.source == entry.source
            } else {
                entry
                    .source
                    .as_deref()
                    .is_some_and(|src| zones.contains_any(src))
            };
            if !source_valid
                || !matches!(card.kind.as_str(), "attack" | "skill")
                || card.copyable
                || card.copyable_by_history
                || !zones.contains_any(copy)
            {
                return Err("active copy has no valid local definition or location".to_owned());
            }
        }
        Ok(())
    }
}

/// Reserved original card body resolved after free copies matching `Spire.CardReplay`.
pub struct CardReplayOps;

impl CardReplayOps {
    #[allow(clippy::too_many_arguments)]
    pub fn sequence(
        owner: &str,
        card: &str,
        target: Option<&str>,
        body: &RuntimeRule,
        x_energy: i64,
        retained_last_turn: i64,
        manual_play: i64,
        copies: i64,
    ) -> Result<RuntimeRule, String> {
        if copies <= 0 {
            return Err("CardReplay sequence requires positive copies".to_owned());
        }
        let copy_rule = RuntimeRule::CardCopy(CardCopy {
            op: "play_card_copy".to_owned(),
            owner: Target::Id(owner.to_owned()),
            source: Some(CardRef::Copy(card.to_owned())),
            target: None,
            copy: None,
            kind: None,
            x_energy: Some(Quantity::literal("energy", x_energy)),
            retained_last_turn: Some(Quantity::literal("count", retained_last_turn)),
            eligibility: Some(replay_eligible_filter()),
            history: None,
        });
        let each = RuntimeRule::sequence(vec![
            copy_rule,
            RuntimeRule::Ast(Rule::Program(Program::ReactionCheckpoint)),
        ]);
        let original = RuntimeRule::CardReplay(CardReplay {
            owner: Target::Id(owner.to_owned()),
            card: CardRef::Copy(card.to_owned()),
            target: target.map(|t| Target::Id(t.to_owned())),
            body: Box::new(body.clone()),
            x_energy,
            retained_last_turn,
            manual_play,
        });
        Ok(RuntimeRule::sequence(vec![
            RuntimeRule::Ast(Rule::Program(Program::Repeat {
                count: Quantity::literal("count", copies),
                body: Box::new(Rule::from(each)),
            })),
            original,
        ]))
    }

    pub fn expand(
        state: State,
        rule: &CardReplay,
        catalog: Option<&Catalog>,
        _host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let cat = catalog.ok_or_else(|| "card replay requires catalog".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        let card = cat.card_in_state(&state, &copy)?.clone();
        if !state.zones(&owner)?.playing.contains(&copy) {
            return Err("reserved original must still be playing".to_owned());
        }
        let enemies: Vec<String> = state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy && a.hp > 0)
            .map(|(id, _)| id.clone())
            .collect();
        let target = match &rule.target {
            Some(t) => {
                let tid = resolve_target_id(t)?;
                if enemies.iter().any(|e| e == tid) {
                    Some(tid.to_owned())
                } else {
                    None
                }
            }
            None => None,
        };
        if card.target == "enemy" && target.is_none() && enemies.len() > 1 {
            let mut next_rule = rule.clone();
            next_rule.target = Some(Target::Binding("chosen_enemy".to_owned()));
            let choose = RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
                owner: Target::Id(owner),
                scope: "enemy".to_owned(),
                exclude: Vec::new(),
                optional: false,
                body: Box::new(Rule::from(RuntimeRule::CardReplay(next_rule))),
                if_none: Box::new(Rule::empty_sequence()),
            }));
            let mut tr = TraceEvent::new("original_target_requested");
            tr.card = Some(copy);
            Ok((state, choose, vec![tr]))
        } else {
            let resolved_target = if card.target == "enemy" {
                target.or_else(|| enemies.into_iter().next())
            } else {
                None
            };
            let body = if card.target == "enemy" && resolved_target.is_none() {
                RuntimeRule::empty_sequence()
            } else {
                let fixed_zero = state
                    .card_play_snapshots
                    .get(&copy)
                    .map_or(false, |s| s.fixed_zero);
                let ctx = PlayContext {
                    x_energy: Some(rule.x_energy),
                    retained_last_turn: Some(rule.retained_last_turn),
                    manual_play: Some(rule.manual_play),
                    card_bonus_context: Some(CardBonusContext {
                        owner: owner.clone(),
                        traits: CardTraits::from_card(&card),
                        fixed_zero,
                    }),
                    ..PlayContext::default()
                };
                CardPlayOps::bind_body(&rule.body, &owner, resolved_target.as_deref(), &copy, &ctx)?
            };
            let mut tr = TraceEvent::new("original_resumed");
            tr.card = Some(copy);
            tr.target = resolved_target;
            Ok((state, body, vec![tr]))
        }
    }
}

/// Copies the last eligible history definition at the copying player's current cost (`Spire.HistoryCopy`).
pub struct HistoryCopyOps;

impl HistoryCopyOps {
    pub fn expand(
        state: State,
        rule: &HistoryCopy,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let cost = eval_quantity(&rule.cost, &state, catalog, host)?;
        match CardHistoryOps::last_match(&state, owner, cost, catalog, host)? {
            None => {
                let mut tr = TraceEvent::new("history_copy_skipped");
                tr.amount = Some(cost);
                tr.reason = Some("no_match".to_owned());
                Ok((state, RuntimeRule::empty_sequence(), vec![tr]))
            }
            Some(entry) => {
                let copy = RuntimeRule::CardCopy(CardCopy {
                    op: "play_history_card_copy".to_owned(),
                    owner: Target::Id(owner.to_owned()),
                    source: None,
                    target: rule.target.clone(),
                    copy: None,
                    kind: None,
                    x_energy: Some(Quantity::literal("energy", entry.x_energy)),
                    retained_last_turn: Some(Quantity::literal("count", 0)),
                    eligibility: Some(history_copy_eligible_filter()),
                    history: Some(entry.id),
                });
                let mut tr = TraceEvent::new("history_copy_selected");
                tr.id = Some(entry.id as u64);
                tr.amount = Some(cost);
                Ok((state, copy, vec![tr]))
            }
        }
    }
}

/// Free physical-card play from a public zone matching `Spire.Autoplay`.
pub struct AutoplayOps;

impl AutoplayOps {
    pub fn uncertain(state: &State, rule: &Autoplay) -> Result<bool, String> {
        let owner = resolve_target_id(&rule.owner)?;
        let copy = resolve_card_copy(&rule.card)?;
        CardMoveOps::uncertain_zone_copy(state, owner, &rule.from, copy)
    }

    pub fn execute(
        state: State,
        rule: &Autoplay,
        preview: bool,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<HostRuleOutcome, String> {
        if preview && Self::uncertain(&state, rule)? {
            let owner = resolve_target_id(&rule.owner)?.to_owned();
            return Ok(HostRuleOutcome::Chance {
                state,
                trace: Vec::new(),
                blocked_effect: BlockedEffect {
                    op: "autoplay_card".to_owned(),
                    target: Some(owner),
                    unknown_source: true,
                    ..Default::default()
                },
            });
        }
        let (next, body, markers) = Self::expand(state, rule, catalog, host)?;
        Ok(HostRuleOutcome::Expand {
            state: next,
            trace: markers,
            body,
        })
    }

    pub fn expand(
        state: State,
        rule: &Autoplay,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        let cat = catalog.ok_or_else(|| "free card play requires catalog context".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        let card = cat.card_in_state(&state, &copy)?.clone();
        if state.actor(&owner)?.role != ActorRole::Player
            || !state.zones(&owner)?.zone(&rule.from)?.contains(&copy)
        {
            return Err("free play requires an owned copy in its stated source zone".to_owned());
        }
        if let Some(reason) = Self::skip_reason(&state, &owner, rule, &card)? {
            return Ok(Self::skip(state, rule, reason, &card));
        }
        Self::attempt(state, rule, &card, cat, host)
    }

    fn skip_reason(
        state: &State,
        owner: &str,
        rule: &Autoplay,
        card: &Card,
    ) -> Result<Option<&'static str>, String> {
        if state.outcome() != Outcome::Ongoing {
            Ok(Some("combat_finished"))
        } else if rule.copies > 0 && !eval_card_filter(&replay_eligible_filter(), card)? {
            Ok(Some("ineligible"))
        } else if !card.playable {
            Ok(Some("unplayable"))
        } else if PowerOps::card_play_blocked(state, owner, card) {
            Ok(Some("card_play_blocked"))
        } else {
            Ok(None)
        }
    }

    fn attempt(
        state: State,
        rule: &Autoplay,
        card: &Card,
        catalog: &Catalog,
        host: &dyn RuleHost,
    ) -> Result<(State, RuntimeRule, Vec<TraceEvent>), String> {
        if rule.from == "draw" {
            let mv = CardMove {
                owner: rule.owner.clone(),
                card: rule.card.clone(),
                from: "draw".to_owned(),
                to: "playing".to_owned(),
                reason: "effect".to_owned(),
            };
            let (staged, movement) = CardMoveOps::resolve(state.clone(), &mv, Some(catalog), host)?;
            let mut next_rule = rule.clone();
            next_rule.from = "playing".to_owned();
            let (next, body, mut trace) = Self::attempt(staged, &next_rule, card, catalog, host)?;
            if trace.len() == 1 && trace[0].op == "autoplay_skipped" {
                let reason = trace[0].reason.as_deref().unwrap_or("unplayable");
                return Ok(Self::skip(state, rule, reason, card));
            }
            trace.insert(0, movement);
            return Ok((next, body, trace));
        }

        let owner = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        let enemies: Vec<String> = state
            .actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy && a.hp > 0)
            .map(|(id, _)| id.clone())
            .collect();

        if !CardOps::play_condition_met(
            card,
            &state,
            Some(catalog),
            &owner,
            &copy,
            0,
            0,
            None,
            host,
        )? {
            return Ok(Self::skip(state, rule, "hand_requirement", card));
        }

        let target_id = match &rule.target {
            Some(t) => Some(resolve_target_id(t)?.to_owned()),
            None => None,
        };
        if card.target == "enemy" && target_id.is_none() && enemies.len() > 1 {
            let mut next_rule = rule.clone();
            next_rule.target = Some(Target::Binding("chosen_enemy".to_owned()));
            let choice = RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
                owner: Target::Id(owner),
                scope: "enemy".to_owned(),
                exclude: Vec::new(),
                optional: false,
                body: Box::new(Rule::Autoplay(next_rule)),
                if_none: Box::new(Rule::empty_sequence()),
            }));
            let mut tr = TraceEvent::new("autoplay_target_requested");
            tr.card = Some(copy);
            return Ok((state, choice, vec![tr]));
        }
        if card.target == "enemy" {
            let cand = target_id.as_ref().or(enemies.first());
            if !cand.is_some_and(|c| enemies.contains(c)) {
                return Ok(Self::skip(state, rule, "target_unavailable", card));
            }
        } else if target_id.is_some() {
            return Err("untargeted free play cannot select an enemy".to_owned());
        }

        let resolved_target = if card.target == "enemy" {
            target_id.or_else(|| enemies.into_iter().next())
        } else {
            None
        };
        let force = rule.cleanup == "exhaust_after_play"
            || (rule.cleanup == "exhaust_unless_power" && card.kind != "power");
        let destination = if force {
            "exhaust".to_owned()
        } else {
            CardPlayRuleOps::destination(&state, &owner, card)?
        };
        let fixed_zero = Self::fixed_zero(
            &state,
            catalog,
            &owner,
            &copy,
            card,
            resolved_target.as_deref(),
            host,
        )?;
        let override_rt = rule.body.as_ref().map(|b| RuntimeRule::from((**b).clone()));
        let (state, body, mut budgets) = CardPlayOps::begin(
            state,
            catalog,
            &owner,
            &copy,
            &rule.from,
            resolved_target.as_deref(),
            override_rt.as_ref(),
            0,
            fixed_zero,
            0,
            rule.copies,
            host,
        )?;
        let cleanup = RuntimeRule::FinishCard(FinishCard {
            owner: Target::Id(owner),
            card: CardRef::Copy(copy.clone()),
            kind: card.kind.clone(),
            destination,
            force_destination: force,
        });
        let mut started = TraceEvent::new("card_started");
        started.card = Some(copy);
        started.reason = Some("free".to_owned());
        budgets.push(started);
        Ok((state, RuntimeRule::sequence(vec![body, cleanup]), budgets))
    }

    fn fixed_zero(
        state: &State,
        catalog: &Catalog,
        owner: &str,
        copy: &str,
        card: &Card,
        target: Option<&str>,
        host: &dyn EvalHost,
    ) -> Result<bool, String> {
        let bindings = Bindings {
            self_actor: Some(owner.to_owned()),
            target: target.map(str::to_owned),
            source_card: Some(copy.to_owned()),
            ..Bindings::default()
        };
        let bound = CardCostOps::bind_targets(&card.cost, &bindings)?;
        let ctx = CardCostOps::play_context(state, owner, copy)?;
        let played = CardCostOps::bind_play(&bound, &ctx)?;
        let eff = CardCostOps::effective(&played, state, owner, card, Some(copy), host)?;
        Ok(match eff {
            CardCostSpec::Fixed(q) => eval_quantity(&q, state, Some(catalog), host)? == 0,
            CardCostSpec::XCost(_) => false,
        })
    }

    fn skip(
        state: State,
        rule: &Autoplay,
        reason: &str,
        card: &Card,
    ) -> (State, RuntimeRule, Vec<TraceEvent>) {
        let destination = if reason == "unplayable"
            && rule.cleanup != "normal"
            && card.kind != "power"
            && card.exhaust_destination == "supply"
        {
            "exhaust"
        } else if reason == "unplayable" {
            card.unplayable_destination.as_str()
        } else {
            "discard"
        };
        let body =
            if rule.on_skip == "discard" && rule.from != destination && reason != "combat_finished"
            {
                RuntimeRule::Ast(Rule::CardMove(CardMove {
                    owner: rule.owner.clone(),
                    card: rule.card.clone(),
                    from: rule.from.clone(),
                    to: destination.to_owned(),
                    reason: "effect".to_owned(),
                }))
            } else {
                RuntimeRule::empty_sequence()
            };
        let mut tr = TraceEvent::new("autoplay_skipped");
        tr.card = resolve_card_copy(&rule.card).ok().map(str::to_owned);
        tr.reason = Some(reason.to_owned());
        (state, body, vec![tr])
    }
}

/// Physical card attachment matching `Spire.CardAttachment`.
pub struct CardAttachmentOps;

impl CardAttachmentOps {
    pub fn resolve(
        mut state: State,
        rule: &CardAttachment,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner_arg = resolve_target_id(&rule.owner)?.to_owned();
        let copy = resolve_card_copy(&rule.card)?.to_owned();
        if rule.op == "release_card_attachment" {
            return Self::release_entry(state, &owner_arg, &copy, host);
        }

        let root = Self::physical_root(&state, &copy, &mut Vec::new())?;
        let physical_owner = state
            .zones
            .iter()
            .find(|(_, z)| z.contains_any(&root))
            .map(|(id, _)| id.clone())
            .ok_or_else(|| "attachment requires its physical source".to_owned())?;
        let target = rule
            .target
            .as_ref()
            .ok_or_else(|| "attach_card missing target".to_owned())?;
        let target_id = resolve_target_id(target)?.to_owned();
        if state.actor(&owner_arg)?.role != ActorRole::Player
            || state.actor(&target_id)?.role != ActorRole::Enemy
        {
            return Err("attachments require a player and enemy".to_owned());
        }
        let power = rule
            .power
            .as_ref()
            .ok_or_else(|| "attach_card missing power".to_owned())?;
        Self::validate_power(power)?;

        let existing = state
            .card_attachments
            .values()
            .any(|entry| entry.power.key == power.key);
        if state.actor(&target_id)?.hp == 0 {
            let mut tr = TraceEvent::new("attachment_skipped");
            tr.reason = Some("defeated_target".to_owned());
            return Ok((state, tr));
        }
        if existing {
            let mut tr = TraceEvent::new("attachment_skipped");
            tr.reason = Some("already_attached".to_owned());
            return Ok((state, tr));
        }
        if state.card_attachments.contains_key(&root) {
            return Err("physical card already has an attachment".to_owned());
        }

        let damage_q = rule
            .damage
            .as_ref()
            .ok_or_else(|| "attach_card missing damage".to_owned())?;
        let damage = eval_quantity(damage_q, &state, None, host)?;
        if damage <= 0 {
            return Err("attachment damage must be positive".to_owned());
        }
        let active = state.card_play_snapshots.contains_key(&root);
        let entry = CardAttachmentEntry {
            id: state.next_card_attachment,
            owner: physical_owner.clone(),
            target: target_id.clone(),
            phase: if active {
                AttachmentPhase::Reserved
            } else {
                AttachmentPhase::Attached
            },
            power: (**power).clone(),
            damage,
        };

        if active {
            if !state.zones(&physical_owner)?.playing.contains(&root) {
                return Err("attachment source still resolving outside playing".to_owned());
            }
        } else {
            let zones = state.zones(&physical_owner)?;
            let from = Zones::ALL_ZONES
                .iter()
                .find(|&&z| zones.zone(z).is_ok_and(|p| p.contains(&root)))
                .copied()
                .ok_or_else(|| "attachment source missing from zones".to_owned())?;
            let mv = CardMove {
                owner: Target::Id(physical_owner.clone()),
                card: CardRef::Copy(root.clone()),
                from: from.to_owned(),
                to: "attached".to_owned(),
                reason: "effect".to_owned(),
            };
            let (next, _) = CardMoveOps::resolve(state, &mv, None, host)?;
            state = next;
        }

        state.card_attachments.insert(root.clone(), entry.clone());
        state.next_card_attachment = entry.id + 1;
        let (trig_id, trigger) = Self::installed(&root, &entry)?;
        state = Reactions::register(state, trig_id, trigger)?;

        let mut tr = TraceEvent::new("card_attached");
        tr.card = Some(root);
        tr.owner = Some(physical_owner);
        tr.target = Some(target_id);
        tr.amount = Some(damage);
        Ok((state, tr))
    }

    pub fn finish(
        mut state: State,
        owner: &str,
        card: &str,
        destination: &str,
        force_destination: bool,
    ) -> Result<(State, String, bool), String> {
        let Some(mut entry) = state.card_attachments.get(card).cloned() else {
            return Ok((state, destination.to_owned(), force_destination));
        };
        if entry.owner != owner {
            return Err("attachment finish owner mismatch".to_owned());
        }
        if entry.phase == AttachmentPhase::Released {
            state.card_attachments.remove(card);
            Ok((state, "discard".to_owned(), false))
        } else {
            entry.phase = AttachmentPhase::Attached;
            state.card_attachments.insert(card.to_owned(), entry);
            Ok((state, "attached".to_owned(), false))
        }
    }

    fn release_entry(
        mut state: State,
        owner: &str,
        card: &str,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let Some(mut entry) = state.card_attachments.get(card).cloned() else {
            let mut tr = TraceEvent::new("attachment_already_released");
            tr.card = Some(card.to_owned());
            return Ok((state, tr));
        };
        if entry.owner != owner {
            return Err("attachment release owner mismatch".to_owned());
        }
        let (trig_id, _) = Self::installed(card, &entry)?;
        state = Reactions::unregister(state, &trig_id);
        if state.card_play_snapshots.contains_key(card) {
            entry.phase = AttachmentPhase::Released;
            state.card_attachments.insert(card.to_owned(), entry);
            let mut tr = TraceEvent::new("attachment_released_while_playing");
            tr.card = Some(card.to_owned());
            Ok((state, tr))
        } else {
            state.card_attachments.remove(card);
            let mv = CardMove {
                owner: Target::Id(owner.to_owned()),
                card: CardRef::Copy(card.to_owned()),
                from: "attached".to_owned(),
                to: "discard".to_owned(),
                reason: "effect".to_owned(),
            };
            let (next, _) = CardMoveOps::resolve(state, &mv, None, host)?;
            let mut tr = TraceEvent::new("attachment_released");
            tr.card = Some(card.to_owned());
            Ok((next, tr))
        }
    }

    pub fn release_target(
        mut state: State,
        target: &str,
        host: &dyn RuleHost,
    ) -> Result<(State, Vec<TraceEvent>), String> {
        let to_release: Vec<(String, String)> = state
            .card_attachments
            .iter()
            .filter(|(_, entry)| entry.target == target && entry.phase != AttachmentPhase::Released)
            .map(|(card, entry)| (entry.owner.clone(), card.clone()))
            .collect();
        let mut trace = Vec::with_capacity(to_release.len());
        for (owner, card) in to_release {
            let (next, tr) = Self::release_entry(state, &owner, &card, host)?;
            state = next;
            trace.push(tr);
        }
        Ok((state, trace))
    }

    pub fn flush_terminal(mut state: State, host: &dyn RuleHost) -> Result<State, String> {
        if state.outcome() != Outcome::Won {
            return Ok(state);
        }
        let to_release: Vec<(String, String)> = state
            .card_attachments
            .iter()
            .filter_map(|(card, entry)| {
                if state.actor(&entry.target).is_ok_and(|a| a.hp == 0) {
                    Some((entry.owner.clone(), card.clone()))
                } else {
                    None
                }
            })
            .collect();
        for (owner, card) in to_release {
            let (next, _) = Self::release_entry(state, &owner, &card, host)?;
            state = next;
        }
        Ok(state)
    }

    fn physical_root(
        state: &State,
        copy: &str,
        visited: &mut Vec<String>,
    ) -> Result<String, String> {
        if visited.iter().any(|c| c == copy) {
            return Err("cyclic copied-card source".to_owned());
        }
        match state.card_copies.get(copy) {
            None => Ok(copy.to_owned()),
            Some(entry) => {
                let src = entry
                    .source
                    .as_deref()
                    .ok_or_else(|| "attachment copy missing physical source".to_owned())?;
                visited.push(copy.to_owned());
                Self::physical_root(state, src, visited)
            }
        }
    }

    fn installed(card: &str, entry: &CardAttachmentEntry) -> Result<(String, Trigger), String> {
        let trigger = entry
            .power
            .triggers
            .first()
            .ok_or_else(|| "attachment Power missing trigger".to_owned())?;
        let mut bound = PowerOps::bind(
            trigger,
            &entry.target,
            entry.damage,
            &Bindings {
                source_player: Some(entry.owner.clone()),
                ..Bindings::default()
            },
        )?;
        let release = RuntimeRule::Ast(Rule::CardAttachment(CardAttachment {
            op: "release_card_attachment".to_owned(),
            owner: Target::Id(entry.owner.clone()),
            card: CardRef::Copy(card.to_owned()),
            target: None,
            power: None,
            damage: None,
        }));
        bound.body = Box::new(Rule::from(RuntimeRule::sequence(vec![
            RuntimeRule::from((*bound.body).clone()),
            release,
        ])));
        bound.max_per_combat = Some(1);
        Ok((format!("@attachment/{}", entry.id), bound))
    }

    fn validate_power(power: &Power) -> Result<(), String> {
        let valid_trig = matches!(
            power.triggers.as_slice(),
            [t] if t.event == "actor_defeated" && t.actor == Some(Target::Binding("self".to_owned()))
        );
        if valid_trig
            && power.active.is_none()
            && power.duration == "combat"
            && power.card_rules.is_empty()
            && power.card_bonuses.is_empty()
            && power.hit_bonuses.is_empty()
            && power.card_block_bonus.is_none()
            && power.hp_loss_cap.is_none()
            && power.restriction.is_none()
            && power.reset_retention.is_empty()
            && !power.skip_end_turn_discard
            && power.lethal_revival.is_none()
        {
            Ok(())
        } else {
            Err("attachment needs one owner-scoped defeat ability without passive rules".to_owned())
        }
    }

    pub fn validate_state(state: &State) -> Result<(), String> {
        if state.next_card_attachment <= 0 {
            return Err("invalid card attachment storage".to_owned());
        }
        let mut seen_ids = BTreeSet::new();
        let mut seen_keys = BTreeSet::new();
        let mut expected = std::collections::BTreeMap::new();
        for (card, entry) in &state.card_attachments {
            if card.is_empty()
                || entry.id <= 0
                || entry.id >= state.next_card_attachment
                || entry.damage <= 0
                || state.actor(&entry.owner)?.role != ActorRole::Player
                || state.actor(&entry.target)?.role != ActorRole::Enemy
            {
                return Err("invalid card attachment entry".to_owned());
            }
            Self::validate_power(&entry.power)?;
            let zones = state.zones(&entry.owner)?;
            let valid_loc = if entry.phase == AttachmentPhase::Attached {
                zones.attached.contains(card)
            } else {
                zones.playing.contains(card) && state.card_play_snapshots.contains_key(card)
            };
            if !valid_loc {
                return Err("attachment physical location disagrees".to_owned());
            }
            if !seen_ids.insert(entry.id) || !seen_keys.insert(entry.power.key.clone()) {
                return Err("attachment IDs and combat-wide definitions must be unique".to_owned());
            }
            if entry.phase != AttachmentPhase::Released {
                let (id, trig) = Self::installed(card, entry)?;
                expected.insert(id, trig);
            }
        }
        for (owner, zones) in &state.zones {
            for card in &zones.attached {
                let Some(entry) = state.card_attachments.get(card) else {
                    return Err("attached physical card has no marker".to_owned());
                };
                if entry.owner != *owner || entry.phase != AttachmentPhase::Attached {
                    return Err("attached physical card has no marker".to_owned());
                }
            }
        }
        let actual: std::collections::BTreeMap<String, Trigger> = state
            .reactions
            .triggers
            .iter()
            .filter(|(id, _)| id.starts_with("@attachment/"))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        if expected != actual {
            return Err("attachment abilities disagree with physical markers".to_owned());
        }
        Ok(())
    }
}

/// Shared physical card supply matching `Spire.CardSupply`.
pub struct CardSupplyOps;

impl CardSupplyOps {
    pub const SHARED_DAZED_COUNT: usize = 10;
    pub const SHARED_BURN_COUNT: usize = 36;

    pub fn shared_status(card: &Card) -> Result<Card, String> {
        if card.kind != "status" || card.ethereal {
            return Err("shared_status requires a non-ethereal status card".to_owned());
        }
        let mut next = card.clone();
        if !next.tags.iter().any(|t| t == "shared_status_supply") {
            next.tags.push("shared_status_supply".to_owned());
            next.tags.sort();
        }
        Ok(next)
    }

    pub fn default_shared_status_supply(
        dazed: &Card,
        burn: &Card,
        active_burn_count: usize,
    ) -> Result<Vec<Card>, String> {
        let burn_shared = Self::shared_status(burn)?;
        let remaining_burns = Self::SHARED_BURN_COUNT.saturating_sub(active_burn_count);
        let mut supply = Vec::with_capacity(Self::SHARED_DAZED_COUNT + remaining_burns);
        for _ in 0..Self::SHARED_DAZED_COUNT {
            supply.push(dazed.clone());
        }
        for _ in 0..remaining_burns {
            supply.push(burn_shared.clone());
        }
        Ok(supply)
    }

    fn shared_face(card: &Card) -> bool {
        card.kind == "status"
            && !card.ethereal
            && card.tags.iter().any(|t| t == "board_game_status")
    }

    pub fn resolve(
        mut state: State,
        rule: &CardSupply,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let cat = catalog.ok_or_else(|| "card supply requires catalog".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?.to_owned();
        if state.actor(&owner)?.role != ActorRole::Player {
            return Err("supply recipient must be a player".to_owned());
        }
        let amount = eval_quantity(&rule.count, &state, Some(cat), host)?;
        if amount < 0 {
            return Err("invalid supply count".to_owned());
        }
        let shared_face = Self::shared_face(&rule.template);
        let template_key = &rule.template.key;

        let mut available: Vec<(String, String, bool)> = Vec::new();
        for (holder, zones) in &state.zones {
            if state.actor(holder)?.role != ActorRole::Player {
                continue;
            }
            for copy in &zones.supply {
                let card = cat.card_in_state(&state, copy)?;
                let shared = shared_face
                    && state.card_instances.contains_key(copy)
                    && card.tags.iter().any(|t| t == "shared_status_supply");
                if shared || Self::cards_mechanically_equal(card, &rule.template, template_key) {
                    available.push((holder.clone(), copy.clone(), shared));
                }
            }
        }
        available.sort();
        let available_before = available.len() as i64;
        let selected: Vec<(String, String, bool)> =
            available.into_iter().take(amount as usize).collect();
        let destination = if rule.destination == "draw_top" {
            "draw"
        } else {
            "discard"
        };

        let mut gained_copies = Vec::with_capacity(selected.len());
        for (holder, copy, shared) in &selected {
            if *shared {
                let replacement = Self::shared_status(&rule.template)?;
                state.card_instances.insert(copy.clone(), replacement);
            }
            if holder != &owner {
                let mut donor = state.zones(holder)?.clone();
                let mut recipient = state.zones(&owner)?.clone();
                donor.supply.retain(|c| c != copy);
                recipient.supply.push(copy.clone());
                state.put_zones(holder, donor)?;
                state.put_zones(&owner, recipient)?;
            }
            let mv = CardMove {
                owner: Target::Id(owner.clone()),
                card: CardRef::Copy(copy.clone()),
                from: "supply".to_owned(),
                to: destination.to_owned(),
                reason: "effect".to_owned(),
            };
            let (next, _) = CardMoveOps::resolve(state, &mv, Some(cat), host)?;
            state = next;
            gained_copies.push(copy.clone());
        }
        if !selected.is_empty() {
            state = CardAbilitiesOps::sync(state, cat, &owner)?;
        }

        let gained = gained_copies.len() as i64;
        let mut tr = TraceEvent::new("card_supply_gained");
        tr.owner = Some(owner);
        tr.amount = Some(gained);
        tr.before_count = Some(available_before);
        tr.cards = gained_copies;
        tr.metadata = Some(serde_json::json!({
            "requested": amount,
            "shortfall": amount - gained,
        }));
        Ok((state, tr))
    }

    fn cards_mechanically_equal(a: &Card, b: &Card, _template_key: &str) -> bool {
        // Matches Elixir `Card.mechanics(a) == Card.mechanics(b)` (excludes `key` and `upgrade` key).
        a.cost == b.cost
            && a.printed_cost == b.printed_cost
            && a.kind == b.kind
            && a.body == b.body
            && a.target == b.target
            && a.destination == b.destination
            && a.playable == b.playable
            && a.copyable == b.copyable
            && a.replayable == b.replayable
            && a.copyable_by_history == b.copyable_by_history
            && a.unplayable_destination == b.unplayable_destination
            && a.play_condition == b.play_condition
            && a.retain == b.retain
            && a.ethereal == b.ethereal
            && a.exhaust_destination == b.exhaust_destination
            && a.intrinsic == b.intrinsic
            && a.on_scry_discard == b.on_scry_discard
            && a.on_draw == b.on_draw
            && a.rarity == b.rarity
            && a.character == b.character
            && a.tags == b.tags
            && a.contains_strike == b.contains_strike
            && a.recoverable_from_exhaust == b.recoverable_from_exhaust
            && a.purgeable == b.purgeable
            && a.on_master_deck_remove == b.on_master_deck_remove
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CardCostResult {
    Fixed(i64),
    X,
    Unplayable,
}

/// Card economy rules reading live card costs matching `Spire.CardEconomy`.
pub struct CardEconomyOps;

impl CardEconomyOps {
    pub fn expand(
        state: State,
        rule: &CardEconomy,
        catalog: Option<&Catalog>,
        host: &dyn EvalHost,
    ) -> Result<RuntimeRule, String> {
        let cat = catalog.ok_or_else(|| "card economy requires catalog".to_owned())?;
        let owner = resolve_target_id(&rule.owner)?;
        match rule.op.as_str() {
            "on_discard_top_cost" => {
                let target = state.zones(owner)?.discard.last().cloned();
                let cost_q = rule
                    .cost
                    .as_ref()
                    .ok_or_else(|| "on_discard_top_cost missing cost".to_owned())?;
                let threshold = eval_quantity(cost_q, &state, Some(cat), host)?;
                if let Some(t) = target {
                    if Self::current_cost(&state, owner, &t, cat, host)?
                        == CardCostResult::Fixed(threshold)
                    {
                        let body = rule
                            .body
                            .as_ref()
                            .ok_or_else(|| "on_discard_top_cost missing body".to_owned())?;
                        return bind_rule_targets(
                            &RuntimeRule::from((**body).clone()),
                            &Bindings {
                                chosen_card: Some(CardRef::Copy(t)),
                                ..Bindings::default()
                            },
                        );
                    }
                }
                Ok(rule
                    .otherwise
                    .as_ref()
                    .map(|o| RuntimeRule::from((**o).clone()))
                    .unwrap_or_else(RuntimeRule::empty_sequence))
            }
            "recover_discard_cost" => {
                let cost_q = rule
                    .cost
                    .as_ref()
                    .ok_or_else(|| "recover_discard_cost missing cost".to_owned())?;
                let threshold = eval_quantity(cost_q, &state, Some(cat), host)?;
                let mut moves = Vec::new();
                let discard = state.zones(owner)?.discard.clone();
                let mut discard = discard;
                CardMoveOps::sort_unordered_copies(&state, Some(cat), owner, &mut discard)?;
                for copy in &discard {
                    if Self::current_cost(&state, owner, copy, cat, host)?
                        == CardCostResult::Fixed(threshold)
                    {
                        moves.push(RuntimeRule::Ast(Rule::CardMove(CardMove {
                            owner: Target::Id(owner.to_owned()),
                            card: CardRef::Copy(copy.clone()),
                            from: "discard".to_owned(),
                            to: "hand".to_owned(),
                            reason: "effect".to_owned(),
                        })));
                    }
                }
                Ok(RuntimeRule::sequence(moves))
            }
            "exhaust_for_energy" => {
                let card_ref = rule
                    .card
                    .as_ref()
                    .ok_or_else(|| "exhaust_for_energy missing card".to_owned())?;
                let copy = resolve_card_copy(card_ref)?;
                let amount = match Self::current_cost(&state, owner, copy, cat, host)? {
                    CardCostResult::X => Quantity {
                        struct_tag: Default::default(),
                        unit: "energy".to_owned(),
                        expression: QuantityExpr::Resource(
                            Target::Id(owner.to_owned()),
                            "energy".to_owned(),
                        ),
                    },
                    CardCostResult::Unplayable => Quantity::literal("energy", 0),
                    CardCostResult::Fixed(c) => Quantity::literal("energy", c),
                };
                Ok(RuntimeRule::sequence(vec![
                    RuntimeRule::Ast(Rule::CardMove(CardMove {
                        owner: Target::Id(owner.to_owned()),
                        card: CardRef::Copy(copy.to_owned()),
                        from: "hand".to_owned(),
                        to: "exhaust".to_owned(),
                        reason: "effect".to_owned(),
                    })),
                    RuntimeRule::Ast(Rule::Effect(Effect {
                        op: "gain_energy".to_owned(),
                        target: EffectTarget::Target(Target::Id(owner.to_owned())),
                        amount,
                        source: None,
                    })),
                ]))
            }
            other => Err(format!("unknown CardEconomy op: {other}")),
        }
    }

    pub fn current_cost(
        state: &State,
        owner: &str,
        copy: &str,
        catalog: &Catalog,
        host: &dyn EvalHost,
    ) -> Result<CardCostResult, String> {
        let card = catalog.card_in_state(state, copy)?;
        if !card.playable {
            return Ok(CardCostResult::Unplayable);
        }
        let bindings = Bindings {
            self_actor: Some(owner.to_owned()),
            target: Some(owner.to_owned()),
            source_card: Some(copy.to_owned()),
            ..Bindings::default()
        };
        let bound = CardCostOps::bind_targets(&card.cost, &bindings)?;
        let ctx = CardCostOps::play_context(state, owner, copy)?;
        let played = CardCostOps::bind_play(&bound, &ctx)?;
        let eff = if state.zones(owner)?.discard.iter().any(|c| c == copy) {
            played
        } else {
            CardCostOps::effective(&played, state, owner, card, Some(copy), host)?
        };
        match eff {
            CardCostSpec::XCost(_) => Ok(CardCostResult::X),
            CardCostSpec::Fixed(q) => Ok(CardCostResult::Fixed(eval_quantity(
                &q,
                state,
                Some(catalog),
                host,
            )?)),
        }
    }
}

/// Queued card lifecycle boundary matching `Spire.FinishCard`.
pub struct FinishCardOps;

impl FinishCardOps {
    pub fn resolve(
        state: State,
        rule: &FinishCard,
        catalog: Option<&Catalog>,
        host: &dyn RuleHost,
    ) -> Result<(State, TraceEvent), String> {
        let owner = resolve_target_id(&rule.owner)?;
        let copy = resolve_card_copy(&rule.card)?;
        let exhaust_dest = match catalog {
            Some(cat) => cat.card_in_state(&state, copy)?.exhaust_destination.clone(),
            None => "exhaust".to_owned(),
        };
        CardPlayOps::finish(
            state,
            owner,
            copy,
            &rule.kind,
            &rule.destination,
            &exhaust_dest,
            rule.force_destination,
            host,
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use crate::powers::tests::MockEnemyHost;
    use crate::powers::M2bHost;
    use crate::types::Actor;
    use std::collections::BTreeMap;

    fn test_state_with_catalog() -> (State, Catalog, BoardGameCatalog) {
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let strike = bg.cards["BGStrike_R"].clone();
        let defend = bg.cards["BGDefend_R"].clone();
        let dazed = bg.cards["BGDazed"].clone();
        let burn = bg.cards["BGBurn"].clone();
        let mut copies = BTreeMap::new();
        copies.insert("s1".to_owned(), strike.key.clone());
        copies.insert("d1".to_owned(), defend.key.clone());
        copies.insert("dz1".to_owned(), dazed.key.clone());
        let catalog = Catalog::new(vec![strike, defend, dazed, burn], copies).unwrap();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 30, 30).unwrap();
        p.energy = 2;
        p.miracles = 1;
        actors.insert("p".to_owned(), p);
        actors.insert(
            "e".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );
        let mut state = State::new(actors, 42).unwrap();
        let mut z = Zones::new();
        z.hand = vec!["s1".to_owned(), "d1".to_owned()];
        z.draw = vec!["dz1".to_owned()];
        state.put_zones("p", z).unwrap();
        (state, catalog, bg)
    }

    #[test]
    fn batch_discard_guard_uses_bound_move_source_and_owner() {
        let (mut state, _, _) = test_state_with_catalog();
        state.zones.get_mut("p").unwrap().discard = vec![
            "concealed_a".to_owned(),
            "concealed_b".to_owned(),
            "fixed_top".to_owned(),
        ];
        let moves = vec![CardMove {
            owner: Target::Id("p".to_owned()),
            card: CardRef::Copy("fixed_top".to_owned()),
            from: "discard".to_owned(),
            to: "exhaust".to_owned(),
            reason: "test".to_owned(),
        }];
        assert!(CardMoveOps::batch_exposes_concealed_discard(&state, &moves).unwrap());
    }

    #[test]
    fn card_cost_pays_energy_first_then_miracles() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let (state, _, _) = test_state_with_catalog();
        let (next, trace) =
            CardCostOps::pay(state, "p", &Quantity::literal("energy", 3), &host).unwrap();
        assert_eq!(next.actor("p").unwrap().energy, 0);
        assert_eq!(next.actor("p").unwrap().miracles, 0);
        assert_eq!(trace.len(), 2);
        assert_eq!(trace[0].op, "spend_energy");
        assert_eq!(trace[1].op, "spend_miracles");
    }

    #[test]
    fn card_play_lifecycle_and_complete_or_wait_continuation() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let (mut state, catalog, _) = test_state_with_catalog();

        let actions = CardPlayOps::legal_actions(&state, &catalog, "p", &host).unwrap();
        assert_eq!(actions.len(), 2);
        let strike_play = Action::play_card("s1", Some("e".to_owned()), None).unwrap();
        assert!(actions.contains(&strike_play));

        let (s1, trace) =
            CardPlayOps::play(state.clone(), &catalog, "p", &strike_play, &host).unwrap();
        assert!(s1.actor("e").unwrap().hp < 20);
        assert!(s1.zones("p").unwrap().discard.contains(&"s1".to_owned()));
        assert_eq!(s1.card_history.len(), 1);
        assert!(trace.iter().any(|t| t.op == "card_cleanup"));

        // Verify complete_or_wait appends FinishCard when reaction_continuations is non-empty
        state
            .reaction_continuations
            .push(crate::types::ReactionContinuation {
                body: RuntimeRule::empty_sequence(),
                combat: true,
                catalog: None,
            });
        let strike = catalog.card_in_state(&state, "s1").unwrap().clone();
        let (s2, wait_tr) =
            CardPlayOps::complete_or_wait(state, "p", "s1", &strike, &host).unwrap();
        assert_eq!(wait_tr.op, "card_waiting");
        assert_eq!(s2.reaction_continuations.len(), 1);
        let RuntimeRule::Ast(Rule::Program(Program::Sequence(seq))) =
            &s2.reaction_continuations[0].body
        else {
            panic!("expected sequence completion");
        };
        assert!(matches!(
            seq.last(),
            Some(Rule::Runtime(inner)) if matches!(inner.as_ref(), RuntimeRule::FinishCard(_))
        ));
    }

    #[test]
    fn preview_returns_requires_chance_for_unknown_draw_card_move_and_autoplay() {
        let enemy_host = MockEnemyHost;
        let host = M2bHost(&enemy_host);
        let (state, catalog, _) = test_state_with_catalog();

        let mv = RuntimeRule::Ast(Rule::CardMove(CardMove {
            owner: Target::Id("p".to_owned()),
            card: CardRef::Copy("dz1".to_owned()),
            from: "draw".to_owned(),
            to: "hand".to_owned(),
            reason: "effect".to_owned(),
        }));
        let prev = crate::program::preview(
            state.clone(),
            &mv,
            RunOptions {
                combat: true,
                catalog: Some(&catalog),
            },
            &host,
        )
        .unwrap();
        assert!(matches!(prev, PreviewResult::RequiresChance { .. }));

        let ap = RuntimeRule::Ast(Rule::Autoplay(Autoplay {
            owner: Target::Id("p".to_owned()),
            from: "draw".to_owned(),
            card: CardRef::Copy("dz1".to_owned()),
            target: None,
            body: None,
            cleanup: "normal".to_owned(),
            on_skip: "leave".to_owned(),
            copies: 0,
        }));
        let prev2 = crate::program::preview(
            state,
            &ap,
            RunOptions {
                combat: true,
                catalog: Some(&catalog),
            },
            &host,
        )
        .unwrap();
        assert!(matches!(prev2, PreviewResult::RequiresChance { .. }));
    }

    #[test]
    fn card_supply_shared_status_and_counts() {
        let (mut state, catalog, bg) = test_state_with_catalog();
        let dazed = &bg.cards["BGDazed"];
        let burn = &bg.cards["BGBurn"];
        let supply = CardSupplyOps::default_shared_status_supply(dazed, burn, 2).unwrap();
        assert_eq!(supply.len(), 10 + 34);
        assert!(supply[10].tags.contains(&"shared_status_supply".to_owned()));

        let mut zones = state.zones("p").unwrap().clone();
        for card in supply.into_iter().skip(10).take(2) {
            zones
                .supply
                .push(catalog.instantiate(&mut state, card).unwrap());
        }
        state.put_zones("p", zones).unwrap();
        let owner = Target::Id("p".to_owned());
        let host = M2bHost(&MockEnemyHost);
        let (state, gained) = CardSupplyOps::resolve(
            state,
            &CardSupply {
                owner: owner.clone(),
                template: Box::new(burn.clone()),
                destination: "draw_top".to_owned(),
                count: Quantity::literal("count", 2),
            },
            Some(&catalog),
            &host,
        )
        .unwrap();
        let zones = state.zones("p").unwrap();
        assert_eq!(
            zones.known_top,
            gained.cards.iter().rev().cloned().collect::<Vec<_>>()
        );
        let (state, _) =
            crate::subsystems::ShuffleOps::resolve(state, &crate::ast::Shuffle { owner }, &host)
                .unwrap();
        let zones = state.zones("p").unwrap();
        assert!(zones.known_top.is_empty());
        assert_eq!(zones.draw.len(), 3);
        assert_eq!(zones.known_draw, gained.cards);
        assert_ne!(zones.known_draw[0], zones.known_draw[1]);
        assert!(zones
            .known_draw_tail()
            .all(|copy| { catalog.card_in_state(&state, copy).unwrap().key == "BGBurn" }));
    }
}
