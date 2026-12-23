//! Typed AST for structured board-game mechanics exported from Elixir `:spire`.

use std::collections::BTreeMap;

use serde::{de, ser, Deserialize, Deserializer, Serialize, Serializer};

use crate::catalog::{Card, EnemyDefinition, Power};

fn deserialize_null_default<'de, D, T>(deserializer: D) -> Result<T, D::Error>
where
    T: Default + Deserialize<'de>,
    D: Deserializer<'de>,
{
    let opt = Option::<T>::deserialize(deserializer)?;
    Ok(opt.unwrap_or_default())
}

/// Helper wrapper for Elixir tuples encoded as `{"$tuple": [...]}`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Tuple<T> {
    #[serde(rename = "$tuple")]
    pub items: T,
}

/// Target actor reference: concrete actor ID string, `{:binding, name}`, or `{:event, name}`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Target {
    Id(String),
    Binding(String),
    Event(String),
}

impl Serialize for Target {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        match self {
            Self::Id(id) => id.serialize(serializer),
            Self::Binding(name) => Tuple {
                items: ("binding", name.as_str()),
            }
            .serialize(serializer),
            Self::Event(name) => Tuple {
                items: ("event", name.as_str()),
            }
            .serialize(serializer),
        }
    }
}

impl<'de> Deserialize<'de> for Target {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(untagged)]
        enum Raw {
            Id(String),
            Tagged(Tuple<(String, String)>),
        }

        match Raw::deserialize(deserializer)? {
            Raw::Id(id) => Ok(Self::Id(id)),
            Raw::Tagged(Tuple { items: (tag, name) }) => match tag.as_str() {
                "binding" => Ok(Self::Binding(name)),
                "event" => Ok(Self::Event(name)),
                other => Err(de::Error::custom(format!(
                    "unknown Target tuple tag: {other}"
                ))),
            },
        }
    }
}

/// Physical card copy reference: concrete copy ID string or `{:card_binding, name}`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum CardRef {
    Copy(String),
    Binding(String),
}

impl Serialize for CardRef {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        match self {
            Self::Copy(copy) => copy.serialize(serializer),
            Self::Binding(name) => Tuple {
                items: ("card_binding", name.as_str()),
            }
            .serialize(serializer),
        }
    }
}

impl<'de> Deserialize<'de> for CardRef {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(untagged)]
        enum Raw {
            Copy(String),
            Tagged(Tuple<(String, String)>),
        }

        match Raw::deserialize(deserializer)? {
            Raw::Copy(copy) => Ok(Self::Copy(copy)),
            Raw::Tagged(Tuple { items: (tag, name) }) => match tag.as_str() {
                "card_binding" => Ok(Self::Binding(name)),
                other => Err(de::Error::custom(format!(
                    "unknown CardRef tuple tag: {other}"
                ))),
            },
        }
    }
}

/// Typed numerical quantity with unit and expression AST (`Spire.Quantity`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Quantity {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<QuantityTag>,
    pub unit: String,
    pub expression: QuantityExpr,
}

impl Quantity {
    pub fn literal(unit: impl Into<String>, value: i64) -> Self {
        Self {
            struct_tag: StructTag::default(),
            unit: unit.into(),
            expression: QuantityExpr::Literal(value),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct QuantityTag;

/// Zero-sized marker asserting a `"$struct"` tag matches a specific Elixir module name.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct StructTag<T>(std::marker::PhantomData<T>);

impl<T> Default for StructTag<T> {
    fn default() -> Self {
        Self(std::marker::PhantomData)
    }
}

pub trait ExpectedStruct {
    const NAME: &'static str;
}

impl ExpectedStruct for QuantityTag {
    const NAME: &'static str = "Spire.Quantity";
}

impl<T: ExpectedStruct> Serialize for StructTag<T> {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(T::NAME)
    }
}

impl<'de, T: ExpectedStruct> Deserialize<'de> for StructTag<T> {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let actual = String::deserialize(deserializer)?;
        if actual == T::NAME {
            Ok(Self(std::marker::PhantomData))
        } else {
            Err(de::Error::custom(format!(
                "expected $struct {}, got {actual}",
                T::NAME
            )))
        }
    }
}

macro_rules! struct_tag {
    ($name:ident, $elixir:literal) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
        pub struct $name;
        impl ExpectedStruct for $name {
            const NAME: &'static str = $elixir;
        }
    };
}

struct_tag!(CardFilterTag, "Spire.CardFilter");
struct_tag!(ConditionTag, "Spire.Condition");
struct_tag!(EnemySelectionTag, "Spire.EnemySelection");
struct_tag!(TriggerTag, "Spire.Trigger");
struct_tag!(CardCostTag, "Spire.CardCost");
struct_tag!(CardBonusTag, "Spire.CardBonus");
struct_tag!(CardPlayRuleTag, "Spire.CardPlayRule");
struct_tag!(HitBonusTag, "Spire.HitBonus");
struct_tag!(OrbModifierTag, "Spire.OrbModifier");
struct_tag!(HpLossCapTag, "Spire.HpLossCap");
struct_tag!(AttackRetaliationTag, "Spire.AttackRetaliation");
struct_tag!(PowerRestrictionTag, "Spire.PowerRestriction");
struct_tag!(DieControlTag, "Spire.DieControl");
struct_tag!(EnemyRecoveryTag, "Spire.EnemyRecovery");
struct_tag!(EnemyRegrowthTag, "Spire.EnemyRegrowth");
struct_tag!(RunItemEffectTag, "Spire.RunItemEffect");
struct_tag!(RunItemHookTag, "Spire.RunItemHook");

/// Expression variants for `Spire.Quantity.expression`.
#[derive(Debug, Clone, PartialEq)]
pub enum QuantityExpr {
    Literal(i64),
    Resource(Target, String),
    As(Box<Quantity>),
    Add(Box<Quantity>, Box<Quantity>),
    Subtract(Box<Quantity>, Box<Quantity>),
    Multiply(Box<Quantity>, Box<Quantity>),
    Scale(Box<Quantity>, i64),
    Conditional(Box<Condition>, Box<Quantity>, Box<Quantity>),
    EventAmount,
    Saved,
    SelectionCount,
    TurnStat(Target, String),
    CombatStat(Target, String),
    Shared(String),
    IntendedHits(Target),
    LivingSummons(Target),
    PlayedCard(String),
    Power(String),
    CardBonus(Target, serde_json::Value, bool),
    CardCount(Target, String, Box<CardFilter>),
}

