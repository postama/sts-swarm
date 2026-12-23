//! AST expression, condition, target/card-ref binding, card filter, and enemy selection
//! evaluator matching Elixir `:spire` (`Target`, `CardRef`, `Quantity`, `Condition`,
//! `CardFilter`, `EnemySelection`).

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};

use crate::ast::{CardFilter, CardRef, Condition, EnemySelection, Quantity, QuantityExpr, Target};
use crate::catalog::{Card, Catalog};
use crate::state::State;
use crate::types::{ActorRole, EnemyTrait, Stance};

pub const QUANTITY_UNITS: [&str; 11] = [
    "damage",
    "hp",
    "block",
    "energy",
    "gold",
    "count",
    "strength",
    "weak",
    "vulnerable",
    "poison",
    "die_face",
];

pub const CARD_FLAGS: [&str; 9] = [
    "copyable",
    "replayable",
    "copyable_by_history",
    "recoverable_from_exhaust",
    "purgeable",
    "playable",
    "retain",
    "ethereal",
    "contains_strike",
];

pub const CARD_KINDS: [&str; 5] = ["attack", "skill", "power", "status", "curse"];

pub const CARD_RARITIES: [&str; 6] = ["basic", "common", "uncommon", "rare", "special", "curse"];

pub const CARD_TAGS: [&str; 6] = [
    "starter_strike",
    "claw_2",
    "starter_defend",
    "board_game_status",
    "shared_status_supply",
    "shiv",
];

pub const PUBLIC_CARD_ZONES: [&str; 6] =
    ["hand", "discard", "exhaust", "playing", "powers", "scry"];

/// Immutable card trait summary (`Spire.CardFilter.traits/1`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardTraits {
    pub kind: String,
    pub tags: Vec<String>,
    pub copyable: bool,
    pub replayable: bool,
    pub copyable_by_history: bool,
    pub recoverable_from_exhaust: bool,
    pub purgeable: bool,
    pub playable: bool,
    pub retain: bool,
    pub ethereal: bool,
    pub contains_strike: bool,
}

impl CardTraits {
    pub fn from_card(card: &Card) -> Self {
        let mut tags = card.tags.clone();
        tags.sort();
        tags.dedup();
        Self {
            kind: card.kind.clone(),
            tags,
            copyable: card.copyable,
            replayable: card.replayable,
            copyable_by_history: card.copyable_by_history,
            recoverable_from_exhaust: card.recoverable_from_exhaust,
            purgeable: card.purgeable,
            playable: card.playable,
            retain: card.retain,
            ethereal: card.ethereal,
            contains_strike: card.contains_strike,
        }
    }

    pub fn validate(&self) -> Result<(), String> {
        if !CARD_KINDS.contains(&self.kind.as_str()) {
            return Err(format!("invalid card kind in traits: {}", self.kind));
        }
        let mut sorted = self.tags.clone();
        sorted.sort();
        sorted.dedup();
        if sorted != self.tags || !self.tags.iter().all(|t| CARD_TAGS.contains(&t.as_str())) {
            return Err("invalid card tags in traits".to_owned());
        }
        Ok(())
    }

    pub fn flag(&self, name: &str) -> Result<bool, String> {
        match name {
            "copyable" => Ok(self.copyable),
            "replayable" => Ok(self.replayable),
            "copyable_by_history" => Ok(self.copyable_by_history),
            "recoverable_from_exhaust" => Ok(self.recoverable_from_exhaust),
            "purgeable" => Ok(self.purgeable),
            "playable" => Ok(self.playable),
            "retain" => Ok(self.retain),
            "ethereal" => Ok(self.ethereal),
            "contains_strike" => Ok(self.contains_strike),
            other => Err(format!("unknown CardFilter flag: {other}")),
        }
    }
}

/// Cross-milestone host trait decoupling `eval.rs` (M1) from `powers.rs` (M2b) and `enemies.rs` (M3).
pub trait EvalHost {
    fn card_block_bonus(&self, state: &State, owner: &str) -> Result<i64, String>;

    fn card_bonus(
        &self,
        state: &State,
        owner: &str,
        traits: &CardTraits,
        unit: &str,
        fixed_zero: bool,
    ) -> Result<i64, String>;

    fn history_match(
        &self,
        state: &State,
        catalog: Option<&Catalog>,
        owner: &str,
        cost: i64,
        current_card: Option<&str>,
    ) -> Result<bool, String>;

    fn intended_hits(&self, state: &State, enemy: &str) -> Result<i64, String>;

    fn attacking_enemy_count(&self, state: &State) -> Result<i64, String>;
}

/// Trivial `EvalHost` implementation returning zero/false for standalone M1 usage and unit tests.
#[derive(Debug, Clone, Copy, Default)]
pub struct NoopEvalHost;

impl EvalHost for NoopEvalHost {
    fn card_block_bonus(&self, _state: &State, _owner: &str) -> Result<i64, String> {
        Ok(0)
    }

    fn card_bonus(
        &self,
        _state: &State,
        _owner: &str,
        _traits: &CardTraits,
        _unit: &str,
        _fixed_zero: bool,
    ) -> Result<i64, String> {
        Ok(0)
    }

    fn history_match(
        &self,
        _state: &State,
        _catalog: Option<&Catalog>,
        _owner: &str,
        _cost: i64,
        _current_card: Option<&str>,
    ) -> Result<bool, String> {
        Ok(false)
    }

    fn intended_hits(&self, _state: &State, _enemy: &str) -> Result<i64, String> {
        Ok(0)
    }

    fn attacking_enemy_count(&self, _state: &State) -> Result<i64, String> {
        Ok(0)
    }
}

/// Relative target and card-reference bindings (`Spire.Target`, `Spire.CardRef`).
#[derive(Debug, Clone, Default)]
pub struct Bindings {
    pub self_actor: Option<String>,
    pub target: Option<String>,
    pub chosen_enemy: Option<Target>,
    pub chosen_player: Option<Target>,
    pub all_players: Option<String>,
    pub row_player: Option<String>,
    pub source_player: Option<String>,
    /// `None` = key absent; `Some(None)` = event has no actor; `Some(Some(id))` = concrete ID.
    pub event_actor: Option<Option<String>>,
    /// `None` = key absent; `Some(None)` = event has no target; `Some(Some(id))` = concrete ID.
    pub event_target: Option<Option<String>>,
    pub source_card: Option<String>,
    pub chosen_card: Option<CardRef>,
    pub drawn_card: Option<CardRef>,
}