impl Serialize for QuantityExpr {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        let val = |v: Result<serde_json::Value, serde_json::Error>| v.map_err(ser::Error::custom);
        let items: Vec<serde_json::Value> = match self {
            Self::Literal(n) => vec![serde_json::json!("literal"), serde_json::json!(n)],
            Self::Resource(target, name) => vec![
                serde_json::json!("resource"),
                val(serde_json::to_value(target))?,
                serde_json::json!(name),
            ],
            Self::As(q) => vec![serde_json::json!("as"), val(serde_json::to_value(q))?],
            Self::Add(l, r) => vec![
                serde_json::json!("add"),
                val(serde_json::to_value(l))?,
                val(serde_json::to_value(r))?,
            ],
            Self::Subtract(l, r) => vec![
                serde_json::json!("subtract"),
                val(serde_json::to_value(l))?,
                val(serde_json::to_value(r))?,
            ],
            Self::Multiply(l, r) => vec![
                serde_json::json!("multiply"),
                val(serde_json::to_value(l))?,
                val(serde_json::to_value(r))?,
            ],
            Self::Scale(q, factor) => vec![
                serde_json::json!("scale"),
                val(serde_json::to_value(q))?,
                serde_json::json!(factor),
            ],
            Self::Conditional(c, y, n) => vec![
                serde_json::json!("conditional"),
                val(serde_json::to_value(c))?,
                val(serde_json::to_value(y))?,
                val(serde_json::to_value(n))?,
            ],
            Self::EventAmount => vec![serde_json::json!("event_amount")],
            Self::Saved => vec![serde_json::json!("saved")],
            Self::SelectionCount => vec![serde_json::json!("selection_count")],
            Self::TurnStat(target, field) => vec![
                serde_json::json!("turn_stat"),
                val(serde_json::to_value(target))?,
                serde_json::json!(field),
            ],
            Self::CombatStat(target, field) => vec![
                serde_json::json!("combat_stat"),
                val(serde_json::to_value(target))?,
                serde_json::json!(field),
            ],
            Self::Shared(name) => vec![serde_json::json!("shared"), serde_json::json!(name)],
            Self::IntendedHits(target) => vec![
                serde_json::json!("intended_hits"),
                val(serde_json::to_value(target))?,
            ],
            Self::LivingSummons(target) => vec![
                serde_json::json!("living_summons"),
                val(serde_json::to_value(target))?,
            ],
            Self::PlayedCard(name) => {
                vec![serde_json::json!("played_card"), serde_json::json!(name)]
            }
            Self::Power(name) => vec![serde_json::json!("power"), serde_json::json!(name)],
            Self::CardBonus(target, traits, fixed_zero) => vec![
                serde_json::json!("card_bonus"),
                val(serde_json::to_value(target))?,
                traits.clone(),
                serde_json::json!(fixed_zero),
            ],
            Self::CardCount(target, zone, filter) => vec![
                serde_json::json!("card_count"),
                val(serde_json::to_value(target))?,
                serde_json::json!(zone),
                val(serde_json::to_value(filter))?,
            ],
        };
        Tuple { items }.serialize(serializer)
    }
}

impl<'de> Deserialize<'de> for QuantityExpr {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let Tuple { items } = Tuple::<Vec<serde_json::Value>>::deserialize(deserializer)?;
        let mut iter = items.into_iter();
        let tag_val = iter
            .next()
            .ok_or_else(|| de::Error::custom("empty QuantityExpr tuple"))?;
        let tag = tag_val
            .as_str()
            .ok_or_else(|| de::Error::custom("QuantityExpr tag must be string"))?;

        fn next_as<T: serde::de::DeserializeOwned, E: de::Error>(
            iter: &mut std::vec::IntoIter<serde_json::Value>,
            ctx: &str,
        ) -> Result<T, E> {
            let v = iter
                .next()
                .ok_or_else(|| E::custom(format!("missing argument in QuantityExpr::{ctx}")))?;
            serde_json::from_value(v).map_err(|e| E::custom(format!("QuantityExpr::{ctx}: {e}")))
        }

        let expr = match tag {
            "literal" => Self::Literal(next_as(&mut iter, "literal")?),
            "resource" => Self::Resource(
                next_as(&mut iter, "resource.target")?,
                next_as(&mut iter, "resource.name")?,
            ),
            "as" => Self::As(next_as(&mut iter, "as")?),
            "add" => Self::Add(
                next_as(&mut iter, "add.left")?,
                next_as(&mut iter, "add.right")?,
            ),
            "subtract" => Self::Subtract(
                next_as(&mut iter, "subtract.left")?,
                next_as(&mut iter, "subtract.right")?,
            ),
            "multiply" => Self::Multiply(
                next_as(&mut iter, "multiply.left")?,
                next_as(&mut iter, "multiply.right")?,
            ),
            "scale" => Self::Scale(
                next_as(&mut iter, "scale.input")?,
                next_as(&mut iter, "scale.factor")?,
            ),
            "conditional" => Self::Conditional(
                next_as(&mut iter, "conditional.cond")?,
                next_as(&mut iter, "conditional.yes")?,
                next_as(&mut iter, "conditional.no")?,
            ),
            "event_amount" => Self::EventAmount,
            "saved" => Self::Saved,
            "selection_count" => Self::SelectionCount,
            "turn_stat" => Self::TurnStat(
                next_as(&mut iter, "turn_stat.target")?,
                next_as(&mut iter, "turn_stat.field")?,
            ),
            "combat_stat" => Self::CombatStat(
                next_as(&mut iter, "combat_stat.target")?,
                next_as(&mut iter, "combat_stat.field")?,
            ),
            "shared" => Self::Shared(next_as(&mut iter, "shared")?),
            "intended_hits" => Self::IntendedHits(next_as(&mut iter, "intended_hits")?),
            "living_summons" => Self::LivingSummons(next_as(&mut iter, "living_summons")?),
            "played_card" => Self::PlayedCard(next_as(&mut iter, "played_card")?),
            "power" => Self::Power(next_as(&mut iter, "power")?),
            "card_bonus" => Self::CardBonus(
                next_as(&mut iter, "card_bonus.target")?,
                next_as(&mut iter, "card_bonus.traits")?,
                next_as(&mut iter, "card_bonus.fixed_zero")?,
            ),
            "card_count" => Self::CardCount(
                next_as(&mut iter, "card_count.target")?,
                next_as(&mut iter, "card_count.zone")?,
                next_as(&mut iter, "card_count.filter")?,
            ),
            other => {
                return Err(de::Error::custom(format!(
                    "unknown QuantityExpr op: {other}"
                )))
            }
        };

        if iter.next().is_some() {
            return Err(de::Error::custom(format!(
                "extra arguments in QuantityExpr::{tag}"
            )));
        }
        Ok(expr)
    }
}

/// Card predicate AST (`Spire.CardFilter`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum CardFilter {
    All(Vec<CardFilter>),
    Any(Vec<CardFilter>),
    Not(Box<CardFilter>),
    Flag(String, bool),
    Kind(String),
    Rarity(String),
    Tag(String),
}

impl Serialize for CardFilter {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        #[derive(Serialize)]
        struct Raw {
            #[serde(rename = "$struct")]
            tag: StructTag<CardFilterTag>,
            op: &'static str,
            arguments: Vec<serde_json::Value>,
        }

        let val = |v: Result<serde_json::Value, serde_json::Error>| v.map_err(ser::Error::custom);
        let (op, arguments) = match self {
            Self::All(filters) => (
                "all",
                filters
                    .iter()
                    .map(|f| val(serde_json::to_value(f)))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            Self::Any(filters) => (
                "any",
                filters
                    .iter()
                    .map(|f| val(serde_json::to_value(f)))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            Self::Not(inner) => ("not", vec![val(serde_json::to_value(inner))?]),
            Self::Flag(flag, value) => (
                "flag",
                vec![serde_json::json!(flag), serde_json::json!(value)],
            ),
            Self::Kind(kind) => ("kind", vec![serde_json::json!(kind)]),
            Self::Rarity(rarity) => ("rarity", vec![serde_json::json!(rarity)]),
            Self::Tag(tag) => ("tag", vec![serde_json::json!(tag)]),
        };

        Raw {
            tag: StructTag::default(),
            op,
            arguments,
        }
        .serialize(serializer)
    }
}

impl<'de> Deserialize<'de> for CardFilter {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Raw {
            #[serde(rename = "$struct")]
            _tag: StructTag<CardFilterTag>,
            op: String,
            arguments: Vec<serde_json::Value>,
        }

        let raw = Raw::deserialize(deserializer)?;
        let mut iter = raw.arguments.into_iter();
        let next = |iter: &mut std::vec::IntoIter<serde_json::Value>, ctx: &str| {
            iter.next()
                .ok_or_else(|| de::Error::custom(format!("missing arg in CardFilter::{ctx}")))
        };

        let result = match raw.op.as_str() {
            "all" => Self::All(
                iter.map(|v| serde_json::from_value(v).map_err(de::Error::custom))
                    .collect::<Result<_, _>>()?,
            ),
            "any" => Self::Any(
                iter.map(|v| serde_json::from_value(v).map_err(de::Error::custom))
                    .collect::<Result<_, _>>()?,
            ),
            "not" => {
                let inner =
                    serde_json::from_value(next(&mut iter, "not")?).map_err(de::Error::custom)?;
                Self::Not(Box::new(inner))
            }
            "flag" => {
                let flag = serde_json::from_value(next(&mut iter, "flag.name")?)
                    .map_err(de::Error::custom)?;
                let value = serde_json::from_value(next(&mut iter, "flag.value")?)
                    .map_err(de::Error::custom)?;
                Self::Flag(flag, value)
            }
            "kind" => Self::Kind(
                serde_json::from_value(next(&mut iter, "kind")?).map_err(de::Error::custom)?,
            ),
            "rarity" => Self::Rarity(
                serde_json::from_value(next(&mut iter, "rarity")?).map_err(de::Error::custom)?,
            ),
            "tag" => Self::Tag(
                serde_json::from_value(next(&mut iter, "tag")?).map_err(de::Error::custom)?,
            ),
            other => return Err(de::Error::custom(format!("unknown CardFilter op: {other}"))),
        };
        Ok(result)
    }
}

/// Enemy selection descriptor (`Spire.EnemySelection`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemySelection {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemySelectionTag>,
    pub scope: String,
    pub anchor: Option<Target>,
    #[serde(rename = "trait")]
    pub trait_name: Option<String>,
}

/// Boolean condition AST (`Spire.Condition`).
#[derive(Debug, Clone, PartialEq)]
pub enum Condition {
    All(Vec<Condition>),
    Any(Vec<Condition>),
    Not(Box<Condition>),
    Eq(Quantity, Quantity),
    Lt(Quantity, Quantity),
    Lte(Quantity, Quantity),
    Gt(Quantity, Quantity),
    Gte(Quantity, Quantity),
    DieRolled,
    DefeatedAlly(EnemySelection),
    HistoryMatch(Target, Quantity, Option<CardRef>),
    StanceIs(Target, String),
    CardIn(Target, CardRef, String),
    CardRetentionGranted(Target, CardRef),
}

impl Condition {
    pub fn always() -> Self {
        Self::All(Vec::new())
    }
}

impl Serialize for Condition {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        #[derive(Serialize)]
        struct Raw {
            #[serde(rename = "$struct")]
            tag: StructTag<ConditionTag>,
            op: &'static str,
            arguments: Vec<serde_json::Value>,
        }