impl Bindings {
    pub fn with_self(owner: impl Into<String>) -> Self {
        Self {
            self_actor: Some(owner.into()),
            ..Self::default()
        }
    }
}

#[derive(Debug, Clone)]
pub struct CardBonusContext {
    pub owner: String,
    pub traits: CardTraits,
    pub fixed_zero: bool,
}

/// Play/power/snapshot context (`Quantity.bind_play`, `Condition.bind_play`).
#[derive(Debug, Clone, Default)]
pub struct PlayContext {
    pub x_energy: Option<i64>,
    pub retained_last_turn: Option<i64>,
    pub manual_play: Option<i64>,
    pub power_stacks: Option<i64>,
    pub selection_count: Option<i64>,
    pub saved_quantity: Option<Quantity>,
    pub card_bonus_context: Option<CardBonusContext>,
    pub defer_card_context: bool,
}

pub fn valid_target(target: &Target) -> bool {
    match target {
        Target::Id(id) => !id.is_empty(),
        Target::Binding(name) => matches!(
            name.as_str(),
            "self"
                | "target"
                | "chosen_enemy"
                | "chosen_player"
                | "all_players"
                | "row_player"
                | "source_player"
        ),
        Target::Event(name) => matches!(name.as_str(), "actor" | "target"),
    }
}

pub fn valid_card_ref(card: &CardRef) -> bool {
    match card {
        CardRef::Copy(c) => !c.is_empty(),
        CardRef::Binding(name) => matches!(name.as_str(), "source" | "chosen" | "drawn"),
    }
}

pub fn bind_target(target: &Target, bindings: &Bindings) -> Result<Target, String> {
    match target {
        Target::Id(id) => Ok(Target::Id(id.clone())),
        Target::Event(name) => {
            let slot = match name.as_str() {
                "actor" => &bindings.event_actor,
                "target" => &bindings.event_target,
                other => return Err(format!("unknown event target binding: {other}")),
            };
            match slot {
                None => Ok(Target::Event(name.clone())),
                Some(Some(id)) => Ok(Target::Id(id.clone())),
                Some(None) => Err(format!("the triggering event has no {name} actor")),
            }
        }
        Target::Binding(name) => match name.as_str() {
            "self" => bindings
                .self_actor
                .as_ref()
                .map(|id| Target::Id(id.clone()))
                .ok_or_else(|| "missing self actor binding".to_owned()),
            "target" => bindings
                .target
                .as_ref()
                .map(|id| Target::Id(id.clone()))
                .ok_or_else(|| "missing target actor binding".to_owned()),
            "all_players" => bindings
                .all_players
                .as_ref()
                .map(|id| Target::Id(id.clone()))
                .ok_or_else(|| "missing all_players binding".to_owned()),
            "row_player" => bindings
                .row_player
                .as_ref()
                .map(|id| Target::Id(id.clone()))
                .ok_or_else(|| "missing row_player binding".to_owned()),
            "source_player" => bindings
                .source_player
                .as_ref()
                .map(|id| Target::Id(id.clone()))
                .ok_or_else(|| "missing source_player binding".to_owned()),
            "chosen_enemy" => match &bindings.chosen_enemy {
                Some(Target::Id(id)) => Ok(Target::Id(id.clone())),
                Some(Target::Binding(same)) if same == "chosen_enemy" => {
                    Ok(Target::Binding("chosen_enemy".to_owned()))
                }
                _ => Err("actor binding chosen_enemy must resolve to an instance ID".to_owned()),
            },
            "chosen_player" => match &bindings.chosen_player {
                Some(Target::Id(id)) => Ok(Target::Id(id.clone())),
                Some(Target::Binding(same)) if same == "chosen_player" => {
                    Ok(Target::Binding("chosen_player".to_owned()))
                }
                _ => Err("actor binding chosen_player must resolve to an instance ID".to_owned()),
            },
            other => Err(format!("unknown target binding: {other}")),
        },
    }
}

pub fn bind_card_ref(card: &CardRef, bindings: &Bindings) -> Result<CardRef, String> {
    match card {
        CardRef::Copy(copy) => Ok(CardRef::Copy(copy.clone())),
        CardRef::Binding(name) => match name.as_str() {
            "source" => bindings
                .source_card
                .as_ref()
                .map(|c| CardRef::Copy(c.clone()))
                .ok_or_else(|| "card binding source must resolve to a physical-copy ID".to_owned()),
            "chosen" => match &bindings.chosen_card {
                Some(CardRef::Copy(c)) => Ok(CardRef::Copy(c.clone())),
                Some(CardRef::Binding(same)) if same == "chosen" => {
                    Ok(CardRef::Binding("chosen".to_owned()))
                }
                _ => Err("card binding chosen must resolve to a physical-copy ID".to_owned()),
            },
            "drawn" => match &bindings.drawn_card {
                Some(CardRef::Copy(c)) => Ok(CardRef::Copy(c.clone())),
                Some(CardRef::Binding(same)) if same == "drawn" => {
                    Ok(CardRef::Binding("drawn".to_owned()))
                }
                _ => Err("card binding drawn must resolve to a physical-copy ID".to_owned()),
            },
            other => Err(format!("unknown card binding: {other}")),
        },
    }
}

pub fn resolve_target_id(target: &Target) -> Result<&str, String> {
    match target {
        Target::Id(id) => Ok(id.as_str()),
        other => Err(format!(
            "target must be bound to concrete actor ID, got {other:?}"
        )),
    }
}

pub fn resolve_card_copy(card: &CardRef) -> Result<&str, String> {
    match card {
        CardRef::Copy(copy) => Ok(copy.as_str()),
        other => Err(format!(
            "card reference must be bound to copy ID, got {other:?}"
        )),
    }
}