        let val = |v: Result<serde_json::Value, serde_json::Error>| v.map_err(ser::Error::custom);
        let (op, arguments) = match self {
            Self::All(conds) => (
                "all",
                conds
                    .iter()
                    .map(|c| val(serde_json::to_value(c)))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            Self::Any(conds) => (
                "any",
                conds
                    .iter()
                    .map(|c| val(serde_json::to_value(c)))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            Self::Not(c) => ("not", vec![val(serde_json::to_value(c))?]),
            Self::Eq(l, r) => (
                "eq",
                vec![val(serde_json::to_value(l))?, val(serde_json::to_value(r))?],
            ),
            Self::Lt(l, r) => (
                "lt",
                vec![val(serde_json::to_value(l))?, val(serde_json::to_value(r))?],
            ),
            Self::Lte(l, r) => (
                "lte",
                vec![val(serde_json::to_value(l))?, val(serde_json::to_value(r))?],
            ),
            Self::Gt(l, r) => (
                "gt",
                vec![val(serde_json::to_value(l))?, val(serde_json::to_value(r))?],
            ),
            Self::Gte(l, r) => (
                "gte",
                vec![val(serde_json::to_value(l))?, val(serde_json::to_value(r))?],
            ),
            Self::DieRolled => ("die_rolled", Vec::new()),
            Self::DefeatedAlly(sel) => ("defeated_ally", vec![val(serde_json::to_value(sel))?]),
            Self::HistoryMatch(owner, cost, card) => (
                "history_match",
                vec![
                    val(serde_json::to_value(owner))?,
                    val(serde_json::to_value(cost))?,
                    val(serde_json::to_value(card))?,
                ],
            ),
            Self::StanceIs(owner, stance) => (
                "stance_is",
                vec![val(serde_json::to_value(owner))?, serde_json::json!(stance)],
            ),
            Self::CardIn(owner, card, zone) => (
                "card_in",
                vec![
                    val(serde_json::to_value(owner))?,
                    val(serde_json::to_value(card))?,
                    serde_json::json!(zone),
                ],
            ),
            Self::CardRetentionGranted(owner, card) => (
                "card_retention_granted",
                vec![
                    val(serde_json::to_value(owner))?,
                    val(serde_json::to_value(card))?,
                ],
            ),
        };

        Raw {
            tag: StructTag::default(),
            op,
            arguments,
        }
        .serialize(serializer)
    }
}

impl<'de> Deserialize<'de> for Condition {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Raw {
            #[serde(rename = "$struct")]
            _tag: StructTag<ConditionTag>,
            op: String,
            arguments: Vec<serde_json::Value>,
        }

        let raw = Raw::deserialize(deserializer)?;
        let mut iter = raw.arguments.into_iter();
        fn take<T: serde::de::DeserializeOwned, E: de::Error>(
            iter: &mut std::vec::IntoIter<serde_json::Value>,
            ctx: &str,
        ) -> Result<T, E> {
            let v = iter
                .next()
                .ok_or_else(|| E::custom(format!("missing arg in Condition::{ctx}")))?;
            serde_json::from_value(v).map_err(|e| E::custom(format!("Condition::{ctx}: {e}")))
        }

        let cond = match raw.op.as_str() {
            "all" => Self::All(
                iter.map(|v| serde_json::from_value(v).map_err(de::Error::custom))
                    .collect::<Result<_, _>>()?,
            ),
            "any" => Self::Any(
                iter.map(|v| serde_json::from_value(v).map_err(de::Error::custom))
                    .collect::<Result<_, _>>()?,
            ),
            "not" => Self::Not(Box::new(take(&mut iter, "not")?)),
            "eq" => Self::Eq(take(&mut iter, "eq.l")?, take(&mut iter, "eq.r")?),
            "lt" => Self::Lt(take(&mut iter, "lt.l")?, take(&mut iter, "lt.r")?),
            "lte" => Self::Lte(take(&mut iter, "lte.l")?, take(&mut iter, "lte.r")?),
            "gt" => Self::Gt(take(&mut iter, "gt.l")?, take(&mut iter, "gt.r")?),
            "gte" => Self::Gte(take(&mut iter, "gte.l")?, take(&mut iter, "gte.r")?),
            "die_rolled" => Self::DieRolled,
            "defeated_ally" => Self::DefeatedAlly(take(&mut iter, "defeated_ally")?),
            "history_match" => Self::HistoryMatch(
                take(&mut iter, "history_match.owner")?,
                take(&mut iter, "history_match.cost")?,
                take(&mut iter, "history_match.card")?,
            ),
            "stance_is" => Self::StanceIs(
                take(&mut iter, "stance_is.owner")?,
                take(&mut iter, "stance_is.stance")?,
            ),
            "card_in" => Self::CardIn(
                take(&mut iter, "card_in.owner")?,
                take(&mut iter, "card_in.card")?,
                take(&mut iter, "card_in.zone")?,
            ),
            "card_retention_granted" => Self::CardRetentionGranted(
                take(&mut iter, "card_retention_granted.owner")?,
                take(&mut iter, "card_retention_granted.card")?,
            ),
            other => return Err(de::Error::custom(format!("unknown Condition op: {other}"))),
        };
        Ok(cond)
    }
}

/// Trigger definition (`Spire.Trigger`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Trigger {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<TriggerTag>,
    pub event: String,
    pub body: Box<Rule>,
    pub actor: Option<Target>,
    pub actor_role: Option<String>,
    pub card: Option<CardRef>,
    pub card_filter: Option<CardFilter>,
    pub max_per_turn: Option<i64>,
    pub max_per_combat: Option<i64>,
    pub condition: Condition,
    pub resolution_condition: Condition,
}

/// Hit targets inside `Spire.Program` `:hits` (`%EnemySelection{}` or `[Target]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum HitTargets {
    Selection(EnemySelection),
    Targets(Vec<Target>),
}

/// Program control-flow AST (`Spire.Program`).
#[derive(Debug, Clone, PartialEq)]
pub enum Program {
    Sequence(Vec<Rule>),
    Conditional {
        condition: Condition,
        yes: Box<Rule>,
        no: Box<Rule>,
    },
    EachEnemy {
        selection: EnemySelection,
        body: Box<Rule>,
    },
    Repeat {
        count: Quantity,
        body: Box<Rule>,
    },
    Snapshot {
        quantity: Quantity,
        body: Box<Rule>,
    },
    TransferAll {
        owner: Target,
        from: String,
        to: String,
        reason: String,
        filter: CardFilter,
        order_by: String,
    },
    ReactionCheckpoint,
    Hits {
        source: Target,
        targets: HitTargets,
        amounts: Vec<Quantity>,
        count: Quantity,
        kind: String,
    },
}

impl Program {
    fn serialize_fields<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        #[derive(Serialize)]
        struct Raw {
            #[serde(rename = "$struct")]
            tag: &'static str,
            op: &'static str,
            arguments: Vec<serde_json::Value>,
        }

        let val = |v: Result<serde_json::Value, serde_json::Error>| v.map_err(ser::Error::custom);
        let (op, arguments) = match self {
            Self::Sequence(rules) => (
                "sequence",
                rules
                    .iter()
                    .map(|r| val(serde_json::to_value(r)))
                    .collect::<Result<Vec<_>, _>>()?,
            ),
            Self::Conditional { condition, yes, no } => (
                "conditional",
                vec![
                    val(serde_json::to_value(condition))?,
                    val(serde_json::to_value(yes))?,
                    val(serde_json::to_value(no))?,
                ],
            ),
            Self::EachEnemy { selection, body } => (
                "each_enemy",
                vec![
                    val(serde_json::to_value(selection))?,
                    val(serde_json::to_value(body))?,
                ],
            ),
            Self::Repeat { count, body } => (
                "repeat",
                vec![
                    val(serde_json::to_value(count))?,
                    val(serde_json::to_value(body))?,
                ],
            ),
            Self::Snapshot { quantity, body } => (
                "snapshot",
                vec![
                    val(serde_json::to_value(quantity))?,
                    val(serde_json::to_value(body))?,
                ],
            ),
            Self::TransferAll {
                owner,
                from,
                to,
                reason,
                filter,
                order_by,
            } => (
                "transfer_all",
                vec![
                    val(serde_json::to_value(owner))?,
                    serde_json::json!(from),
                    serde_json::json!(to),
                    serde_json::json!(reason),
                    val(serde_json::to_value(filter))?,
                    serde_json::json!(order_by),
                ],
            ),
            Self::ReactionCheckpoint => ("reaction_checkpoint", Vec::new()),
            Self::Hits {
                source,
                targets,
                amounts,
                count,
                kind,
            } => (
                "hits",
                vec![
                    val(serde_json::to_value(source))?,
                    val(serde_json::to_value(targets))?,
                    val(serde_json::to_value(amounts))?,
                    val(serde_json::to_value(count))?,
                    serde_json::json!(kind),
                ],
            ),
        };

        Raw {
            tag: "Spire.Program",
            op,
            arguments,
        }
        .serialize(serializer)
    }
}

fn deserialize_program_fields<'de, D: Deserializer<'de>>(
    op: String,
    arguments: Vec<serde_json::Value>,
) -> Result<Program, D::Error> {
    let mut iter = arguments.into_iter();
    fn take<T: serde::de::DeserializeOwned, E: de::Error>(
        iter: &mut std::vec::IntoIter<serde_json::Value>,
        ctx: &str,
    ) -> Result<T, E> {
        let v = iter
            .next()
            .ok_or_else(|| E::custom(format!("missing arg in Program::{ctx}")))?;
        serde_json::from_value(v).map_err(|e| E::custom(format!("Program::{ctx}: {e}")))
    }

    match op.as_str() {
        "sequence" => Ok(Program::Sequence(
            iter.map(|v| serde_json::from_value(v).map_err(de::Error::custom))
                .collect::<Result<_, _>>()?,
        )),
        "conditional" => Ok(Program::Conditional {
            condition: take(&mut iter, "conditional.condition")?,
            yes: Box::new(take(&mut iter, "conditional.yes")?),
            no: Box::new(take(&mut iter, "conditional.no")?),
        }),
        "each_enemy" => Ok(Program::EachEnemy {
            selection: take(&mut iter, "each_enemy.selection")?,
            body: Box::new(take(&mut iter, "each_enemy.body")?),
        }),
        "repeat" => Ok(Program::Repeat {
            count: take(&mut iter, "repeat.count")?,
            body: Box::new(take(&mut iter, "repeat.body")?),
        }),
        "snapshot" => Ok(Program::Snapshot {
            quantity: take(&mut iter, "snapshot.quantity")?,
            body: Box::new(take(&mut iter, "snapshot.body")?),
        }),
        "transfer_all" => Ok(Program::TransferAll {
            owner: take(&mut iter, "transfer_all.owner")?,
            from: take(&mut iter, "transfer_all.from")?,
            to: take(&mut iter, "transfer_all.to")?,
            reason: take(&mut iter, "transfer_all.reason")?,
            filter: take(&mut iter, "transfer_all.filter")?,
            order_by: take(&mut iter, "transfer_all.order_by")?,
        }),
        "reaction_checkpoint" => Ok(Program::ReactionCheckpoint),
        "hits" => Ok(Program::Hits {
            source: take(&mut iter, "hits.source")?,
            targets: take(&mut iter, "hits.targets")?,
            amounts: take(&mut iter, "hits.amounts")?,
            count: take(&mut iter, "hits.count")?,
            kind: take(&mut iter, "hits.kind")?,
        }),
        other => Err(de::Error::custom(format!("unknown Program op: {other}"))),
    }
}

/// Complete tagged union of all executable rule AST structs in `:spire`.
///
/// Note: `Rule::Runtime` is never produced by catalog deserialization (`board_game_catalog.json`
/// rejects the 6 runtime-only `$struct` tags strictly), allowing runtime sequences/triggers/choices
/// to compose `RuntimeRule` values cleanly without duplicating all container structs.
#[derive(Debug, Clone, PartialEq)]
pub enum Rule {
    Program(Program),
    Effect(Effect),
    Autoplay(Autoplay),
    CardAttachment(CardAttachment),
    CardCostGrant(CardCostGrant),
    CardEconomy(CardEconomy),
    CardMove(CardMove),
    CardRetention(CardRetention),
    CardSupply(CardSupply),
    ChooseCards(ChooseCards),
    ChooseEnemy(ChooseEnemy),
    ChooseOption(ChooseOption),
    ChoosePlayer(ChoosePlayer),
    DefeatBonus(DefeatBonus),
    Deferred(Deferred),
    DieAbilityCopy(DieAbilityCopy),
    DrawAndPlay(DrawAndPlay),
    DrawBranch(DrawBranch),
    DrawControl(DrawControl),
    EnemyEscape(EnemyEscape),
    HistoryCopy(HistoryCopy),
    HpLossGuard(HpLossGuard),
    Orbs(Orbs),
    PotionReward(PotionReward),
    PowerChange(PowerChange),
    RunItemEffect(RunItemEffect),
    RunItemHandoff(RunItemHandoff),
    Scry(Scry),
    SelectedHits(SelectedHits),
    Shivs(Shivs),
    Shuffle(Shuffle),
    StanceChange(StanceChange),
    Summon(Summon),
    TimedPower(TimedPower),
    VirtualAttack(VirtualAttack),
    Runtime(Box<RuntimeRule>),
}

impl Rule {
    pub fn empty_sequence() -> Self {
        Self::Program(Program::Sequence(Vec::new()))
    }