pub fn bind_enemy_selection_targets(
    sel: &EnemySelection,
    bindings: &Bindings,
) -> Result<EnemySelection, String> {
    let anchor = match &sel.anchor {
        Some(t) => Some(bind_target(t, bindings)?),
        None => None,
    };
    Ok(EnemySelection {
        struct_tag: sel.struct_tag,
        scope: sel.scope.clone(),
        anchor,
        trait_name: sel.trait_name.clone(),
    })
}

pub fn bind_quantity_targets(q: &Quantity, bindings: &Bindings) -> Result<Quantity, String> {
    let expr = match &q.expression {
        QuantityExpr::Literal(v) => QuantityExpr::Literal(*v),
        QuantityExpr::Resource(t, r) => {
            QuantityExpr::Resource(bind_target(t, bindings)?, r.clone())
        }
        QuantityExpr::As(inner) => {
            QuantityExpr::As(Box::new(bind_quantity_targets(inner, bindings)?))
        }
        QuantityExpr::Add(l, r) => QuantityExpr::Add(
            Box::new(bind_quantity_targets(l, bindings)?),
            Box::new(bind_quantity_targets(r, bindings)?),
        ),
        QuantityExpr::Subtract(l, r) => QuantityExpr::Subtract(
            Box::new(bind_quantity_targets(l, bindings)?),
            Box::new(bind_quantity_targets(r, bindings)?),
        ),
        QuantityExpr::Multiply(l, r) => QuantityExpr::Multiply(
            Box::new(bind_quantity_targets(l, bindings)?),
            Box::new(bind_quantity_targets(r, bindings)?),
        ),
        QuantityExpr::Scale(inner, f) => {
            QuantityExpr::Scale(Box::new(bind_quantity_targets(inner, bindings)?), *f)
        }
        QuantityExpr::Conditional(c, y, n) => QuantityExpr::Conditional(
            Box::new(bind_condition_targets(c, bindings)?),
            Box::new(bind_quantity_targets(y, bindings)?),
            Box::new(bind_quantity_targets(n, bindings)?),
        ),
        QuantityExpr::EventAmount => QuantityExpr::EventAmount,
        QuantityExpr::Saved => QuantityExpr::Saved,
        QuantityExpr::SelectionCount => QuantityExpr::SelectionCount,
        QuantityExpr::TurnStat(t, f) => {
            QuantityExpr::TurnStat(bind_target(t, bindings)?, f.clone())
        }
        QuantityExpr::CombatStat(t, f) => {
            QuantityExpr::CombatStat(bind_target(t, bindings)?, f.clone())
        }
        QuantityExpr::Shared(s) => QuantityExpr::Shared(s.clone()),
        QuantityExpr::IntendedHits(t) => QuantityExpr::IntendedHits(bind_target(t, bindings)?),
        QuantityExpr::LivingSummons(t) => QuantityExpr::LivingSummons(bind_target(t, bindings)?),
        QuantityExpr::PlayedCard(s) => QuantityExpr::PlayedCard(s.clone()),
        QuantityExpr::Power(s) => QuantityExpr::Power(s.clone()),
        QuantityExpr::CardBonus(t, traits, fixed_zero) => {
            QuantityExpr::CardBonus(bind_target(t, bindings)?, traits.clone(), *fixed_zero)
        }
        QuantityExpr::CardCount(t, z, f) => {
            QuantityExpr::CardCount(bind_target(t, bindings)?, z.clone(), f.clone())
        }
    };
    Ok(Quantity {
        struct_tag: q.struct_tag,
        unit: q.unit.clone(),
        expression: expr,
    })
}

pub fn bind_quantity_event(q: &Quantity, amount: &Quantity) -> Result<Quantity, String> {
    let expr = match &q.expression {
        QuantityExpr::EventAmount => {
            if q.unit != amount.unit {
                return Err("event_amount unit mismatch".to_owned());
            }
            return Ok(amount.clone());
        }
        QuantityExpr::As(inner) => QuantityExpr::As(Box::new(bind_quantity_event(inner, amount)?)),
        QuantityExpr::Conditional(c, y, n) => QuantityExpr::Conditional(
            Box::new(bind_condition_event(c, amount)?),
            Box::new(bind_quantity_event(y, amount)?),
            Box::new(bind_quantity_event(n, amount)?),
        ),
        QuantityExpr::Add(l, r) => QuantityExpr::Add(
            Box::new(bind_quantity_event(l, amount)?),
            Box::new(bind_quantity_event(r, amount)?),
        ),
        QuantityExpr::Subtract(l, r) => QuantityExpr::Subtract(
            Box::new(bind_quantity_event(l, amount)?),
            Box::new(bind_quantity_event(r, amount)?),
        ),
        QuantityExpr::Multiply(l, r) => QuantityExpr::Multiply(
            Box::new(bind_quantity_event(l, amount)?),
            Box::new(bind_quantity_event(r, amount)?),
        ),
        QuantityExpr::Scale(inner, f) => {
            QuantityExpr::Scale(Box::new(bind_quantity_event(inner, amount)?), *f)
        }
        other => other.clone(),
    };
    Ok(Quantity {
        struct_tag: q.struct_tag,
        unit: q.unit.clone(),
        expression: expr,
    })
}