    pub fn into_runtime(self) -> RuntimeRule {
        match self {
            Self::Runtime(inner) => *inner,
            other => RuntimeRule::Ast(other),
        }
    }
}

impl Serialize for Rule {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        fn serialize_tagged<T: Serialize, S: Serializer>(
            tag: &'static str,
            value: &T,
            serializer: S,
        ) -> Result<S::Ok, S::Error> {
            let mut map = match serde_json::to_value(value).map_err(ser::Error::custom)? {
                serde_json::Value::Object(m) => m,
                _ => return Err(ser::Error::custom("Rule variant did not serialize to map")),
            };
            map.insert(
                "$struct".to_owned(),
                serde_json::Value::String(tag.to_owned()),
            );
            map.serialize(serializer)
        }

        match self {
            Self::Program(p) => p.serialize_fields(serializer),
            Self::Effect(v) => serialize_tagged("Spire.Effect", v, serializer),
            Self::Autoplay(v) => serialize_tagged("Spire.Autoplay", v, serializer),
            Self::CardAttachment(v) => serialize_tagged("Spire.CardAttachment", v, serializer),
            Self::CardCostGrant(v) => serialize_tagged("Spire.CardCostGrant", v, serializer),
            Self::CardEconomy(v) => serialize_tagged("Spire.CardEconomy", v, serializer),
            Self::CardMove(v) => serialize_tagged("Spire.CardMove", v, serializer),
            Self::CardRetention(v) => serialize_tagged("Spire.CardRetention", v, serializer),
            Self::CardSupply(v) => serialize_tagged("Spire.CardSupply", v, serializer),
            Self::ChooseCards(v) => serialize_tagged("Spire.ChooseCards", v, serializer),
            Self::ChooseEnemy(v) => serialize_tagged("Spire.ChooseEnemy", v, serializer),
            Self::ChooseOption(v) => serialize_tagged("Spire.ChooseOption", v, serializer),
            Self::ChoosePlayer(v) => serialize_tagged("Spire.ChoosePlayer", v, serializer),
            Self::DefeatBonus(v) => serialize_tagged("Spire.DefeatBonus", v, serializer),
            Self::Deferred(v) => serialize_tagged("Spire.Deferred", v, serializer),
            Self::DieAbilityCopy(v) => serialize_tagged("Spire.DieAbilityCopy", v, serializer),
            Self::DrawAndPlay(v) => serialize_tagged("Spire.DrawAndPlay", v, serializer),
            Self::DrawBranch(v) => serialize_tagged("Spire.DrawBranch", v, serializer),
            Self::DrawControl(v) => serialize_tagged("Spire.DrawControl", v, serializer),
            Self::EnemyEscape(v) => serialize_tagged("Spire.EnemyEscape", v, serializer),
            Self::HistoryCopy(v) => serialize_tagged("Spire.HistoryCopy", v, serializer),
            Self::HpLossGuard(v) => serialize_tagged("Spire.HpLossGuard", v, serializer),
            Self::Orbs(v) => serialize_tagged("Spire.Orbs", v, serializer),
            Self::PotionReward(v) => serialize_tagged("Spire.PotionReward", v, serializer),
            Self::PowerChange(v) => serialize_tagged("Spire.PowerChange", v, serializer),
            Self::RunItemEffect(v) => v.serialize(serializer),
            Self::RunItemHandoff(v) => serialize_tagged("Spire.RunItemHandoff", v, serializer),
            Self::Scry(v) => serialize_tagged("Spire.Scry", v, serializer),
            Self::SelectedHits(v) => serialize_tagged("Spire.SelectedHits", v, serializer),
            Self::Shivs(v) => serialize_tagged("Spire.Shivs", v, serializer),
            Self::Shuffle(v) => serialize_tagged("Spire.Shuffle", v, serializer),
            Self::StanceChange(v) => serialize_tagged("Spire.StanceChange", v, serializer),
            Self::Summon(v) => serialize_tagged("Spire.Summon", v, serializer),
            Self::TimedPower(v) => serialize_tagged("Spire.TimedPower", v, serializer),
            Self::VirtualAttack(v) => serialize_tagged("Spire.VirtualAttack", v, serializer),
            Self::Runtime(r) => r.serialize(serializer),
        }
    }
}

impl<'de> Deserialize<'de> for Rule {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let mut map = serde_json::Map::deserialize(deserializer)?;
        let tag = map
            .remove("$struct")
            .and_then(|v| v.as_str().map(str::to_owned))
            .ok_or_else(|| de::Error::custom("Rule missing string $struct tag"))?;
        let val = serde_json::Value::Object(map);

        fn parse<T: serde::de::DeserializeOwned, E: de::Error>(
            val: serde_json::Value,
            tag: &str,
        ) -> Result<T, E> {
            serde_json::from_value(val).map_err(|e| E::custom(format!("{tag}: {e}")))
        }

        match tag.as_str() {
            "Spire.Program" => {
                #[derive(Deserialize)]
                #[serde(deny_unknown_fields)]
                struct RawProgram {
                    op: String,
                    arguments: Vec<serde_json::Value>,
                }
                let raw: RawProgram = parse(val, &tag)?;
                Ok(Self::Program(deserialize_program_fields::<D>(
                    raw.op,
                    raw.arguments,
                )?))
            }
            "Spire.Effect" => Ok(Self::Effect(parse(val, &tag)?)),
            "Spire.Autoplay" => Ok(Self::Autoplay(parse(val, &tag)?)),
            "Spire.CardAttachment" => Ok(Self::CardAttachment(parse(val, &tag)?)),
            "Spire.CardCostGrant" => Ok(Self::CardCostGrant(parse(val, &tag)?)),
            "Spire.CardEconomy" => Ok(Self::CardEconomy(parse(val, &tag)?)),
            "Spire.CardMove" => Ok(Self::CardMove(parse(val, &tag)?)),
            "Spire.CardRetention" => Ok(Self::CardRetention(parse(val, &tag)?)),
            "Spire.CardSupply" => Ok(Self::CardSupply(parse(val, &tag)?)),
            "Spire.ChooseCards" => Ok(Self::ChooseCards(parse(val, &tag)?)),
            "Spire.ChooseEnemy" => Ok(Self::ChooseEnemy(parse(val, &tag)?)),
            "Spire.ChooseOption" => Ok(Self::ChooseOption(parse(val, &tag)?)),
            "Spire.ChoosePlayer" => Ok(Self::ChoosePlayer(parse(val, &tag)?)),
            "Spire.DefeatBonus" => Ok(Self::DefeatBonus(parse(val, &tag)?)),
            "Spire.Deferred" => Ok(Self::Deferred(parse(val, &tag)?)),
            "Spire.DieAbilityCopy" => Ok(Self::DieAbilityCopy(parse(val, &tag)?)),
            "Spire.DrawAndPlay" => Ok(Self::DrawAndPlay(parse(val, &tag)?)),
            "Spire.DrawBranch" => Ok(Self::DrawBranch(parse(val, &tag)?)),
            "Spire.DrawControl" => Ok(Self::DrawControl(parse(val, &tag)?)),
            "Spire.EnemyEscape" => Ok(Self::EnemyEscape(parse(val, &tag)?)),
            "Spire.HistoryCopy" => Ok(Self::HistoryCopy(parse(val, &tag)?)),
            "Spire.HpLossGuard" => Ok(Self::HpLossGuard(parse(val, &tag)?)),
            "Spire.Orbs" => Ok(Self::Orbs(parse(val, &tag)?)),
            "Spire.PotionReward" => Ok(Self::PotionReward(parse(val, &tag)?)),
            "Spire.PowerChange" => Ok(Self::PowerChange(parse(val, &tag)?)),
            "Spire.RunItemEffect" => {
                // Re-attach $struct tag for standalone RunItemEffect struct
                let mut m = match val {
                    serde_json::Value::Object(m) => m,
                    _ => unreachable!(),
                };
                m.insert("$struct".into(), serde_json::Value::String(tag.clone()));
                Ok(Self::RunItemEffect(parse(
                    serde_json::Value::Object(m),
                    &tag,
                )?))
            }
            "Spire.RunItemHandoff" => Ok(Self::RunItemHandoff(parse(val, &tag)?)),
            "Spire.Scry" => Ok(Self::Scry(parse(val, &tag)?)),
            "Spire.SelectedHits" => Ok(Self::SelectedHits(parse(val, &tag)?)),
            "Spire.Shivs" => Ok(Self::Shivs(parse(val, &tag)?)),
            "Spire.Shuffle" => Ok(Self::Shuffle(parse(val, &tag)?)),
            "Spire.StanceChange" => Ok(Self::StanceChange(parse(val, &tag)?)),
            "Spire.Summon" => Ok(Self::Summon(parse(val, &tag)?)),
            "Spire.TimedPower" => Ok(Self::TimedPower(parse(val, &tag)?)),
            "Spire.VirtualAttack" => Ok(Self::VirtualAttack(parse(val, &tag)?)),
            other => Err(de::Error::custom(format!("unknown Rule $struct: {other}"))),
        }
    }
}

// --- Six runtime-only rule structs (`Program.rule!/1`) & RuntimeRule ---

/// `Spire.Poison` (`:proc_poison`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Poison {}

/// `Spire.CardCopy` (`:play_card_copy` | `:play_history_card_copy` | `:finish_card_copy`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardCopy {
    pub op: String,
    pub owner: Target,
    pub source: Option<CardRef>,
    pub target: Option<Target>,
    pub copy: Option<CardRef>,
    pub kind: Option<String>,
    pub x_energy: Option<Quantity>,
    pub retained_last_turn: Option<Quantity>,
    pub eligibility: Option<CardFilter>,
    pub history: Option<i64>,
}

/// `Spire.CardHistory` (`:record_card_body_start`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardHistory {
    pub owner: Target,
    pub card: CardRef,
}

/// `Spire.CardReplay` (`:resume_original_card`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardReplay {
    pub owner: Target,
    pub card: CardRef,
    pub target: Option<Target>,
    pub body: Box<RuntimeRule>,
    pub x_energy: i64,
    pub retained_last_turn: i64,
    pub manual_play: i64,
}

/// `Spire.FinishScry` (`:finish_scry_discards`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FinishScry {
    pub owner: Target,
    pub cards: Vec<CardRef>,
}

/// `Spire.FinishCard` (`:finish_card`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FinishCard {
    pub owner: Target,
    pub card: CardRef,
    pub kind: String,
    pub destination: String,
    pub force_destination: bool,
}

/// Unified runtime rule covering all 40 executable `Program` rules (`34` AST rules + `6` runtime-only structs).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RuntimeRule {
    Ast(Rule),
    Poison(Poison),
    CardCopy(CardCopy),
    CardHistory(CardHistory),
    CardReplay(CardReplay),
    FinishScry(FinishScry),
    FinishCard(FinishCard),
}

impl RuntimeRule {
    pub fn empty_sequence() -> Self {
        Self::Ast(Rule::empty_sequence())
    }

    pub fn sequence(rules: Vec<RuntimeRule>) -> Self {
        Self::Ast(Rule::Program(Program::Sequence(
            rules.into_iter().map(Rule::from).collect(),
        )))
    }

    pub fn into_rule(self) -> Rule {
        Rule::from(self)
    }
}

impl From<Rule> for RuntimeRule {
    fn from(rule: Rule) -> Self {
        match rule {
            Rule::Runtime(inner) => *inner,
            other => Self::Ast(other),
        }
    }
}

impl From<RuntimeRule> for Rule {
    fn from(rule: RuntimeRule) -> Self {
        match rule {
            RuntimeRule::Ast(Rule::Runtime(inner)) => Rule::from(*inner),
            RuntimeRule::Ast(other) => other,
            other => Self::Runtime(Box::new(other)),
        }
    }
}