pub fn bind_quantity_play(q: &Quantity, ctx: &PlayContext) -> Result<Quantity, String> {
    match &q.expression {
        QuantityExpr::Resource(owner, res) if res == "card_block_bonus" => {
            if let Some(bonus_ctx) = &ctx.card_bonus_context {
                if matches!(owner, Target::Id(id) if id == &bonus_ctx.owner)
                    && !ctx.defer_card_context
                {
                    let traits_val = serde_json::to_value(&bonus_ctx.traits)
                        .map_err(|e| format!("failed to serialize CardTraits: {e}"))?;
                    return Ok(Quantity {
                        struct_tag: q.struct_tag,
                        unit: "block".to_owned(),
                        expression: QuantityExpr::CardBonus(
                            owner.clone(),
                            traits_val,
                            bonus_ctx.fixed_zero,
                        ),
                    });
                }
            }
            Ok(q.clone())
        }
        QuantityExpr::SelectionCount => {
            if let Some(count) = ctx.selection_count {
                Ok(Quantity::literal("count", count))
            } else {
                Ok(q.clone())
            }
        }
        QuantityExpr::Saved => {
            if let Some(saved) = &ctx.saved_quantity {
                if saved.unit != q.unit {
                    return Err("snapshot quantity unit mismatch".to_owned());
                }
                Ok(saved.clone())
            } else {
                Ok(q.clone())
            }
        }
        QuantityExpr::Power(res) if res == "stacks" => {
            let stacks = ctx
                .power_stacks
                .ok_or_else(|| "missing power_stacks in PlayContext".to_owned())?;
            Ok(Quantity::literal("count", stacks))
        }
        QuantityExpr::PlayedCard(res) => {
            if ctx.defer_card_context {
                Ok(q.clone())
            } else {
                let val = match res.as_str() {
                    "x_energy" => ctx.x_energy,
                    "retained_last_turn" => ctx.retained_last_turn,
                    "manual_play" => ctx.manual_play,
                    other => return Err(format!("unknown played_card resource: {other}")),
                }
                .ok_or_else(|| format!("missing {res} in PlayContext"))?;
                Ok(Quantity::literal(&q.unit, val))
            }
        }
        QuantityExpr::Conditional(c, y, n) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::Conditional(
                Box::new(bind_condition_play(c, ctx)?),
                Box::new(bind_quantity_play(y, ctx)?),
                Box::new(bind_quantity_play(n, ctx)?),
            ),
        }),
        QuantityExpr::As(inner) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::As(Box::new(bind_quantity_play(inner, ctx)?)),
        }),
        QuantityExpr::Add(l, r) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::Add(
                Box::new(bind_quantity_play(l, ctx)?),
                Box::new(bind_quantity_play(r, ctx)?),
            ),
        }),
        QuantityExpr::Subtract(l, r) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::Subtract(
                Box::new(bind_quantity_play(l, ctx)?),
                Box::new(bind_quantity_play(r, ctx)?),
            ),
        }),
        QuantityExpr::Multiply(l, r) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::Multiply(
                Box::new(bind_quantity_play(l, ctx)?),
                Box::new(bind_quantity_play(r, ctx)?),
            ),
        }),
        QuantityExpr::Scale(inner, factor) => Ok(Quantity {
            struct_tag: q.struct_tag,
            unit: q.unit.clone(),
            expression: QuantityExpr::Scale(Box::new(bind_quantity_play(inner, ctx)?), *factor),
        }),
        _ => Ok(q.clone()),
    }
}