/// Target for `Spire.Effect` (actor target or enemy selection).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum EffectTarget {
    Selection(EnemySelection),
    Target(Target),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Effect {
    pub op: String,
    pub target: EffectTarget,
    pub amount: Quantity,
    pub source: Option<Target>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Autoplay {
    pub owner: Target,
    pub from: String,
    pub card: CardRef,
    pub target: Option<Target>,
    pub body: Option<Box<Rule>>,
    pub cleanup: String,
    pub on_skip: String,
    pub copies: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardAttachment {
    pub op: String,
    pub owner: Target,
    pub card: CardRef,
    pub target: Option<Target>,
    pub power: Option<Box<Power>>,
    pub damage: Option<Quantity>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardCostGrant {
    pub owner: Target,
    pub card: Option<CardRef>,
    pub amount: Option<Quantity>,
    pub scope: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardEconomy {
    pub op: String,
    pub owner: Target,
    pub card: Option<CardRef>,
    pub cost: Option<Quantity>,
    pub body: Option<Box<Rule>>,
    pub otherwise: Option<Box<Rule>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardMove {
    pub owner: Target,
    pub card: CardRef,
    pub from: String,
    pub to: String,
    pub reason: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardRetention {
    pub owner: Target,
    pub card: CardRef,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardSupply {
    pub owner: Target,
    pub template: Box<Card>,
    pub destination: String,
    pub count: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ChooseCards {
    pub owner: Target,
    pub zone: String,
    pub filter: CardFilter,
    pub minimum: Quantity,
    pub maximum: Quantity,
    pub order_by: String,
    pub timing: String,
    pub condition: Condition,
    pub body: Box<Rule>,
    pub after_selection: Option<Box<Rule>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ChooseEnemy {
    pub owner: Target,
    pub scope: String,
    pub exclude: Vec<Target>,
    pub optional: bool,
    pub body: Box<Rule>,
    pub if_none: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ChooseOption {
    pub owner: Target,
    pub options: Vec<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ChoosePlayer {
    pub owner: Target,
    pub all: bool,
    pub auto_single: bool,
    pub body: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DefeatBonus {
    pub hit: Box<Rule>,
    pub condition: Condition,
    pub bonus: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Deferred {
    pub trigger: Box<Trigger>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DieAbilityCopy {
    pub owner: Target,
    pub faces: Vec<i64>,
    pub fallback: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DrawAndPlay {
    pub owner: Target,
    pub count: Quantity,
    pub drawn: Option<Vec<String>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DrawBranch {
    pub owner: Target,
    pub filter: CardFilter,
    pub matched: Box<Rule>,
    pub unmatched: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DrawControl {
    pub owner: Target,
    pub blocked: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyEscape {
    pub owner: Target,
    pub row_player: Target,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HistoryCopy {
    pub owner: Target,
    pub cost: Quantity,
    pub target: Option<Target>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HpLossGuard {
    pub owner: Target,
    pub card: CardRef,
    pub count: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Orbs {
    pub op: String,
    pub owner: Target,
    #[serde(rename = "type")]
    pub orb_type: Option<String>,
    pub count: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PotionReward {
    pub owner: Target,
    pub count: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PowerChange {
    pub op: String,
    pub owner: Target,
    pub power: Box<Power>,
    pub amount: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunItemEffect {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunItemEffectTag>,
    pub op: String,
    pub amount: Option<Quantity>,
    pub filter: Option<CardFilter>,
    pub minimum: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunItemHandoff {
    pub owner: Target,
    pub effect: RunItemEffect,
    pub suspended_frames: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Scry {
    pub owner: Target,
    pub count: Quantity,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SelectedHitsModifiers {
    pub strength: i64,
    pub weak: bool,
    pub stance_bonus: i64,
    pub power_bonus: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SelectedHits {
    pub op: String,
    pub source: Target,
    pub target: Option<Target>,
    pub amounts: Vec<Quantity>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub damage_totals: BTreeMap<String, i64>,
    pub modifiers: Option<SelectedHitsModifiers>,
    #[serde(default, deserialize_with = "deserialize_null_default")]
    pub vulnerability: BTreeMap<String, bool>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Shivs {
    pub op: String,
    pub owner: Target,
    pub target: Option<Target>,
    pub count: Option<Quantity>,
    pub bonus_damage: Option<Quantity>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Shuffle {
    pub owner: Target,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct StanceChange {
    pub owner: Target,
    pub stance: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Summon {
    pub owner: Target,
    pub roster: Vec<EnemyDefinition>,
    pub count: Quantity,
    pub limit: Option<i64>,
    pub group: Option<String>,
    pub pool: Option<String>,
    pub placement: String,
    pub hidden_roster: bool,
    pub inherit_boss: bool,
    pub on_arrival: Option<Box<Rule>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TimedPower {
    pub owner: Target,
    pub power: Box<Power>,
    pub remaining: Quantity,
    pub activation: String,
    pub expiry: Option<Box<Rule>>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct VirtualAttack {
    pub op: String,
    pub owner: Target,
    pub body: Box<Rule>,
    pub history: Option<Box<Card>>,
}

// --- Modifier / descriptor structs embedded on Card, Power, Relic, Potion, Enemy ---

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardCost {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<CardCostTag>,
    pub minimum: Quantity,
    pub forced: Option<Quantity>,
    pub waived: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum CardCostSpec {
    XCost(CardCost),
    Fixed(Quantity),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardBonus {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<CardBonusTag>,
    pub filter: CardFilter,
    pub amount: Quantity,
    pub cost_requirement: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum CardPlayRuleCost {
    Keyword(String),
    Quantity(Quantity),
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum CardPlayRuleConsume {
    Count(i64),
    Keyword(String),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct CardPlayRule {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<CardPlayRuleTag>,
    pub filter: CardFilter,
    pub cost: CardPlayRuleCost,
    pub destination: String,
    pub consume: CardPlayRuleConsume,
    pub copies: i64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HitBonus {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<HitBonusTag>,
    pub condition: Condition,
    pub amount: Quantity,
    pub applies_to: String,
    pub binding: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OrbModifier {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<OrbModifierTag>,
    pub orb: String,
    pub timing: String,
    pub op: String,
    pub amount: Option<Quantity>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct HpLossCap {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<HpLossCapTag>,
    pub limit: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct AttackRetaliation {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<AttackRetaliationTag>,
    pub damage: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PowerRestriction {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<PowerRestrictionTag>,
    pub op: String,
    pub spend: i64,
    pub minimum_to_play: i64,
    pub exempt_tags: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DieControl {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<DieControlTag>,
    pub mode: String,
    pub delta: i64,
    pub max_uses: i64,
    pub condition: Condition,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyRecovery {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyRecoveryTag>,
    pub heal: Quantity,
    pub next_index: Option<i64>,
    pub strength: Option<Quantity>,
    pub clear: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyRegrowth {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyRegrowthTag>,
    pub group: String,
    pub hp: Quantity,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunItemHook {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunItemHookTag>,
    pub event: String,
    pub effects: Vec<Rule>,
}