pub fn bind_condition_targets(cond: &Condition, bindings: &Bindings) -> Result<Condition, String> {
    match cond {
        Condition::All(list) => Ok(Condition::All(
            list.iter()
                .map(|c| bind_condition_targets(c, bindings))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Any(list) => Ok(Condition::Any(
            list.iter()
                .map(|c| bind_condition_targets(c, bindings))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Not(c) => Ok(Condition::Not(Box::new(bind_condition_targets(
            c, bindings,
        )?))),
        Condition::Eq(l, r) => Ok(Condition::Eq(
            bind_quantity_targets(l, bindings)?,
            bind_quantity_targets(r, bindings)?,
        )),
        Condition::Lt(l, r) => Ok(Condition::Lt(
            bind_quantity_targets(l, bindings)?,
            bind_quantity_targets(r, bindings)?,
        )),
        Condition::Lte(l, r) => Ok(Condition::Lte(
            bind_quantity_targets(l, bindings)?,
            bind_quantity_targets(r, bindings)?,
        )),
        Condition::Gt(l, r) => Ok(Condition::Gt(
            bind_quantity_targets(l, bindings)?,
            bind_quantity_targets(r, bindings)?,
        )),
        Condition::Gte(l, r) => Ok(Condition::Gte(
            bind_quantity_targets(l, bindings)?,
            bind_quantity_targets(r, bindings)?,
        )),
        Condition::DieRolled => Ok(Condition::DieRolled),
        Condition::DefeatedAlly(sel) => Ok(Condition::DefeatedAlly(bind_enemy_selection_targets(
            sel, bindings,
        )?)),
        Condition::HistoryMatch(owner, cost, card) => Ok(Condition::HistoryMatch(
            bind_target(owner, bindings)?,
            bind_quantity_targets(cost, bindings)?,
            match card {
                Some(c) => Some(bind_card_ref(c, bindings)?),
                None => None,
            },
        )),
        Condition::StanceIs(owner, stance) => Ok(Condition::StanceIs(
            bind_target(owner, bindings)?,
            stance.clone(),
        )),
        Condition::CardIn(owner, card, zone) => Ok(Condition::CardIn(
            bind_target(owner, bindings)?,
            bind_card_ref(card, bindings)?,
            zone.clone(),
        )),
        Condition::CardRetentionGranted(owner, card) => Ok(Condition::CardRetentionGranted(
            bind_target(owner, bindings)?,
            bind_card_ref(card, bindings)?,
        )),
    }
}

pub fn bind_condition_event(cond: &Condition, amount: &Quantity) -> Result<Condition, String> {
    match cond {
        Condition::All(list) => Ok(Condition::All(
            list.iter()
                .map(|c| bind_condition_event(c, amount))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Any(list) => Ok(Condition::Any(
            list.iter()
                .map(|c| bind_condition_event(c, amount))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Not(c) => Ok(Condition::Not(Box::new(bind_condition_event(c, amount)?))),
        Condition::Eq(l, r) => Ok(Condition::Eq(
            bind_quantity_event(l, amount)?,
            bind_quantity_event(r, amount)?,
        )),
        Condition::Lt(l, r) => Ok(Condition::Lt(
            bind_quantity_event(l, amount)?,
            bind_quantity_event(r, amount)?,
        )),
        Condition::Lte(l, r) => Ok(Condition::Lte(
            bind_quantity_event(l, amount)?,
            bind_quantity_event(r, amount)?,
        )),
        Condition::Gt(l, r) => Ok(Condition::Gt(
            bind_quantity_event(l, amount)?,
            bind_quantity_event(r, amount)?,
        )),
        Condition::Gte(l, r) => Ok(Condition::Gte(
            bind_quantity_event(l, amount)?,
            bind_quantity_event(r, amount)?,
        )),
        Condition::HistoryMatch(owner, cost, card) => Ok(Condition::HistoryMatch(
            owner.clone(),
            bind_quantity_event(cost, amount)?,
            card.clone(),
        )),
        other => Ok(other.clone()),
    }
}

pub fn bind_condition_play(cond: &Condition, ctx: &PlayContext) -> Result<Condition, String> {
    match cond {
        Condition::All(list) => Ok(Condition::All(
            list.iter()
                .map(|c| bind_condition_play(c, ctx))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Any(list) => Ok(Condition::Any(
            list.iter()
                .map(|c| bind_condition_play(c, ctx))
                .collect::<Result<_, _>>()?,
        )),
        Condition::Not(c) => Ok(Condition::Not(Box::new(bind_condition_play(c, ctx)?))),
        Condition::Eq(l, r) => Ok(Condition::Eq(
            bind_quantity_play(l, ctx)?,
            bind_quantity_play(r, ctx)?,
        )),
        Condition::Lt(l, r) => Ok(Condition::Lt(
            bind_quantity_play(l, ctx)?,
            bind_quantity_play(r, ctx)?,
        )),
        Condition::Lte(l, r) => Ok(Condition::Lte(
            bind_quantity_play(l, ctx)?,
            bind_quantity_play(r, ctx)?,
        )),
        Condition::Gt(l, r) => Ok(Condition::Gt(
            bind_quantity_play(l, ctx)?,
            bind_quantity_play(r, ctx)?,
        )),
        Condition::Gte(l, r) => Ok(Condition::Gte(
            bind_quantity_play(l, ctx)?,
            bind_quantity_play(r, ctx)?,
        )),
        Condition::HistoryMatch(owner, cost, card) => Ok(Condition::HistoryMatch(
            owner.clone(),
            bind_quantity_play(cost, ctx)?,
            card.clone(),
        )),
        other => Ok(other.clone()),
    }
}

/// Evaluates `Spire.Quantity` against `State`, optional `Catalog`, and `EvalHost`.
pub fn eval_quantity(
    q: &Quantity,
    state: &State,
    catalog: Option<&Catalog>,
    host: &dyn EvalHost,
) -> Result<i64, String> {
    match &q.expression {
        QuantityExpr::Literal(v) => Ok(*v),
        QuantityExpr::Saved => Err("saved quantity requires an enclosing snapshot".to_owned()),
        QuantityExpr::SelectionCount => {
            Err("selection count requires an enclosing card choice".to_owned())
        }
        QuantityExpr::EventAmount => Err("event_amount must be bound before evaluation".to_owned()),
        QuantityExpr::PlayedCard(_) => {
            Err("played_card must be bound before evaluation".to_owned())
        }
        QuantityExpr::Power(_) => Err("power must be bound before evaluation".to_owned()),
        QuantityExpr::Conditional(cond, yes, no) => {
            if eval_condition(cond, state, catalog, host)? {
                eval_quantity(yes, state, catalog, host)
            } else {
                eval_quantity(no, state, catalog, host)
            }
        }
        QuantityExpr::TurnStat(target, field) => {
            let id = resolve_target_id(target)?;
            let _ = state.actor(id)?;
            let stats = state.turn_stats.get(id).cloned().unwrap_or_default();
            stats.field(field)
        }
        QuantityExpr::CombatStat(target, field) => {
            let id = resolve_target_id(target)?;
            let _ = state.actor(id)?;
            let stats = state.combat_stats.get(id).cloned().unwrap_or_default();
            stats.field(field)
        }
        QuantityExpr::Shared(name) => match name.as_str() {
            "die_face" => match state.die.face {
                Some(face) if (1..=6).contains(&face) => Ok(face),
                _ => Err("shared die_face requires a rolled die".to_owned()),
            },
            "living_enemy_count" => Ok(state
                .actors
                .values()
                .filter(|a| a.role == ActorRole::Enemy && a.hp > 0)
                .count() as i64),
            "attacking_enemy_count" => host.attacking_enemy_count(state),
            "player_count" => Ok(state
                .actors
                .values()
                .filter(|a| a.role == ActorRole::Player)
                .count() as i64),
            "max_player_powers" => {
                let mut most = 0usize;
                for (id, actor) in &state.actors {
                    if actor.role == ActorRole::Player {
                        let count = state.zones.get(id).map_or(0, |z| z.powers.len());
                        most = most.max(count);
                    }
                }
                Ok(most as i64)
            }
            other => Err(format!("unknown shared resource: {other}")),
        },
        QuantityExpr::IntendedHits(enemy) => {
            let id = resolve_target_id(enemy)?;
            host.intended_hits(state, id)
        }
        QuantityExpr::LivingSummons(enemy) => {
            let id = resolve_target_id(enemy)?;
            let count = state
                .summons
                .iter()
                .filter(|(summon_id, entry)| {
                    entry.owner == id && state.actor(summon_id).is_ok_and(|actor| actor.hp > 0)
                })
                .count();
            Ok(count as i64)
        }
        QuantityExpr::CardBonus(owner, traits_val, fixed_zero) => {
            let id = resolve_target_id(owner)?;
            let traits: CardTraits = serde_json::from_value(traits_val.clone())
                .map_err(|e| format!("invalid CardBonus traits: {e}"))?;
            traits.validate()?;
            host.card_bonus(state, id, &traits, &q.unit, *fixed_zero)
        }
        QuantityExpr::CardCount(owner, zone, filter) => {
            let id = resolve_target_id(owner)?;
            if !PUBLIC_CARD_ZONES.contains(&zone.as_str()) {
                return Err(format!("card_count requires a public zone, got {zone}"));
            }
            let empty_filter = matches!(filter.as_ref(), CardFilter::All(v) if v.is_empty());
            if !empty_filter && catalog.is_none() {
                return Err("filtered card counts require catalog context".to_owned());
            }
            let copies = state.zones(id)?.zone(zone)?;
            let mut count = 0i64;
            for copy in copies {
                if empty_filter {
                    count += 1;
                } else {
                    let cat = catalog.expect("checked above");
                    let card = cat.card_in_state(state, copy)?;
                    if eval_card_filter(filter, card)? {
                        count += 1;
                    }
                }
            }
            Ok(count)
        }
        QuantityExpr::Resource(target, resource) => {
            let id = resolve_target_id(target)?;
            match resource.as_str() {
                "hand_count" => Ok(state.zones(id)?.hand.len() as i64),
                "power_count" => Ok(state.zones(id)?.powers.len() as i64),
                "draw_count" => Ok(state.zones(id)?.draw.len() as i64),
                "discard_count" => Ok(state.zones(id)?.discard.len() as i64),
                "exhaust_count" => Ok(state.zones(id)?.exhaust.len() as i64),
                "card_block_bonus" => host.card_block_bonus(state, id),
                "shivs" => {
                    if state.actor(id)?.role != ActorRole::Player {
                        return Err("only players hold Shivs".to_owned());
                    }
                    state
                        .shivs
                        .get(id)
                        .copied()
                        .ok_or_else(|| format!("missing shivs entry for {id}"))
                }
                "poison" => {
                    if state.actor(id)?.role != ActorRole::Enemy {
                        return Err("only enemies hold Poison".to_owned());
                    }
                    Ok(state.poison.get(id).copied().unwrap_or(0))
                }
                "orb_count" => Ok(state.actor(id)?.orbs.len() as i64),
                "orb_type_count" => {
                    let set: BTreeSet<_> = state.actor(id)?.orbs.iter().copied().collect();
                    Ok(set.len() as i64)
                }
                "dark_count" => Ok(state
                    .actor(id)?
                    .orbs
                    .iter()
                    .filter(|o| **o == crate::types::OrbType::Dark)
                    .count() as i64),
                "frost_count" => Ok(state
                    .actor(id)?
                    .orbs
                    .iter()
                    .filter(|o| **o == crate::types::OrbType::Frost)
                    .count() as i64),
                "lightning_count" => Ok(state
                    .actor(id)?
                    .orbs
                    .iter()
                    .filter(|o| **o == crate::types::OrbType::Lightning)
                    .count() as i64),
                "hp" => Ok(state.actor(id)?.hp),
                "max_hp" => Ok(state.actor(id)?.max_hp),
                "hp_lost_this_turn" => Ok(state.actor(id)?.hp_lost_this_turn),
                "block" => Ok(state.actor(id)?.block),
                "energy" => Ok(state.actor(id)?.energy),
                "gold" => Ok(state.actor(id)?.gold),
                "strength" => Ok(state.actor(id)?.strength),
                "weak" => Ok(state.actor(id)?.weak),
                "vulnerable" => Ok(state.actor(id)?.vulnerable),
                "miracles" => Ok(state.actor(id)?.miracles),
                other => Err(format!("unknown actor resource: {other}")),
            }
        }
        QuantityExpr::As(inner) => eval_quantity(inner, state, catalog, host),
        QuantityExpr::Add(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? + eval_quantity(r, state, catalog, host)?)
        }
        QuantityExpr::Subtract(l, r) => {
            let diff =
                eval_quantity(l, state, catalog, host)? - eval_quantity(r, state, catalog, host)?;
            Ok(diff.max(0))
        }
        QuantityExpr::Multiply(q, count) => {
            Ok(eval_quantity(q, state, catalog, host)?
                * eval_quantity(count, state, catalog, host)?)
        }
        QuantityExpr::Scale(inner, factor) => {
            Ok(eval_quantity(inner, state, catalog, host)? * factor)
        }
    }
}

/// Evaluates `Spire.Condition` against `State`, optional `Catalog`, and `EvalHost`.
pub fn eval_condition(
    cond: &Condition,
    state: &State,
    catalog: Option<&Catalog>,
    host: &dyn EvalHost,
) -> Result<bool, String> {
    match cond {
        Condition::All(list) => {
            for c in list {
                if !eval_condition(c, state, catalog, host)? {
                    return Ok(false);
                }
            }
            Ok(true)
        }
        Condition::Any(list) => {
            for c in list {
                if eval_condition(c, state, catalog, host)? {
                    return Ok(true);
                }
            }
            Ok(false)
        }
        Condition::Not(c) => Ok(!eval_condition(c, state, catalog, host)?),
        Condition::Eq(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? == eval_quantity(r, state, catalog, host)?)
        }
        Condition::Lt(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? < eval_quantity(r, state, catalog, host)?)
        }
        Condition::Lte(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? <= eval_quantity(r, state, catalog, host)?)
        }
        Condition::Gt(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? > eval_quantity(r, state, catalog, host)?)
        }
        Condition::Gte(l, r) => {
            Ok(eval_quantity(l, state, catalog, host)? >= eval_quantity(r, state, catalog, host)?)
        }
        Condition::DieRolled => Ok(state.die.face.is_some_and(|face| (1..=6).contains(&face))),
        Condition::DefeatedAlly(sel) => defeated_ally(state, sel),
        Condition::HistoryMatch(owner, cost, card) => {
            let owner_id = resolve_target_id(owner)?;
            let cost_val = eval_quantity(cost, state, catalog, host)?;
            let card_id = match card {
                Some(c) => Some(resolve_card_copy(c)?),
                None => None,
            };
            host.history_match(state, catalog, owner_id, cost_val, card_id)
        }
        Condition::StanceIs(owner, stance) => {
            let owner_id = resolve_target_id(owner)?;
            let expected = match stance.as_str() {
                "neutral" => Stance::Neutral,
                "calm" => Stance::Calm,
                "wrath" => Stance::Wrath,
                other => return Err(format!("unknown stance: {other}")),
            };
            Ok(state.stance(owner_id)? == expected)
        }
        Condition::CardIn(owner, card, zone) => {
            let owner_id = resolve_target_id(owner)?;
            let card_id = resolve_card_copy(card)?;
            if !PUBLIC_CARD_ZONES.contains(&zone.as_str()) {
                return Err(format!("card_in requires a public zone, got {zone}"));
            }
            Ok(state
                .zones(owner_id)?
                .zone(zone)?
                .iter()
                .any(|c| c == card_id))
        }
        Condition::CardRetentionGranted(owner, card) => {
            let owner_id = resolve_target_id(owner)?;
            let card_id = resolve_card_copy(card)?;
            Ok(state
                .zones(owner_id)?
                .retain_grants
                .iter()
                .any(|c| c == card_id))
        }
    }
}

/// Evaluates `Spire.CardFilter` against a `Card` definition.
pub fn eval_card_filter(filter: &CardFilter, card: &Card) -> Result<bool, String> {
    let traits = CardTraits::from_card(card);
    match filter {
        CardFilter::Flag(name, expected) => Ok(traits.flag(name)? == *expected),
        CardFilter::Kind(kind) => {
            if !CARD_KINDS.contains(&kind.as_str()) {
                return Err(format!("unknown CardFilter kind: {kind}"));
            }
            Ok(card.kind == *kind)
        }
        CardFilter::Rarity(rarity) => {
            if !CARD_RARITIES.contains(&rarity.as_str()) {
                return Err(format!("unknown CardFilter rarity: {rarity}"));
            }
            Ok(card.rarity.as_deref() == Some(rarity.as_str()))
        }
        CardFilter::Tag(tag) => {
            if !CARD_TAGS.contains(&tag.as_str()) {
                return Err(format!("unknown CardFilter tag: {tag}"));
            }
            Ok(card.tags.iter().any(|t| t == tag))
        }
        CardFilter::All(filters) => {
            for f in filters {
                if !eval_card_filter(f, card)? {
                    return Ok(false);
                }
            }
            Ok(true)
        }
        CardFilter::Any(filters) => {
            for f in filters {
                if eval_card_filter(f, card)? {
                    return Ok(true);
                }
            }
            Ok(false)
        }
        CardFilter::Not(inner) => Ok(!eval_card_filter(inner, card)?),
    }
}

/// Evaluates `Spire.CardFilter` against `CardTraits` (for `CardBonus` evaluation where `rarity` is absent).
pub fn eval_card_filter_traits(filter: &CardFilter, traits: &CardTraits) -> Result<bool, String> {
    match filter {
        CardFilter::Flag(name, expected) => Ok(traits.flag(name)? == *expected),
        CardFilter::Kind(kind) => {
            if !CARD_KINDS.contains(&kind.as_str()) {
                return Err(format!("unknown CardFilter kind: {kind}"));
            }
            Ok(traits.kind == *kind)
        }
        CardFilter::Rarity(rarity) => {
            if !CARD_RARITIES.contains(&rarity.as_str()) {
                return Err(format!("unknown CardFilter rarity: {rarity}"));
            }
            Ok(false)
        }
        CardFilter::Tag(tag) => {
            if !CARD_TAGS.contains(&tag.as_str()) {
                return Err(format!("unknown CardFilter tag: {tag}"));
            }
            Ok(traits.tags.iter().any(|t| t == tag))
        }
        CardFilter::All(filters) => {
            for f in filters {
                if !eval_card_filter_traits(f, traits)? {
                    return Ok(false);
                }
            }
            Ok(true)
        }
        CardFilter::Any(filters) => {
            for f in filters {
                if eval_card_filter_traits(f, traits)? {
                    return Ok(true);
                }
            }
            Ok(false)
        }
        CardFilter::Not(inner) => Ok(!eval_card_filter_traits(inner, traits)?),
    }
}

/// Resolves living enemies matching `Spire.EnemySelection`, sorted by actor ID.
pub fn resolve_enemy_selection(
    state: &State,
    sel: &EnemySelection,
    host: &dyn EvalHost,
) -> Result<Vec<String>, String> {
    state.enemy_layout.validate(&state.actors)?;

    match sel.scope.as_str() {
        "all_enemies" => {
            if sel.anchor.is_some() {
                return Err("all_enemies selection cannot have an anchor".to_owned());
            }
            Ok(all_living_enemies(state))
        }
        "enemy_row" => {
            let anchor = anchor_id(sel)?;
            let row = state.enemy_layout.row(anchor)?;
            Ok(state.enemy_layout.members(&state.actors, row))
        }
        "other_enemies" => {
            let anchor = anchor_id(sel)?;
            Ok(all_living_enemies(state)
                .into_iter()
                .filter(|id| id != anchor)
                .collect())
        }
        "other_attacking_enemies" => {
            let anchor = anchor_id(sel)?;
            let mut out = Vec::new();
            for id in all_living_enemies(state) {
                if id != anchor && host.intended_hits(state, &id)? > 0 {
                    out.push(id);
                }
            }
            Ok(out)
        }
        "ally_in_row" => {
            let allies = row_allies(state, sel)?;
            Ok(allies
                .into_iter()
                .filter(|id| state.actor(id).is_ok_and(|a| a.hp > 0))
                .collect())
        }
        "summoner" => {
            let anchor = anchor_id(sel)?;
            if let Some(entry) = state.summons.get(anchor) {
                if state.actor(&entry.owner)?.hp > 0 {
                    return Ok(vec![entry.owner.clone()]);
                }
            }
            Ok(Vec::new())
        }
        other => Err(format!("unknown EnemySelection scope: {other}")),
    }
}

/// Evaluates `EnemySelection.defeated_ally?/2` (`ally_in_row` with `hp == 0` and not `escaped`).
pub fn defeated_ally(state: &State, sel: &EnemySelection) -> Result<bool, String> {
    if sel.scope != "ally_in_row" {
        return Err("defeated_ally requires ally_in_row selection".to_owned());
    }
    state.enemy_layout.validate(&state.actors)?;
    for id in row_allies(state, sel)? {
        if state.actor(&id)?.hp == 0 && !state.escaped.contains(&id) {
            return Ok(true);
        }
    }
    Ok(false)
}

fn all_living_enemies(state: &State) -> Vec<String> {
    state
        .actors
        .iter()
        .filter(|(_, actor)| actor.role == ActorRole::Enemy && actor.hp > 0)
        .map(|(id, _)| id.clone())
        .collect()
}

fn anchor_id(sel: &EnemySelection) -> Result<&str, String> {
    let target = sel
        .anchor
        .as_ref()
        .ok_or_else(|| format!("EnemySelection scope {} requires an anchor", sel.scope))?;
    resolve_target_id(target)
}

fn row_allies(state: &State, sel: &EnemySelection) -> Result<Vec<String>, String> {
    let anchor = anchor_id(sel)?;
    let trait_name = sel
        .trait_name
        .as_deref()
        .ok_or_else(|| "ally_in_row selection requires trait".to_owned())?;
    let expected_trait = match trait_name {
        "guarded_ally" => EnemyTrait::GuardedAlly,
        other => return Err(format!("invalid enemy trait: {other}")),
    };
    let row = state.enemy_layout.row(anchor)?;
    Ok(state
        .enemy_layout
        .rows
        .iter()
        .filter(|(id, assigned)| {
            **assigned == row
                && id.as_str() != anchor
                && state
                    .actor(id)
                    .is_ok_and(|a| a.enemy_traits.contains(&expected_trait))
        })
        .map(|(id, _)| id.clone())
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{StructTag, Tuple};
    use crate::catalog::BoardGameCatalog;
    use crate::state::Zones;
    use crate::types::{Actor, EnemyLayout, OrbBoard, OrbType, Stance};
    use std::collections::BTreeMap;

    fn sample_state() -> State {
        let mut actors = BTreeMap::new();
        let mut player =
            Actor::with_orb_board(ActorRole::Player, 8, 10, Some(OrbBoard::Defect)).unwrap();
        player.block = 4;
        player.energy = 3;
        player.strength = 2;
        player.orbs = vec![OrbType::Dark, OrbType::Frost, OrbType::Lightning];
        actors.insert("p".to_owned(), player);

        let mut e1 = Actor::new(ActorRole::Enemy, 5, 5).unwrap();
        e1.enemy_traits = vec![EnemyTrait::GuardedAlly];
        let mut e2 = Actor::new(ActorRole::Enemy, 0, 5).unwrap();
        e2.enemy_traits = vec![EnemyTrait::GuardedAlly];
        actors.insert("e1".to_owned(), e1);
        actors.insert("e2".to_owned(), e2);
        actors.insert(
            "boss".to_owned(),
            Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
        );

        let mut state = State::new(actors, 1).unwrap();
        let mut rows = BTreeMap::new();
        rows.insert("e1".to_owned(), 0);
        rows.insert("e2".to_owned(), 0);
        rows.insert("boss".to_owned(), 1);
        state.enemy_layout = EnemyLayout {
            rows,
            bosses: vec!["boss".to_owned()],
            player_rows: BTreeMap::new(),
        };
        state.die.face = Some(4);
        state.die.initial = Some(4);
        state.poison.insert("e1".to_owned(), 3);
        state.stances.insert("p".to_owned(), Stance::Wrath);
        let mut zones = Zones::new();
        zones.hand = vec!["c1".to_owned(), "c2".to_owned()];
        zones.retain_grants = vec!["c1".to_owned()];
        state.put_zones("p", zones).unwrap();
        state
    }

    #[test]
    fn evaluates_quantities_conditions_and_selections() {
        let state = sample_state();
        let host = NoopEvalHost;

        let q_sub = Quantity {
            struct_tag: StructTag::default(),
            unit: "hp".to_owned(),
            expression: QuantityExpr::Subtract(
                Box::new(Quantity::literal("hp", 3)),
                Box::new(Quantity {
                    struct_tag: StructTag::default(),
                    unit: "hp".to_owned(),
                    expression: QuantityExpr::Resource(Target::Id("p".to_owned()), "hp".to_owned()),
                }),
            ),
        };
        assert_eq!(eval_quantity(&q_sub, &state, None, &host).unwrap(), 0);

        let q_orbs = Quantity {
            struct_tag: StructTag::default(),
            unit: "count".to_owned(),
            expression: QuantityExpr::Resource(
                Target::Id("p".to_owned()),
                "orb_type_count".to_owned(),
            ),
        };
        assert_eq!(eval_quantity(&q_orbs, &state, None, &host).unwrap(), 3);

        let q_die = Quantity {
            struct_tag: StructTag::default(),
            unit: "die_face".to_owned(),
            expression: QuantityExpr::Shared("die_face".to_owned()),
        };
        assert_eq!(eval_quantity(&q_die, &state, None, &host).unwrap(), 4);

        let ally_sel = EnemySelection {
            struct_tag: StructTag::default(),
            scope: "ally_in_row".to_owned(),
            anchor: Some(Target::Id("e1".to_owned())),
            trait_name: Some("guarded_ally".to_owned()),
        };
        assert!(eval_condition(
            &Condition::DefeatedAlly(ally_sel.clone()),
            &state,
            None,
            &host
        )
        .unwrap());
        assert!(eval_condition(
            &Condition::StanceIs(Target::Id("p".to_owned()), "wrath".to_owned()),
            &state,
            None,
            &host
        )
        .unwrap());
        assert!(eval_condition(
            &Condition::CardRetentionGranted(
                Target::Id("p".to_owned()),
                CardRef::Copy("c1".to_owned())
            ),
            &state,
            None,
            &host
        )
        .unwrap());

        let row_sel = EnemySelection {
            struct_tag: StructTag::default(),
            scope: "enemy_row".to_owned(),
            anchor: Some(Target::Id("e1".to_owned())),
            trait_name: None,
        };
        // Row 0 contains e1 (living), e2 (dead), plus boss (included in every row!)
        assert_eq!(
            resolve_enemy_selection(&state, &row_sel, &host).unwrap(),
            vec!["boss".to_owned(), "e1".to_owned()]
        );

        let _ = Tuple { items: (1, 2) };
    }

    #[test]
    fn evaluates_card_filters_against_catalog_cards() {
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let strike = &bg.cards["BGStrike_R"];
        let filter = CardFilter::All(vec![
            CardFilter::Kind("attack".to_owned()),
            CardFilter::Tag("starter_strike".to_owned()),
            CardFilter::Flag("contains_strike".to_owned(), true),
        ]);
        assert!(eval_card_filter(&filter, strike).unwrap());
    }
}
