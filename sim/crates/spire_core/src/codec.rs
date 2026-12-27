//! Versioned canonical JSON codec matching `Spire.Codec` v1 (`sim/lib/spire/codec.ex`).
//!
//! Uses `schema_version: 1`, `kind`, and `payload` envelopes with `op` discriminators and no
//! `$struct`/`$tuple` wrappers.

use std::collections::{BTreeMap, BTreeSet};

use serde_json::{json, Map, Value};

use crate::ast::{
    AttackRetaliation, Autoplay, CardAttachment, CardBonus, CardCopy, CardCost, CardCostGrant,
    CardCostSpec, CardEconomy, CardFilter, CardHistory, CardMove, CardPlayRule,
    CardPlayRuleConsume, CardPlayRuleCost, CardRef, CardReplay, CardRetention, CardSupply,
    ChooseCards, ChooseEnemy, ChooseOption, ChoosePlayer, Condition, DefeatBonus, Deferred,
    DieAbilityCopy, DieControl, DrawAndPlay, DrawBranch, DrawControl, Effect, EffectTarget,
    EnemyEscape, EnemyRecovery, EnemyRegrowth, EnemySelection, FinishCard, FinishScry, HistoryCopy,
    HitBonus, HitTargets, HpLossCap, HpLossGuard, OrbModifier, Orbs, Poison, PotionReward,
    PowerChange, PowerRestriction, Program, Quantity, QuantityExpr, Rule, RunItemEffect,
    RunItemHandoff, RunItemHook, RuntimeRule, Scry, SelectedHits, SelectedHitsModifiers, Shivs,
    Shuffle, StanceChange, StructTag, Summon, Target, TimedPower, Trigger, Tuple, VirtualAttack,
};
use crate::catalog::{
    Card, Catalog, EncounterReward, EnemyDefinition, EnemyMove, EnemyPattern, OptionEncounter,
    Potion, Power, Relic, ResetRetention, RunEventDefinition, RunEventOption, RunEventRule,
};
use crate::eval::{
    CardTraits, CARD_FLAGS, CARD_KINDS, CARD_RARITIES, CARD_TAGS, PUBLIC_CARD_ZONES, QUANTITY_UNITS,
};
use crate::merchant::{Merchant, ShopAction, ShopItem, ShopOffer, ShopSource};
use crate::rng::Rng;
use crate::run::{ActKey, ActiveEncounterKind, Run, RunAction, RunPhase};
use crate::run_decks::{Character, DeckItem};
use crate::run_encounter_deck::RunEncounterDeck;
use crate::run_event::{EncounterCategoryShort, EventAction, EventPayment, RunEventState};
use crate::run_items::{
    EncounterRewardKind, OwnedRelic, PurchaseDeckKind, PurchaseItem, RelicSource, RunItemAction,
    RunItemDeckKind, RunItemPending, RunItems, RunOfferCardOp, RunOfferItem, RunQueueItem,
};
use crate::run_map::{ActRegion, RoomKind, RunMap, RunMapRoom, TokenColor};
use crate::run_rewards::{RevealedReward, RewardAction, RewardClaim, RewardKind, RunRewards};
use crate::state::{State, Zones};
use crate::types::{
    validate_die_control, Action, Actor, ActorRole, AttachmentPhase, CardAttachmentEntry,
    CardCompletion, CardCopyEntry, CardHistoryEntry, CardPlaySnapshot, ChoiceCandidate,
    ChooseEnemyTarget, Combat, CombatAction, CombatPhase, CombatStats, Die, EnemyDieIntent,
    EnemyLayout, EnemySelectionKind, EnemyTrack, EnemyTrackSelection, HpLossGuardEntry,
    PendingChoice, PendingReaction, PlayStackEntry, PotionInventory, PowerEntry,
    ReactionContinuation, ReactionState, Stance, SummonEntry, SummonPlacement, TurnStats,
};

pub const SCHEMA_VERSION: u64 = 1;

// --- Public encode / decode entrypoints ---

pub fn encode_rule(rule: &RuntimeRule) -> Result<String, String> {
    encode_envelope("rule", encode_runtime_rule(rule)?)
}

pub fn decode_rule(json_str: &str) -> Result<RuntimeRule, String> {
    let payload = decode_envelope(json_str, "rule")?;
    decode_runtime_rule(&payload)
}

pub fn encode_trigger(trigger: &Trigger) -> Result<String, String> {
    encode_envelope("trigger", encode_trigger_val(trigger)?)
}

pub fn decode_trigger(json_str: &str) -> Result<Trigger, String> {
    let payload = decode_envelope(json_str, "trigger")?;
    decode_trigger_val(&payload)
}

pub fn encode_enemy_pattern(pattern: &EnemyPattern) -> Result<String, String> {
    encode_envelope("enemy_pattern", encode_enemy_pattern_val(pattern)?)
}

pub fn decode_enemy_pattern(json_str: &str) -> Result<EnemyPattern, String> {
    let payload = decode_envelope(json_str, "enemy_pattern")?;
    decode_enemy_pattern_val(&payload)
}

pub fn encode_die_control(control: &DieControl) -> Result<String, String> {
    encode_envelope("die_control", encode_die_control_val(control)?)
}

pub fn decode_die_control(json_str: &str) -> Result<DieControl, String> {
    let payload = decode_envelope(json_str, "die_control")?;
    decode_die_control_val(&payload)
}

pub fn encode_potion(potion: &Potion) -> Result<String, String> {
    encode_envelope("potion", encode_potion_val(potion)?)
}

pub fn decode_potion(json_str: &str) -> Result<Potion, String> {
    let payload = decode_envelope(json_str, "potion")?;
    decode_potion_val(&payload)
}

pub fn encode_relic(relic: &Relic) -> Result<String, String> {
    encode_envelope("relic", encode_relic_val(relic)?)
}

pub fn decode_relic(json_str: &str) -> Result<Relic, String> {
    let payload = decode_envelope(json_str, "relic")?;
    decode_relic_val(&payload)
}

pub fn encode_card(card: &Card) -> Result<String, String> {
    encode_envelope("card", encode_card_val(card)?)
}

pub fn decode_card(json_str: &str) -> Result<Card, String> {
    let payload = decode_envelope(json_str, "card")?;
    decode_card_val(&payload)
}

pub fn encode_catalog(catalog: &Catalog) -> Result<String, String> {
    encode_envelope("catalog", encode_catalog_val(catalog)?)
}

pub fn decode_catalog(json_str: &str) -> Result<Catalog, String> {
    let payload = decode_envelope(json_str, "catalog")?;
    decode_catalog_val(&payload)
}

pub fn encode_action(action: &Action) -> Result<String, String> {
    encode_envelope("action", encode_action_val(action))
}

pub fn decode_action(json_str: &str) -> Result<Action, String> {
    let payload = decode_envelope(json_str, "action")?;
    decode_action_val(&payload)
}

pub fn encode_combat_action(action: &CombatAction) -> Result<String, String> {
    encode_envelope("combat_action", encode_combat_action_val(action)?)
}

pub fn decode_combat_action(json_str: &str) -> Result<CombatAction, String> {
    let payload = decode_envelope(json_str, "combat_action")?;
    decode_combat_action_val(&payload)
}

pub fn encode_state(state: &State) -> Result<String, String> {
    encode_envelope("state", encode_state_val(state)?)
}

pub fn decode_state(json_str: &str) -> Result<State, String> {
    let payload = decode_envelope(json_str, "state")?;
    decode_state_val(&payload)
}

pub fn encode_combat(combat: &Combat) -> Result<String, String> {
    encode_envelope("combat", encode_combat_val(combat)?)
}

pub fn decode_combat(json_str: &str) -> Result<Combat, String> {
    let payload = decode_envelope(json_str, "combat")?;
    decode_combat_val(&payload)
}

pub fn encode_run_item_action(action: &RunItemAction) -> Result<String, String> {
    encode_envelope("run_item_action", encode_run_item_action_val(action)?)
}

pub fn decode_run_item_action(json_str: &str) -> Result<RunItemAction, String> {
    let payload = decode_envelope(json_str, "run_item_action")?;
    decode_run_item_action_val(&payload)
}

pub fn encode_run_action(action: &RunAction) -> Result<String, String> {
    encode_envelope("run_action", encode_run_action_val(action)?)
}

pub fn decode_run_action(json_str: &str) -> Result<RunAction, String> {
    let payload = decode_envelope(json_str, "run_action")?;
    decode_run_action_val(&payload)
}

#[inline(never)]
pub fn encode_run_items(items: &RunItems) -> Result<String, String> {
    encode_envelope("run_items", encode_run_items_val(items)?)
}

#[inline(never)]
pub fn decode_run_items(json_str: &str) -> Result<RunItems, String> {
    let payload = decode_envelope(json_str, "run_items")?;
    decode_run_items_val(&payload)
}

#[inline(never)]
pub fn encode_run(run: &Run) -> Result<String, String> {
    encode_envelope("run", encode_run_val(run)?)
}

#[inline(never)]
pub fn decode_run(json_str: &str) -> Result<Run, String> {
    let payload = decode_envelope(json_str, "run")?;
    decode_run_val(&payload)
}

// --- Envelope helpers ---

fn encode_envelope(kind: &str, payload: Value) -> Result<String, String> {
    let doc = json!({
        "schema_version": SCHEMA_VERSION,
        "kind": kind,
        "payload": payload,
    });
    serde_json::to_string(&doc).map_err(|e| format!("json encode error: {e}"))
}

fn decode_envelope(json_str: &str, expected_kind: &str) -> Result<Value, String> {
    let doc: Value = serde_json::from_str(json_str).map_err(|e| format!("invalid json: {e}"))?;
    let obj = as_object(&doc)?;
    require_keys(obj, &["schema_version", "kind", "payload"])?;
    match obj.get("schema_version") {
        Some(Value::Number(n)) if n.as_u64() == Some(SCHEMA_VERSION) => {}
        _ => return Err("unsupported schema version or document kind".to_owned()),
    }
    if obj.get("kind").and_then(Value::as_str) != Some(expected_kind) {
        return Err("unsupported schema version or document kind".to_owned());
    }
    Ok(obj["payload"].clone())
}

fn wrap_envelope(kind: &str, payload: Value) -> Value {
    json!({
        "schema_version": SCHEMA_VERSION,
        "kind": kind,
        "payload": payload,
    })
}

fn unwrap_envelope<'a>(val: &'a Value, expected_kind: &str) -> Result<&'a Value, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["schema_version", "kind", "payload"])?;
    match obj.get("schema_version") {
        Some(Value::Number(n)) if n.as_u64() == Some(SCHEMA_VERSION) => {}
        _ => return Err("unsupported schema version or document kind".to_owned()),
    }
    if obj.get("kind").and_then(Value::as_str) != Some(expected_kind) {
        return Err("unsupported schema version or document kind".to_owned());
    }
    Ok(&obj["payload"])
}

// --- Validation & JSON extraction helpers ---

fn as_object(val: &Value) -> Result<&Map<String, Value>, String> {
    val.as_object()
        .ok_or_else(|| "expected JSON object".to_owned())
}

fn as_array(val: &Value) -> Result<&Vec<Value>, String> {
    val.as_array()
        .ok_or_else(|| "expected JSON array".to_owned())
}

fn as_str(val: &Value) -> Result<&str, String> {
    val.as_str()
        .ok_or_else(|| "expected JSON string".to_owned())
}

fn as_bool(val: &Value) -> Result<bool, String> {
    val.as_bool()
        .ok_or_else(|| "expected JSON boolean".to_owned())
}

fn as_i64(val: &Value) -> Result<i64, String> {
    val.as_i64()
        .ok_or_else(|| "expected JSON integer".to_owned())
}

fn as_nonneg_i64(val: &Value) -> Result<i64, String> {
    let n = as_i64(val)?;
    if n < 0 {
        return Err("expected a nonnegative integer".to_owned());
    }
    Ok(n)
}

fn as_nonneg_usize(val: &Value) -> Result<usize, String> {
    let n = as_nonneg_i64(val)?;
    usize::try_from(n).map_err(|_| "integer out of usize range".to_owned())
}

fn as_u64(val: &Value) -> Result<u64, String> {
    val.as_u64()
        .ok_or_else(|| "expected unsigned 64-bit integer".to_owned())
}

fn require_keys(obj: &Map<String, Value>, expected: &[&str]) -> Result<(), String> {
    let actual: BTreeSet<&str> = obj.keys().map(String::as_str).collect();
    let expected_set: BTreeSet<&str> = expected.iter().copied().collect();
    if actual != expected_set {
        return Err(format!(
            "missing or unexpected fields: expected {expected_set:?}, got {actual:?}"
        ));
    }
    Ok(())
}

fn ensure_enum(val: &str, allowed: &[&str]) -> Result<String, String> {
    if allowed.contains(&val) {
        Ok(val.to_owned())
    } else {
        Err(format!("unknown enum value: {val}"))
    }
}

fn opt_str(val: &Value) -> Result<Option<String>, String> {
    if val.is_null() {
        Ok(None)
    } else {
        Ok(Some(as_str(val)?.to_owned()))
    }
}

fn literal_q(unit: &str, val: i64) -> Value {
    json!({
        "op": "literal",
        "unit": unit,
        "value": val,
    })
}

fn decode_literal_q(val: &Value, expected_unit: &str) -> Result<i64, String> {
    let q = decode_quantity_val(val)?;
    if q.unit != expected_unit {
        return Err(format!(
            "expected literal quantity unit {expected_unit}, got {}",
            q.unit
        ));
    }
    match q.expression {
        QuantityExpr::Literal(n) => Ok(n),
        _ => Err("expected literal quantity".to_owned()),
    }
}

// --- Target & CardRef ---

fn encode_target(t: &Target) -> Value {
    match t {
        Target::Id(id) => Value::String(id.clone()),
        Target::Binding(name) => json!({ "binding": name }),
        Target::Event(name) => json!({ "event_binding": name }),
    }
}

fn decode_target(val: &Value) -> Result<Target, String> {
    if let Some(id) = val.as_str() {
        return Ok(Target::Id(id.to_owned()));
    }
    let obj = as_object(val)?;
    if obj.contains_key("event_binding") {
        require_keys(obj, &["event_binding"])?;
        let name = ensure_enum(as_str(&obj["event_binding"])?, &["actor", "target"])?;
        Ok(Target::Event(name))
    } else if obj.contains_key("binding") {
        require_keys(obj, &["binding"])?;
        let name = ensure_enum(
            as_str(&obj["binding"])?,
            &[
                "self",
                "target",
                "chosen_enemy",
                "chosen_player",
                "all_players",
                "row_player",
                "source_player",
            ],
        )?;
        Ok(Target::Binding(name))
    } else {
        Err("invalid target reference".to_owned())
    }
}

fn encode_card_ref(c: &CardRef) -> Value {
    match c {
        CardRef::Copy(copy) => Value::String(copy.clone()),
        CardRef::Binding(name) => json!({ "binding": name }),
    }
}

fn decode_card_ref(val: &Value) -> Result<CardRef, String> {
    if let Some(copy) = val.as_str() {
        return Ok(CardRef::Copy(copy.to_owned()));
    }
    let obj = as_object(val)?;
    require_keys(obj, &["binding"])?;
    let name = ensure_enum(as_str(&obj["binding"])?, &["source", "chosen", "drawn"])?;
    Ok(CardRef::Binding(name))
}

// --- CardFilter ---

fn encode_card_filter(f: &CardFilter) -> Value {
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
            "arguments": args.iter().map(encode_card_filter).collect::<Vec<_>>(),
        }),
        CardFilter::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(encode_card_filter).collect::<Vec<_>>(),
        }),
        CardFilter::Not(inner) => json!({
            "op": "not",
            "arguments": [encode_card_filter(inner)],
        }),
    }
}

fn decode_card_filter(val: &Value) -> Result<CardFilter, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("CardFilter missing op")?)?;
    match op {
        "flag" => {
            require_keys(obj, &["op", "flag", "value"])?;
            let flag = ensure_enum(as_str(&obj["flag"])?, &CARD_FLAGS)?;
            let value = as_bool(&obj["value"])?;
            Ok(CardFilter::Flag(flag, value))
        }
        "kind" => {
            require_keys(obj, &["op", "kind"])?;
            Ok(CardFilter::Kind(ensure_enum(
                as_str(&obj["kind"])?,
                &CARD_KINDS,
            )?))
        }
        "rarity" => {
            require_keys(obj, &["op", "rarity"])?;
            Ok(CardFilter::Rarity(ensure_enum(
                as_str(&obj["rarity"])?,
                &CARD_RARITIES,
            )?))
        }
        "tag" => {
            require_keys(obj, &["op", "tag"])?;
            Ok(CardFilter::Tag(ensure_enum(
                as_str(&obj["tag"])?,
                &CARD_TAGS,
            )?))
        }
        "all" | "any" => {
            require_keys(obj, &["op", "arguments"])?;
            let args = as_array(&obj["arguments"])?
                .iter()
                .map(decode_card_filter)
                .collect::<Result<Vec<_>, _>>()?;
            if op == "all" {
                Ok(CardFilter::All(args))
            } else {
                Ok(CardFilter::Any(args))
            }
        }
        "not" => {
            require_keys(obj, &["op", "arguments"])?;
            let args = as_array(&obj["arguments"])?;
            if args.len() != 1 {
                return Err("CardFilter not requires 1 argument".to_owned());
            }
            Ok(CardFilter::Not(Box::new(decode_card_filter(&args[0])?)))
        }
        other => Err(format!("unknown CardFilter op: {other}")),
    }
}

// --- EnemySelection ---

fn encode_enemy_selection(sel: &EnemySelection) -> Value {
    match sel.scope.as_str() {
        "all_enemies" => json!({ "scope": "all_enemies" }),
        "ally_in_row" => json!({
            "scope": "ally_in_row",
            "anchor": sel.anchor.as_ref().map(encode_target),
            "trait": sel.trait_name,
        }),
        _ => json!({
            "scope": sel.scope,
            "anchor": sel.anchor.as_ref().map(encode_target),
        }),
    }
}

fn decode_enemy_selection(val: &Value) -> Result<EnemySelection, String> {
    let obj = as_object(val)?;
    let scope = as_str(obj.get("scope").ok_or("EnemySelection missing scope")?)?;
    match scope {
        "all_enemies" => {
            require_keys(obj, &["scope"])?;
            Ok(EnemySelection {
                struct_tag: StructTag::default(),
                scope: scope.to_owned(),
                anchor: None,
                trait_name: None,
            })
        }
        "enemy_row" | "other_enemies" | "other_attacking_enemies" | "summoner" => {
            require_keys(obj, &["scope", "anchor"])?;
            Ok(EnemySelection {
                struct_tag: StructTag::default(),
                scope: scope.to_owned(),
                anchor: Some(decode_target(&obj["anchor"])?),
                trait_name: None,
            })
        }
        "ally_in_row" => {
            require_keys(obj, &["scope", "anchor", "trait"])?;
            let tr = ensure_enum(as_str(&obj["trait"])?, &["guarded_ally"])?;
            Ok(EnemySelection {
                struct_tag: StructTag::default(),
                scope: scope.to_owned(),
                anchor: Some(decode_target(&obj["anchor"])?),
                trait_name: Some(tr),
            })
        }
        _ => Err("invalid enemy set selector".to_owned()),
    }
}

// --- Quantity ---

fn encode_quantity_val(q: &Quantity) -> Result<Value, String> {
    let mut map = Map::new();
    map.insert("unit".to_owned(), Value::String(q.unit.clone()));
    match &q.expression {
        QuantityExpr::Literal(v) => {
            map.insert("op".to_owned(), json!("literal"));
            map.insert("value".to_owned(), json!(v));
        }
        QuantityExpr::Conditional(cond, yes, no) => {
            map.insert("op".to_owned(), json!("conditional"));
            map.insert("condition".to_owned(), encode_condition_val(cond)?);
            map.insert("yes".to_owned(), encode_quantity_val(yes)?);
            map.insert("no".to_owned(), encode_quantity_val(no)?);
        }
        QuantityExpr::CardCount(owner, zone, filter) => {
            map.insert("op".to_owned(), json!("card_count"));
            map.insert("owner".to_owned(), encode_target(owner));
            map.insert("zone".to_owned(), json!(zone));
            map.insert("filter".to_owned(), encode_card_filter(filter));
        }
        QuantityExpr::Resource(actor, resource) => {
            map.insert("op".to_owned(), json!("resource"));
            map.insert("actor".to_owned(), encode_target(actor));
            map.insert("resource".to_owned(), json!(resource));
        }
        QuantityExpr::CardBonus(owner, traits, fixed_zero) => {
            map.insert("op".to_owned(), json!("card_bonus"));
            map.insert("owner".to_owned(), encode_target(owner));
            map.insert("traits".to_owned(), traits.clone());
            map.insert("fixed_zero".to_owned(), json!(fixed_zero));
        }
        QuantityExpr::TurnStat(actor, field) => {
            map.insert("op".to_owned(), json!("turn_stat"));
            map.insert("actor".to_owned(), encode_target(actor));
            map.insert("field".to_owned(), json!(field));
        }
        QuantityExpr::CombatStat(actor, field) => {
            map.insert("op".to_owned(), json!("combat_stat"));
            map.insert("actor".to_owned(), encode_target(actor));
            map.insert("field".to_owned(), json!(field));
        }
        QuantityExpr::As(input) => {
            map.insert("op".to_owned(), json!("as"));
            map.insert("input".to_owned(), encode_quantity_val(input)?);
        }
        QuantityExpr::Add(left, right) => {
            map.insert("op".to_owned(), json!("add"));
            map.insert("left".to_owned(), encode_quantity_val(left)?);
            map.insert("right".to_owned(), encode_quantity_val(right)?);
        }
        QuantityExpr::Subtract(left, right) => {
            map.insert("op".to_owned(), json!("subtract"));
            map.insert("floor".to_owned(), json!(0));
            map.insert("left".to_owned(), encode_quantity_val(left)?);
            map.insert("right".to_owned(), encode_quantity_val(right)?);
        }
        QuantityExpr::Multiply(input, count) => {
            map.insert("op".to_owned(), json!("multiply"));
            map.insert("input".to_owned(), encode_quantity_val(input)?);
            map.insert("count".to_owned(), encode_quantity_val(count)?);
        }
        QuantityExpr::Scale(input, factor) => {
            map.insert("op".to_owned(), json!("scale"));
            map.insert("input".to_owned(), encode_quantity_val(input)?);
            map.insert("factor".to_owned(), json!(factor));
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
            map.insert("actor".to_owned(), encode_target(actor));
        }
        QuantityExpr::LivingSummons(actor) => {
            map.insert("op".to_owned(), json!("living_summons"));
            map.insert("actor".to_owned(), encode_target(actor));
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
    Ok(Value::Object(map))
}

fn decode_quantity_val(val: &Value) -> Result<Quantity, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("Quantity missing op")?)?;
    let unit = ensure_enum(
        as_str(obj.get("unit").ok_or("Quantity missing unit")?)?,
        &QUANTITY_UNITS,
    )?;

    let (expected_unit, expr) = match op {
        "literal" => {
            require_keys(obj, &["op", "unit", "value"])?;
            let n = as_nonneg_i64(&obj["value"])?;
            (unit.as_str(), QuantityExpr::Literal(n))
        }
        "conditional" => {
            require_keys(obj, &["op", "unit", "condition", "yes", "no"])?;
            let cond = decode_condition_val(&obj["condition"])?;
            let yes = decode_quantity_val(&obj["yes"])?;
            let no = decode_quantity_val(&obj["no"])?;
            if yes.unit != no.unit {
                return Err("conditional branch unit mismatch".to_owned());
            }
            if yes.unit != unit {
                return Err("inconsistent quantity unit".to_owned());
            }
            (
                unit.as_str(),
                QuantityExpr::Conditional(Box::new(cond), Box::new(yes), Box::new(no)),
            )
        }
        "event_amount" => {
            require_keys(obj, &["op", "unit"])?;
            (unit.as_str(), QuantityExpr::EventAmount)
        }
        "saved" => {
            require_keys(obj, &["op", "unit"])?;
            (unit.as_str(), QuantityExpr::Saved)
        }
        "selection_count" => {
            require_keys(obj, &["op", "unit"])?;
            ("count", QuantityExpr::SelectionCount)
        }
        "power" => {
            require_keys(obj, &["op", "unit", "resource"])?;
            let res = ensure_enum(as_str(&obj["resource"])?, &["stacks"])?;
            ("count", QuantityExpr::Power(res))
        }
        "intended_hits" => {
            require_keys(obj, &["op", "unit", "actor"])?;
            (
                "count",
                QuantityExpr::IntendedHits(decode_target(&obj["actor"])?),
            )
        }
        "living_summons" => {
            require_keys(obj, &["op", "unit", "actor"])?;
            (
                "count",
                QuantityExpr::LivingSummons(decode_target(&obj["actor"])?),
            )
        }
        "shared" => {
            require_keys(obj, &["op", "unit", "resource"])?;
            let res = ensure_enum(
                as_str(&obj["resource"])?,
                &[
                    "die_face",
                    "living_enemy_count",
                    "attacking_enemy_count",
                    "player_count",
                    "max_player_powers",
                ],
            )?;
            let u = if res == "die_face" {
                "die_face"
            } else {
                "count"
            };
            (u, QuantityExpr::Shared(res))
        }
        "played_card" => {
            require_keys(obj, &["op", "unit", "resource"])?;
            let res = ensure_enum(
                as_str(&obj["resource"])?,
                &["retained_last_turn", "x_energy", "manual_play"],
            )?;
            let u = if res == "x_energy" { "energy" } else { "count" };
            (u, QuantityExpr::PlayedCard(res))
        }
        "card_count" => {
            require_keys(obj, &["op", "unit", "owner", "zone", "filter"])?;
            let owner = decode_target(&obj["owner"])?;
            let zone = ensure_enum(as_str(&obj["zone"])?, &PUBLIC_CARD_ZONES)?;
            let filter = decode_card_filter(&obj["filter"])?;
            (
                "count",
                QuantityExpr::CardCount(owner, zone, Box::new(filter)),
            )
        }
        "resource" => {
            require_keys(obj, &["op", "unit", "actor", "resource"])?;
            let actor = decode_target(&obj["actor"])?;
            let res = as_str(&obj["resource"])?;
            let u = resource_unit(res)?;
            (u, QuantityExpr::Resource(actor, res.to_owned()))
        }
        "card_bonus" => {
            let mut normalized = obj.clone();
            if !normalized.contains_key("fixed_zero") {
                normalized.insert("fixed_zero".to_owned(), json!(false));
            }
            require_keys(
                &normalized,
                &["op", "unit", "owner", "traits", "fixed_zero"],
            )?;
            if unit != "damage" && unit != "block" {
                return Err("card_bonus unit must be damage or block".to_owned());
            }
            let owner = decode_target(&normalized["owner"])?;
            let traits: CardTraits = serde_json::from_value(normalized["traits"].clone())
                .map_err(|e| format!("invalid card_bonus traits: {e}"))?;
            traits.validate()?;
            let traits_val = serde_json::to_value(&traits)
                .map_err(|e| format!("serialize traits error: {e}"))?;
            let fixed_zero = as_bool(&normalized["fixed_zero"])?;
            (
                unit.as_str(),
                QuantityExpr::CardBonus(owner, traits_val, fixed_zero),
            )
        }
        "turn_stat" => {
            require_keys(obj, &["op", "unit", "actor", "field"])?;
            let actor = decode_target(&obj["actor"])?;
            let field = ensure_enum(
                as_str(&obj["field"])?,
                &[
                    "cards_played",
                    "attacks_played",
                    "skills_played",
                    "powers_played",
                    "manual_discards",
                    "discard_actions",
                    "cards_exhausted",
                    "cards_drawn",
                    "hits_dealt",
                    "stance_changes",
                    "leftover_block",
                ],
            )?;
            ("count", QuantityExpr::TurnStat(actor, field))
        }
        "combat_stat" => {
            require_keys(obj, &["op", "unit", "actor", "field"])?;
            let actor = decode_target(&obj["actor"])?;
            let field = ensure_enum(
                as_str(&obj["field"])?,
                &["hp_lost", "rounds_started", "shuffles"],
            )?;
            let u = if field == "hp_lost" { "hp" } else { "count" };
            (u, QuantityExpr::CombatStat(actor, field))
        }
        "as" => {
            require_keys(obj, &["op", "unit", "input"])?;
            let input = decode_quantity_val(&obj["input"])?;
            (unit.as_str(), QuantityExpr::As(Box::new(input)))
        }
        "add" => {
            require_keys(obj, &["op", "unit", "left", "right"])?;
            let left = decode_quantity_val(&obj["left"])?;
            let right = decode_quantity_val(&obj["right"])?;
            if left.unit != right.unit || left.unit != unit {
                return Err("inconsistent quantity unit".to_owned());
            }
            (
                unit.as_str(),
                QuantityExpr::Add(Box::new(left), Box::new(right)),
            )
        }
        "subtract" => {
            require_keys(obj, &["op", "unit", "floor", "left", "right"])?;
            if obj["floor"].as_i64() != Some(0) {
                return Err("subtraction requires zero floor".to_owned());
            }
            let left = decode_quantity_val(&obj["left"])?;
            let right = decode_quantity_val(&obj["right"])?;
            if left.unit != right.unit || left.unit != unit {
                return Err("inconsistent quantity unit".to_owned());
            }
            (
                unit.as_str(),
                QuantityExpr::Subtract(Box::new(left), Box::new(right)),
            )
        }
        "multiply" => {
            require_keys(obj, &["op", "unit", "input", "count"])?;
            let input = decode_quantity_val(&obj["input"])?;
            let count = decode_quantity_val(&obj["count"])?;
            if count.unit != "count" || input.unit != unit {
                return Err("inconsistent quantity unit".to_owned());
            }
            (
                unit.as_str(),
                QuantityExpr::Multiply(Box::new(input), Box::new(count)),
            )
        }
        "scale" => {
            require_keys(obj, &["op", "unit", "input", "factor"])?;
            let input = decode_quantity_val(&obj["input"])?;
            let factor = as_nonneg_i64(&obj["factor"])?;
            if input.unit != unit {
                return Err("inconsistent quantity unit".to_owned());
            }
            (unit.as_str(), QuantityExpr::Scale(Box::new(input), factor))
        }
        other => return Err(format!("unknown Quantity op: {other}")),
    };

    if expected_unit != unit {
        return Err("inconsistent quantity unit".to_owned());
    }

    Ok(Quantity {
        struct_tag: StructTag::default(),
        unit,
        expression: expr,
    })
}

fn resource_unit(res: &str) -> Result<&'static str, String> {
    match res {
        "hp" | "max_hp" | "hp_lost_this_turn" => Ok("hp"),
        "block" | "card_block_bonus" => Ok("block"),
        "energy" => Ok("energy"),
        "gold" => Ok("gold"),
        "strength" => Ok("strength"),
        "weak" => Ok("weak"),
        "vulnerable" => Ok("vulnerable"),
        "poison" => Ok("poison"),
        "shivs" | "miracles" | "hand_count" | "orb_count" | "lightning_count" | "frost_count"
        | "dark_count" | "orb_type_count" | "power_count" | "draw_count" | "discard_count"
        | "exhaust_count" => Ok("count"),
        other => Err(format!("unknown resource: {other}")),
    }
}

// --- Condition ---

fn encode_condition_val(cond: &Condition) -> Result<Value, String> {
    Ok(match cond {
        Condition::CardRetentionGranted(owner, card) => json!({
            "op": "card_retention_granted",
            "owner": encode_target(owner),
            "card": encode_card_ref(card),
        }),
        Condition::HistoryMatch(owner, cost, card) => json!({
            "op": "history_match",
            "owner": encode_target(owner),
            "cost": encode_quantity_val(cost)?,
            "current_card": card.as_ref().map(encode_card_ref),
            "scope": "any_player_this_turn",
            "cost_rules": "copying_player_current_cost",
        }),
        Condition::CardIn(owner, card, zone) => json!({
            "op": "card_in",
            "owner": encode_target(owner),
            "card": encode_card_ref(card),
            "zone": zone,
        }),
        Condition::StanceIs(owner, stance) => json!({
            "op": "stance_is",
            "owner": encode_target(owner),
            "stance": stance,
        }),
        Condition::DefeatedAlly(sel) => json!({
            "op": "defeated_ally",
            "selection": encode_enemy_selection(sel),
        }),
        Condition::DieRolled => json!({ "op": "die_rolled", "arguments": [] }),
        Condition::All(args) => json!({
            "op": "all",
            "arguments": args.iter().map(encode_condition_val).collect::<Result<Vec<_>, _>>()?,
        }),
        Condition::Any(args) => json!({
            "op": "any",
            "arguments": args.iter().map(encode_condition_val).collect::<Result<Vec<_>, _>>()?,
        }),
        Condition::Not(inner) => json!({
            "op": "not",
            "arguments": [encode_condition_val(inner)?],
        }),
        Condition::Eq(l, r) => json!({
            "op": "eq",
            "arguments": [encode_quantity_val(l)?, encode_quantity_val(r)?],
        }),
        Condition::Lt(l, r) => json!({
            "op": "lt",
            "arguments": [encode_quantity_val(l)?, encode_quantity_val(r)?],
        }),
        Condition::Lte(l, r) => json!({
            "op": "lte",
            "arguments": [encode_quantity_val(l)?, encode_quantity_val(r)?],
        }),
        Condition::Gt(l, r) => json!({
            "op": "gt",
            "arguments": [encode_quantity_val(l)?, encode_quantity_val(r)?],
        }),
        Condition::Gte(l, r) => json!({
            "op": "gte",
            "arguments": [encode_quantity_val(l)?, encode_quantity_val(r)?],
        }),
    })
}

fn decode_condition_val(val: &Value) -> Result<Condition, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("Condition missing op")?)?;
    match op {
        "history_match" => {
            require_keys(
                obj,
                &["op", "owner", "cost", "current_card", "scope", "cost_rules"],
            )?;
            if as_str(&obj["scope"])? != "any_player_this_turn"
                || as_str(&obj["cost_rules"])? != "copying_player_current_cost"
            {
                return Err("invalid history match policy".to_owned());
            }
            let owner = decode_target(&obj["owner"])?;
            let cost = decode_quantity_val(&obj["cost"])?;
            if cost.unit != "energy" {
                return Err("history_match cost must have energy unit".to_owned());
            }
            let card = if obj["current_card"].is_null() {
                None
            } else {
                Some(decode_card_ref(&obj["current_card"])?)
            };
            Ok(Condition::HistoryMatch(owner, cost, card))
        }
        "stance_is" => {
            require_keys(obj, &["op", "owner", "stance"])?;
            let owner = decode_target(&obj["owner"])?;
            let stance = ensure_enum(as_str(&obj["stance"])?, &["neutral", "calm", "wrath"])?;
            Ok(Condition::StanceIs(owner, stance))
        }
        "die_rolled" => {
            require_keys(obj, &["op", "arguments"])?;
            if !as_array(&obj["arguments"])?.is_empty() {
                return Err("die guard takes no arguments".to_owned());
            }
            Ok(Condition::DieRolled)
        }
        "card_retention_granted" => {
            require_keys(obj, &["op", "owner", "card"])?;
            Ok(Condition::CardRetentionGranted(
                decode_target(&obj["owner"])?,
                decode_card_ref(&obj["card"])?,
            ))
        }
        "defeated_ally" => {
            require_keys(obj, &["op", "selection"])?;
            let sel = decode_enemy_selection(&obj["selection"])?;
            if sel.scope != "ally_in_row" {
                return Err("defeated_ally requires ally_in_row selection".to_owned());
            }
            Ok(Condition::DefeatedAlly(sel))
        }
        "card_in" => {
            require_keys(obj, &["op", "owner", "card", "zone"])?;
            Ok(Condition::CardIn(
                decode_target(&obj["owner"])?,
                decode_card_ref(&obj["card"])?,
                ensure_enum(as_str(&obj["zone"])?, &PUBLIC_CARD_ZONES)?,
            ))
        }
        "all" | "any" => {
            require_keys(obj, &["op", "arguments"])?;
            let args = as_array(&obj["arguments"])?
                .iter()
                .map(decode_condition_val)
                .collect::<Result<Vec<_>, _>>()?;
            if op == "all" {
                Ok(Condition::All(args))
            } else {
                Ok(Condition::Any(args))
            }
        }
        "not" => {
            require_keys(obj, &["op", "arguments"])?;
            let args = as_array(&obj["arguments"])?;
            if args.len() != 1 {
                return Err("Condition not requires 1 argument".to_owned());
            }
            Ok(Condition::Not(Box::new(decode_condition_val(&args[0])?)))
        }
        "eq" | "lt" | "lte" | "gt" | "gte" => {
            require_keys(obj, &["op", "arguments"])?;
            let args = as_array(&obj["arguments"])?;
            if args.len() != 2 {
                return Err("comparison condition requires 2 arguments".to_owned());
            }
            let l = decode_quantity_val(&args[0])?;
            let r = decode_quantity_val(&args[1])?;
            if l.unit != r.unit {
                return Err("comparison quantities must have matching units".to_owned());
            }
            Ok(match op {
                "eq" => Condition::Eq(l, r),
                "lt" => Condition::Lt(l, r),
                "lte" => Condition::Lte(l, r),
                "gt" => Condition::Gt(l, r),
                _ => Condition::Gte(l, r),
            })
        }
        other => Err(format!("unknown Condition op: {other}")),
    }
}

// --- Trigger ---

fn encode_trigger_val(t: &Trigger) -> Result<Value, String> {
    Ok(json!({
        "event": t.event,
        "actor": t.actor.as_ref().map(encode_target),
        "actor_role": t.actor_role,
        "card": t.card.as_ref().map(encode_card_ref),
        "card_filter": t.card_filter.as_ref().map(encode_card_filter),
        "body": encode_rule_ref(&t.body)?,
        "condition": encode_condition_val(&t.condition)?,
        "resolution_condition": encode_condition_val(&t.resolution_condition)?,
        "max_per_turn": t.max_per_turn,
        "max_per_combat": t.max_per_combat,
    }))
}

const EVENT_TYPES: [&str; 39] = [
    "block_gained",
    "strength_gained",
    "stance_changed",
    "debuff_applied",
    "block_broken",
    "hp_lost",
    "damage_hp_lost",
    "actor_defeated",
    "hit_dealt",
    "hit_received",
    "hit_hp_lost",
    "hit_hp_damage_dealt",
    "attack_hit_hp_lost",
    "attack_hp_damage_dealt",
    "healed",
    "energy_gained",
    "card_drawn",
    "scry",
    "scry_discarded",
    "draw_pile_shuffled",
    "card_played",
    "attack_played",
    "skill_played",
    "power_played",
    "card_exhausted",
    "card_discarded",
    "manual_card_discarded",
    "discard_action",
    "card_moved",
    "card_turn_end",
    "turn_start",
    "turn_start_before_draw",
    "turn_end",
    "combat_start",
    "combat_end",
    "enemy_turn_start",
    "enemy_turn_end",
    "die_locked",
    "activate_item",
];

fn decode_trigger_val(val: &Value) -> Result<Trigger, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "event",
            "actor",
            "actor_role",
            "card",
            "card_filter",
            "body",
            "condition",
            "resolution_condition",
            "max_per_turn",
            "max_per_combat",
        ],
    )?;
    let event = ensure_enum(as_str(&obj["event"])?, &EVENT_TYPES)?;
    let actor = if obj["actor"].is_null() {
        None
    } else {
        let t = decode_target(&obj["actor"])?;
        if matches!(t, Target::Event(_)) {
            return Err("trigger actor cannot be an event binding".to_owned());
        }
        Some(t)
    };
    let actor_role = if obj["actor_role"].is_null() {
        None
    } else {
        Some(ensure_enum(
            as_str(&obj["actor_role"])?,
            &["player", "enemy"],
        )?)
    };
    let card = if obj["card"].is_null() {
        None
    } else {
        Some(decode_card_ref(&obj["card"])?)
    };
    let card_filter = if obj["card_filter"].is_null() {
        None
    } else {
        Some(decode_card_filter(&obj["card_filter"])?)
    };
    let max_per_turn = if obj["max_per_turn"].is_null() {
        None
    } else {
        let n = as_i64(&obj["max_per_turn"])?;
        if n <= 0 {
            return Err("max_per_turn must be positive".to_owned());
        }
        Some(n)
    };
    let max_per_combat = if obj["max_per_combat"].is_null() {
        None
    } else {
        let n = as_i64(&obj["max_per_combat"])?;
        if n <= 0 {
            return Err("max_per_combat must be positive".to_owned());
        }
        Some(n)
    };
    Ok(Trigger {
        struct_tag: StructTag::default(),
        event,
        body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
        actor,
        actor_role,
        card,
        card_filter,
        max_per_turn,
        max_per_combat,
        condition: decode_condition_val(&obj["condition"])?,
        resolution_condition: decode_condition_val(&obj["resolution_condition"])?,
    })
}

// --- Card, CardCost, Power, Relic, Potion, Enemy ---

fn encode_card_cost_spec(cost: &CardCostSpec) -> Result<Value, String> {
    match cost {
        CardCostSpec::Fixed(q) => encode_quantity_val(q),
        CardCostSpec::XCost(c) => Ok(json!({
            "op": "x_cost",
            "unit": "energy",
            "waived": c.waived,
            "minimum": encode_quantity_val(&c.minimum)?,
            "maximum": "available_energy_and_miracles",
            "free_play_x": literal_q("energy", 0),
            "discard_order": {
                "op": "fixed_sort_key",
                "key": literal_q("count", 11),
            }
        })),
    }
}

fn decode_card_cost_spec(val: &Value) -> Result<CardCostSpec, String> {
    let obj = as_object(val)?;
    if obj.get("op").and_then(Value::as_str) == Some("x_cost") {
        require_keys(
            obj,
            &[
                "op",
                "unit",
                "minimum",
                "maximum",
                "free_play_x",
                "discard_order",
                "waived",
            ],
        )?;
        let min_q = decode_quantity_val(&obj["minimum"])?;
        let min_val = match (&min_q.unit[..], &min_q.expression) {
            ("energy", QuantityExpr::Literal(n)) => *n,
            _ => return Err("X minimum must be literal Energy".to_owned()),
        };
        let waived = as_bool(&obj["waived"])?;
        if waived && min_val != 0 {
            return Err("invalid waived X cost".to_owned());
        }
        let spec = CardCostSpec::XCost(CardCost {
            struct_tag: StructTag::default(),
            minimum: min_q,
            forced: None,
            waived,
        });
        let expected = encode_card_cost_spec(&spec)?;
        if *val != expected {
            return Err("invalid X cost rules".to_owned());
        }
        Ok(spec)
    } else {
        Ok(CardCostSpec::Fixed(decode_quantity_val(val)?))
    }
}

fn encode_card_val(card: &Card) -> Result<Value, String> {
    Ok(json!({
        "key": card.key,
        "cost": encode_card_cost_spec(&card.cost)?,
        "printed_cost": card.printed_cost.as_ref().map(encode_card_cost_spec).transpose()?,
        "kind": card.kind,
        "body": encode_rule_ref(&card.body)?,
        "target": card.target,
        "destination": card.destination,
        "playable": card.playable,
        "copyable": card.copyable,
        "replayable": card.replayable,
        "copyable_by_history": card.copyable_by_history,
        "unplayable_destination": card.unplayable_destination,
        "play_condition": encode_condition_val(&card.play_condition)?,
        "retain": card.retain,
        "ethereal": card.ethereal,
        "exhaust_destination": card.exhaust_destination,
        "intrinsic": card.intrinsic.iter().map(encode_trigger_val).collect::<Result<Vec<_>, _>>()?,
        "on_scry_discard": card.on_scry_discard.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
        "on_draw": card.on_draw.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
        "upgrade": card.upgrade.as_ref().map(|c| encode_card_val(c)).transpose()?,
        "rarity": card.rarity,
        "character": card.character,
        "tags": card.tags,
        "contains_strike": card.contains_strike,
        "recoverable_from_exhaust": card.recoverable_from_exhaust,
        "purgeable": card.purgeable,
        "on_master_deck_remove": card.on_master_deck_remove.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
    }))
}

fn decode_card_val(val: &Value) -> Result<Card, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "key",
            "cost",
            "printed_cost",
            "kind",
            "body",
            "target",
            "destination",
            "playable",
            "copyable",
            "replayable",
            "copyable_by_history",
            "play_condition",
            "retain",
            "ethereal",
            "exhaust_destination",
            "unplayable_destination",
            "intrinsic",
            "on_scry_discard",
            "on_draw",
            "upgrade",
            "rarity",
            "character",
            "tags",
            "contains_strike",
            "recoverable_from_exhaust",
            "purgeable",
            "on_master_deck_remove",
        ],
    )?;

    let mut tags = as_array(&obj["tags"])?
        .iter()
        .map(|v| ensure_enum(as_str(v)?, &CARD_TAGS))
        .collect::<Result<Vec<_>, _>>()?;
    tags.sort();

    let card = Card {
        struct_tag: StructTag::default(),
        key: as_str(&obj["key"])?.to_owned(),
        cost: decode_card_cost_spec(&obj["cost"])?,
        printed_cost: if obj["printed_cost"].is_null() {
            None
        } else {
            Some(decode_card_cost_spec(&obj["printed_cost"])?)
        },
        kind: ensure_enum(as_str(&obj["kind"])?, &CARD_KINDS)?,
        body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
        upgrade: if obj["upgrade"].is_null() {
            None
        } else {
            Some(Box::new(decode_card_val(&obj["upgrade"])?))
        },
        rarity: if obj["rarity"].is_null() {
            None
        } else {
            Some(ensure_enum(as_str(&obj["rarity"])?, &CARD_RARITIES)?)
        },
        character: if obj["character"].is_null() {
            None
        } else {
            Some(ensure_enum(
                as_str(&obj["character"])?,
                &["ironclad", "silent", "defect", "watcher"],
            )?)
        },
        on_scry_discard: if obj["on_scry_discard"].is_null() {
            None
        } else {
            Some(Box::new(
                decode_runtime_rule(&obj["on_scry_discard"])?.into_rule(),
            ))
        },
        on_draw: if obj["on_draw"].is_null() {
            None
        } else {
            Some(Box::new(decode_runtime_rule(&obj["on_draw"])?.into_rule()))
        },
        on_master_deck_remove: if obj["on_master_deck_remove"].is_null() {
            None
        } else {
            Some(Box::new(
                decode_runtime_rule(&obj["on_master_deck_remove"])?.into_rule(),
            ))
        },
        target: ensure_enum(as_str(&obj["target"])?, &["none", "enemy"])?,
        destination: ensure_enum(
            as_str(&obj["destination"])?,
            &["discard", "exhaust", "powers", "draw"],
        )?,
        playable: as_bool(&obj["playable"])?,
        copyable: as_bool(&obj["copyable"])?,
        replayable: as_bool(&obj["replayable"])?,
        copyable_by_history: as_bool(&obj["copyable_by_history"])?,
        unplayable_destination: ensure_enum(
            as_str(&obj["unplayable_destination"])?,
            &["discard", "exhaust"],
        )?,
        play_condition: decode_condition_val(&obj["play_condition"])?,
        retain: as_bool(&obj["retain"])?,
        ethereal: as_bool(&obj["ethereal"])?,
        exhaust_destination: ensure_enum(
            as_str(&obj["exhaust_destination"])?,
            &["exhaust", "supply"],
        )?,
        intrinsic: as_array(&obj["intrinsic"])?
            .iter()
            .map(decode_trigger_val)
            .collect::<Result<Vec<_>, _>>()?,
        tags,
        contains_strike: as_bool(&obj["contains_strike"])?,
        recoverable_from_exhaust: as_bool(&obj["recoverable_from_exhaust"])?,
        purgeable: as_bool(&obj["purgeable"])?,
    };
    Catalog::validate_card(&card)?;
    Ok(card)
}

fn encode_catalog_val(catalog: &Catalog) -> Result<Value, String> {
    let mut defs = Map::new();
    for (id, card) in &catalog.definitions {
        defs.insert(id.clone(), encode_card_val(card)?);
    }
    Ok(json!({
        "definitions": Value::Object(defs),
        "copies": catalog.copies,
    }))
}

fn decode_catalog_val(val: &Value) -> Result<Catalog, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["definitions", "copies"])?;
    let defs_obj = as_object(&obj["definitions"])?;
    let mut cards = Vec::with_capacity(defs_obj.len());
    for (id, data) in defs_obj {
        let card = decode_card_val(data)?;
        if &card.key != id {
            return Err("definition key mismatch".to_owned());
        }
        cards.push(card);
    }
    let copies_obj = as_object(&obj["copies"])?;
    let mut copies = BTreeMap::new();
    for (copy, key_val) in copies_obj {
        copies.insert(copy.clone(), as_str(key_val)?.to_owned());
    }
    Catalog::new(cards, copies)
}

// --- Power & embedded descriptors ---

fn encode_power_val(p: &Power) -> Result<Value, String> {
    let mut map = Map::new();
    map.insert("key".to_owned(), json!(p.key));
    map.insert(
        "triggers".to_owned(),
        Value::Array(
            p.triggers
                .iter()
                .map(encode_trigger_val)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "active".to_owned(),
        match &p.active {
            Some(t) => encode_trigger_val(t)?,
            None => Value::Null,
        },
    );
    map.insert(
        "hp_loss_cap".to_owned(),
        match &p.hp_loss_cap {
            Some(cap) => encode_hp_loss_cap(cap)?,
            None => Value::Null,
        },
    );
    map.insert(
        "turn_bonuses".to_owned(),
        Value::Array(
            p.turn_bonuses
                .iter()
                .map(encode_quantity_val)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert("blocked_gains".to_owned(), json!(p.blocked_gains));
    map.insert(
        "reset_retention".to_owned(),
        Value::Array(
            p.reset_retention
                .iter()
                .map(encode_reset_retention)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "card_rules".to_owned(),
        Value::Array(
            p.card_rules
                .iter()
                .map(encode_card_play_rule)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "card_bonuses".to_owned(),
        Value::Array(
            p.card_bonuses
                .iter()
                .map(encode_card_bonus)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "hit_bonuses".to_owned(),
        Value::Array(
            p.hit_bonuses
                .iter()
                .map(encode_hit_bonus)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "orb_modifiers".to_owned(),
        Value::Array(
            p.orb_modifiers
                .iter()
                .map(encode_orb_modifier)
                .collect::<Result<Vec<_>, _>>()?,
        ),
    );
    map.insert(
        "card_block_bonus".to_owned(),
        match &p.card_block_bonus {
            Some(q) => encode_quantity_val(q)?,
            None => Value::Null,
        },
    );
    map.insert("stacking".to_owned(), json!(p.stacking));
    map.insert("trigger_resolution".to_owned(), json!(p.trigger_resolution));
    map.insert("duration".to_owned(), json!(p.duration));
    map.insert(
        "restriction".to_owned(),
        match &p.restriction {
            Some(r) => encode_power_restriction(r),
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
        map.insert("hp_floor".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(rec) = &p.enemy_recovery {
        map.insert("enemy_recovery".to_owned(), encode_enemy_recovery(rec)?);
    }
    if let Some(reg) = &p.regrowth {
        map.insert("regrowth".to_owned(), encode_enemy_regrowth(reg)?);
    }
    if let Some(q) = &p.escape_gold_cost {
        map.insert("escape_gold_cost".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(ret) = &p.attack_retaliation {
        map.insert(
            "attack_retaliation".to_owned(),
            encode_attack_retaliation(ret)?,
        );
    }
    if let Some(fr) = &p.facing_role {
        map.insert("facing_role".to_owned(), json!(fr));
    }
    if let Some(exp) = &p.expiry {
        map.insert("expiry".to_owned(), encode_rule_ref(exp)?);
    }
    if !p.death_arrival.is_empty() {
        map.insert(
            "death_arrival".to_owned(),
            Value::Array(
                p.death_arrival
                    .iter()
                    .map(encode_rule_ref)
                    .collect::<Result<Vec<_>, _>>()?,
            ),
        );
    }
    if let Some(q) = &p.incoming_hit_cap {
        map.insert("incoming_hit_cap".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(q) = &p.outgoing_damage_cap {
        map.insert("outgoing_damage_cap".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(q) = &p.incoming_hit_bonus {
        map.insert("incoming_hit_bonus".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(q) = &p.block_after_damage {
        map.insert("block_after_damage".to_owned(), encode_quantity_val(q)?);
    }
    if let Some(q) = &p.lethal_revival {
        map.insert("lethal_revival".to_owned(), encode_quantity_val(q)?);
    }

    Ok(Value::Object(map))
}

fn decode_power_val(val: &Value) -> Result<Power, String> {
    let mut obj = as_object(val)?.clone();
    let defaults: &[(&str, Value)] = &[
        ("orb_modifiers", json!([])),
        ("trigger_resolution", json!("scaled")),
        ("skip_end_turn_discard", json!(false)),
        ("lethal_revival", Value::Null),
        ("incoming_hit_cap", Value::Null),
        ("incoming_hit_bonus", Value::Null),
        ("block_after_damage", Value::Null),
        ("hp_floor", Value::Null),
        ("expiry", Value::Null),
        ("death_arrival", json!([])),
        ("enemy_recovery", Value::Null),
        ("regrowth", Value::Null),
        ("escape_gold_cost", Value::Null),
        ("attack_retaliation", Value::Null),
        ("facing_role", Value::Null),
        ("outgoing_damage_cap", Value::Null),
        ("turn_bonuses", json!([])),
        ("blocked_gains", json!([])),
    ];
    for (k, v) in defaults {
        if !obj.contains_key(*k) {
            obj.insert((*k).to_owned(), v.clone());
        }
    }
    require_keys(
        &obj,
        &[
            "key",
            "triggers",
            "max_stacks",
            "hit_bonuses",
            "orb_modifiers",
            "card_block_bonus",
            "card_bonuses",
            "active",
            "hp_loss_cap",
            "hp_floor",
            "incoming_hit_cap",
            "outgoing_damage_cap",
            "incoming_hit_bonus",
            "block_after_damage",
            "reset_retention",
            "turn_bonuses",
            "blocked_gains",
            "skip_end_turn_discard",
            "lethal_revival",
            "card_rules",
            "stacking",
            "trigger_resolution",
            "duration",
            "expiry",
            "death_arrival",
            "enemy_recovery",
            "regrowth",
            "escape_gold_cost",
            "attack_retaliation",
            "facing_role",
            "restriction",
        ],
    )?;

    let max_stacks = if obj["max_stacks"].is_null() {
        None
    } else {
        let limit = decode_literal_q(&obj["max_stacks"], "count")?;
        if limit <= 0 {
            return Err("Power maximum stacks must be a positive literal count".to_owned());
        }
        Some(limit)
    };

    let card_bonuses = as_array(&obj["card_bonuses"])?
        .iter()
        .map(|b| {
            let mut bobj = as_object(b)?.clone();
            if !bobj.contains_key("cost_requirement") {
                bobj.insert("cost_requirement".to_owned(), json!("any"));
            }
            require_keys(&bobj, &["filter", "amount", "cost_requirement"])?;
            let filter = decode_card_filter(&bobj["filter"])?;
            let amount = decode_quantity_val(&bobj["amount"])?;
            let req = ensure_enum(as_str(&bobj["cost_requirement"])?, &["any", "fixed_zero"])?;
            Ok::<_, String>(CardBonus {
                struct_tag: StructTag::default(),
                filter,
                amount,
                cost_requirement: req,
            })
        })
        .collect::<Result<Vec<_>, _>>()?;

    let mut blocked_gains = as_array(&obj["blocked_gains"])?
        .iter()
        .map(|v| ensure_enum(as_str(v)?, &["gold", "potions", "weak"]))
        .collect::<Result<Vec<_>, _>>()?;
    blocked_gains.sort();

    Ok(Power {
        struct_tag: StructTag::default(),
        key: as_str(&obj["key"])?.to_owned(),
        triggers: as_array(&obj["triggers"])?
            .iter()
            .map(decode_trigger_val)
            .collect::<Result<Vec<_>, _>>()?,
        max_stacks,
        hit_bonuses: as_array(&obj["hit_bonuses"])?
            .iter()
            .map(decode_hit_bonus)
            .collect::<Result<Vec<_>, _>>()?,
        orb_modifiers: as_array(&obj["orb_modifiers"])?
            .iter()
            .map(decode_orb_modifier)
            .collect::<Result<Vec<_>, _>>()?,
        card_block_bonus: if obj["card_block_bonus"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["card_block_bonus"])?)
        },
        card_bonuses,
        active: if obj["active"].is_null() {
            None
        } else {
            Some(decode_trigger_val(&obj["active"])?)
        },
        hp_loss_cap: if obj["hp_loss_cap"].is_null() {
            None
        } else {
            Some(decode_hp_loss_cap(&obj["hp_loss_cap"])?)
        },
        hp_floor: if obj["hp_floor"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["hp_floor"])?)
        },
        incoming_hit_cap: if obj["incoming_hit_cap"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["incoming_hit_cap"])?)
        },
        outgoing_damage_cap: if obj["outgoing_damage_cap"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["outgoing_damage_cap"])?)
        },
        incoming_hit_bonus: if obj["incoming_hit_bonus"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["incoming_hit_bonus"])?)
        },
        block_after_damage: if obj["block_after_damage"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["block_after_damage"])?)
        },
        reset_retention: as_array(&obj["reset_retention"])?
            .iter()
            .map(decode_reset_retention)
            .collect::<Result<Vec<_>, _>>()?,
        turn_bonuses: as_array(&obj["turn_bonuses"])?
            .iter()
            .map(decode_quantity_val)
            .collect::<Result<Vec<_>, _>>()?,
        blocked_gains,
        skip_end_turn_discard: as_bool(&obj["skip_end_turn_discard"])?,
        lethal_revival: if obj["lethal_revival"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["lethal_revival"])?)
        },
        card_rules: as_array(&obj["card_rules"])?
            .iter()
            .map(decode_card_play_rule)
            .collect::<Result<Vec<_>, _>>()?,
        stacking: ensure_enum(as_str(&obj["stacking"])?, &["add", "replace"])?,
        trigger_resolution: ensure_enum(
            as_str(&obj["trigger_resolution"])?,
            &["scaled", "per_stack"],
        )?,
        duration: ensure_enum(
            as_str(&obj["duration"])?,
            &[
                "combat",
                "end_turn",
                "next_turn",
                "after_reset",
                "attack_end",
                "enemy_action",
            ],
        )?,
        expiry: if obj["expiry"].is_null() {
            None
        } else {
            Some(Box::new(decode_runtime_rule(&obj["expiry"])?.into_rule()))
        },
        death_arrival: as_array(&obj["death_arrival"])?
            .iter()
            .map(|r| Ok(decode_runtime_rule(r)?.into_rule()))
            .collect::<Result<Vec<_>, String>>()?,
        enemy_recovery: if obj["enemy_recovery"].is_null() {
            None
        } else {
            Some(decode_enemy_recovery(&obj["enemy_recovery"])?)
        },
        regrowth: if obj["regrowth"].is_null() {
            None
        } else {
            Some(decode_enemy_regrowth(&obj["regrowth"])?)
        },
        escape_gold_cost: if obj["escape_gold_cost"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["escape_gold_cost"])?)
        },
        attack_retaliation: if obj["attack_retaliation"].is_null() {
            None
        } else {
            Some(decode_attack_retaliation(&obj["attack_retaliation"])?)
        },
        facing_role: if obj["facing_role"].is_null() {
            None
        } else {
            Some(ensure_enum(
                as_str(&obj["facing_role"])?,
                &["distinct_enemy_rows", "choose_player_row"],
            )?)
        },
        restriction: if obj["restriction"].is_null() {
            None
        } else {
            Some(decode_power_restriction(&obj["restriction"])?)
        },
    })
}

fn encode_reset_retention(r: &ResetRetention) -> Result<Value, String> {
    let (resource, amount) = match r {
        ResetRetention::Resource(res) => (
            res.clone(),
            Quantity {
                struct_tag: StructTag::default(),
                unit: res.clone(),
                expression: QuantityExpr::Resource(Target::Binding("self".to_owned()), res.clone()),
            },
        ),
        ResetRetention::Quantity(q) => (q.unit.clone(), q.clone()),
    };
    Ok(json!({
        "at": "turn_reset",
        "resource": resource,
        "amount": encode_quantity_val(&amount)?,
    }))
}

fn decode_reset_retention(val: &Value) -> Result<ResetRetention, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["at", "resource", "amount"])?;
    if as_str(&obj["at"])? != "turn_reset" {
        return Err("invalid turn-reset retention".to_owned());
    }
    let resource = ensure_enum(as_str(&obj["resource"])?, &["block", "energy"])?;
    let amount = decode_quantity_val(&obj["amount"])?;
    if amount.unit != resource {
        return Err("invalid turn-reset retention quantity".to_owned());
    }
    if let QuantityExpr::Resource(Target::Binding(b), res) = &amount.expression {
        if b == "self" && res == &resource {
            return Ok(ResetRetention::Resource(resource));
        }
    }
    Ok(ResetRetention::Quantity(amount))
}

fn encode_card_bonus(b: &CardBonus) -> Result<Value, String> {
    Ok(json!({
        "filter": encode_card_filter(&b.filter),
        "amount": encode_quantity_val(&b.amount)?,
        "cost_requirement": b.cost_requirement,
    }))
}

fn encode_card_play_rule(r: &CardPlayRule) -> Result<Value, String> {
    let cost = match &r.cost {
        CardPlayRuleCost::Keyword(k) => Value::String(k.clone()),
        CardPlayRuleCost::Quantity(q) => encode_quantity_val(q)?,
    };
    let consume = match &r.consume {
        CardPlayRuleConsume::Keyword(k) => Value::String(k.clone()),
        CardPlayRuleConsume::Count(n) => literal_q("count", *n),
    };
    Ok(json!({
        "filter": encode_card_filter(&r.filter),
        "cost": cost,
        "destination": r.destination,
        "consume": consume,
        "copies": literal_q("count", r.copies),
        "consume_at": "card_start",
    }))
}

fn decode_card_play_rule(val: &Value) -> Result<CardPlayRule, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "filter",
            "cost",
            "destination",
            "consume",
            "consume_at",
            "copies",
        ],
    )?;
    if as_str(&obj["consume_at"])? != "card_start" {
        return Err("invalid card-rule timing".to_owned());
    }
    let consume = match obj["consume"].as_str() {
        Some("all") => CardPlayRuleConsume::Keyword("all".to_owned()),
        Some(_) => return Err("invalid card-rule consume keyword".to_owned()),
        None => CardPlayRuleConsume::Count(decode_literal_q(&obj["consume"], "count")?),
    };
    let cost = match obj["cost"].as_str() {
        Some(mode) => CardPlayRuleCost::Keyword(ensure_enum(mode, &["free", "unchanged"])?),
        None => CardPlayRuleCost::Quantity(decode_quantity_val(&obj["cost"])?),
    };
    Ok(CardPlayRule {
        struct_tag: StructTag::default(),
        filter: decode_card_filter(&obj["filter"])?,
        cost,
        destination: ensure_enum(as_str(&obj["destination"])?, &["exhaust", "unchanged"])?,
        consume,
        copies: decode_literal_q(&obj["copies"], "count")?,
    })
}

fn encode_hit_bonus(b: &HitBonus) -> Result<Value, String> {
    let mut map = Map::new();
    map.insert("op".to_owned(), json!("hit_bonus"));
    map.insert("applies_to".to_owned(), json!(b.applies_to));
    map.insert("condition".to_owned(), encode_condition_val(&b.condition)?);
    map.insert("amount".to_owned(), encode_quantity_val(&b.amount)?);
    if b.binding != "owner" {
        map.insert("binding".to_owned(), json!(b.binding));
    }
    Ok(Value::Object(map))
}

fn decode_hit_bonus(val: &Value) -> Result<HitBonus, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("binding") {
        obj.insert("binding".to_owned(), json!("owner"));
    }
    require_keys(
        &obj,
        &["op", "applies_to", "condition", "amount", "binding"],
    )?;
    if as_str(&obj["op"])? != "hit_bonus" {
        return Err("invalid hit bonus op".to_owned());
    }
    Ok(HitBonus {
        struct_tag: StructTag::default(),
        condition: decode_condition_val(&obj["condition"])?,
        amount: decode_quantity_val(&obj["amount"])?,
        applies_to: ensure_enum(as_str(&obj["applies_to"])?, &["all_hits", "shiv_token"])?,
        binding: ensure_enum(as_str(&obj["binding"])?, &["owner", "target"])?,
    })
}

fn encode_orb_modifier(m: &OrbModifier) -> Result<Value, String> {
    Ok(json!({
        "orb": m.orb,
        "timing": m.timing,
        "op": m.op,
        "amount": m.amount.as_ref().map(encode_quantity_val).transpose()?,
    }))
}

fn decode_orb_modifier(val: &Value) -> Result<OrbModifier, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["orb", "timing", "op", "amount"])?;
    let orb = ensure_enum(as_str(&obj["orb"])?, &["all", "dark", "frost", "lightning"])?;
    let op = as_str(&obj["op"])?;
    let timing = as_str(&obj["timing"])?;
    match (op, timing, obj["amount"].is_null()) {
        ("chosen_row", "both", true) => {
            if orb != "lightning" && orb != "dark" {
                return Err("chosen_row orb modifier requires lightning or dark".to_owned());
            }
            Ok(OrbModifier {
                struct_tag: StructTag::default(),
                orb,
                timing: "both".to_owned(),
                op: "chosen_row".to_owned(),
                amount: None,
            })
        }
        ("bonus", _, false) => {
            let t = ensure_enum(timing, &["passive", "evoke"])?;
            let q = decode_quantity_val(&obj["amount"])?;
            Ok(OrbModifier {
                struct_tag: StructTag::default(),
                orb,
                timing: t,
                op: "bonus".to_owned(),
                amount: Some(q),
            })
        }
        _ => Err("invalid Orb modifier".to_owned()),
    }
}

fn encode_hp_loss_cap(cap: &HpLossCap) -> Result<Value, String> {
    Ok(json!({
        "op": "hp_loss_cap",
        "limit": encode_quantity_val(&cap.limit)?,
        "scope": "until_next_turn",
        "accounts_for": "hp_lost_this_turn",
        "reapplication": "tighten_remaining",
        "protects": ["damage", "direct_hp_loss"],
    }))
}

fn decode_hp_loss_cap(val: &Value) -> Result<HpLossCap, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "op",
            "limit",
            "scope",
            "accounts_for",
            "reapplication",
            "protects",
        ],
    )?;
    let limit = decode_quantity_val(&obj["limit"])?;
    if limit.unit != "hp" {
        return Err("hp_loss_cap limit must have hp unit".to_owned());
    }
    let cap = HpLossCap {
        struct_tag: StructTag::default(),
        limit,
    };
    let expected = encode_hp_loss_cap(&cap)?;
    let mut alt = expected.clone();
    if let Some(m) = alt.as_object_mut() {
        m.insert("reapplication".to_owned(), json!("preserve_remaining"));
    }
    if *val != expected && *val != alt {
        return Err("invalid HP-loss cap rules".to_owned());
    }
    Ok(cap)
}

fn encode_attack_retaliation(ret: &AttackRetaliation) -> Result<Value, String> {
    Ok(json!({
        "damage": encode_quantity_val(&ret.damage)?,
        "timing": "attack_played",
        "scope": "targeted_once",
        "requires_ongoing_combat": true,
    }))
}

fn decode_attack_retaliation(val: &Value) -> Result<AttackRetaliation, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &["damage", "timing", "scope", "requires_ongoing_combat"],
    )?;
    if as_str(&obj["timing"])? != "attack_played"
        || as_str(&obj["scope"])? != "targeted_once"
        || !as_bool(&obj["requires_ongoing_combat"])?
    {
        return Err("invalid Attack retaliation policy".to_owned());
    }
    let damage = decode_quantity_val(&obj["damage"])?;
    if damage.unit != "damage" {
        return Err("attack_retaliation damage must have damage unit".to_owned());
    }
    Ok(AttackRetaliation {
        struct_tag: StructTag::default(),
        damage,
    })
}

fn encode_enemy_regrowth(reg: &EnemyRegrowth) -> Result<Value, String> {
    Ok(json!({
        "group": reg.group,
        "hp": encode_quantity_val(&reg.hp)?,
        "condition": "living_same_group",
        "timing": "round_start",
    }))
}

fn decode_enemy_regrowth(val: &Value) -> Result<EnemyRegrowth, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["group", "hp", "condition", "timing"])?;
    if as_str(&obj["condition"])? != "living_same_group" || as_str(&obj["timing"])? != "round_start"
    {
        return Err("invalid regrowth condition".to_owned());
    }
    let hp = decode_quantity_val(&obj["hp"])?;
    if hp.unit != "hp" {
        return Err("regrowth hp must have hp unit".to_owned());
    }
    Ok(EnemyRegrowth {
        struct_tag: StructTag::default(),
        group: as_str(&obj["group"])?.to_owned(),
        hp,
    })
}

fn encode_enemy_recovery(rec: &EnemyRecovery) -> Result<Value, String> {
    Ok(json!({
        "heal": encode_quantity_val(&rec.heal)?,
        "next_index": rec.next_index,
        "strength": rec.strength.as_ref().map(encode_quantity_val).transpose()?,
        "clear": rec.clear,
    }))
}

fn decode_enemy_recovery(val: &Value) -> Result<EnemyRecovery, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["heal", "next_index", "strength", "clear"])?;
    let heal = decode_quantity_val(&obj["heal"])?;
    if heal.unit != "hp" {
        return Err("enemy_recovery heal must have hp unit".to_owned());
    }
    let next_index = if obj["next_index"].is_null() {
        None
    } else {
        Some(as_nonneg_i64(&obj["next_index"])?)
    };
    let strength = if obj["strength"].is_null() {
        None
    } else {
        let s = decode_quantity_val(&obj["strength"])?;
        if s.unit != "strength" {
            return Err("enemy_recovery strength must have strength unit".to_owned());
        }
        Some(s)
    };
    let clear = as_array(&obj["clear"])?
        .iter()
        .map(|v| ensure_enum(as_str(v)?, &["weak", "vulnerable"]))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(EnemyRecovery {
        struct_tag: StructTag::default(),
        heal,
        next_index,
        strength,
        clear,
    })
}

fn encode_power_restriction(r: &PowerRestriction) -> Value {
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

fn decode_power_restriction(val: &Value) -> Result<PowerRestriction, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("PowerRestriction missing op")?)?;
    match op {
        "block_card_play" => {
            require_keys(obj, &["op"])?;
            Ok(PowerRestriction {
                struct_tag: StructTag::default(),
                op: "block_card_play".to_owned(),
                spend: 1,
                minimum_to_play: 1,
                exempt_tags: Vec::new(),
            })
        }
        "card_play_budget" => {
            require_keys(
                obj,
                &[
                    "op",
                    "resource",
                    "spend",
                    "minimum_to_play",
                    "consume_at",
                    "exempt_tags",
                ],
            )?;
            if as_str(&obj["resource"])? != "card_plays_remaining"
                || as_str(&obj["consume_at"])? != "card_start"
            {
                return Err("invalid card-play budget rules".to_owned());
            }
            let spend = decode_literal_q(&obj["spend"], "count")?;
            let minimum_to_play = decode_literal_q(&obj["minimum_to_play"], "count")?;
            if spend <= 0 || minimum_to_play < spend {
                return Err("invalid Power restriction bounds".to_owned());
            }
            let exempt_tags = as_array(&obj["exempt_tags"])?
                .iter()
                .map(|v| ensure_enum(as_str(v)?, &CARD_TAGS))
                .collect::<Result<Vec<_>, _>>()?;
            Ok(PowerRestriction {
                struct_tag: StructTag::default(),
                op: "card_play_budget".to_owned(),
                spend,
                minimum_to_play,
                exempt_tags,
            })
        }
        _ => Err("invalid Power restriction".to_owned()),
    }
}

fn encode_die_control_val(c: &DieControl) -> Result<Value, String> {
    Ok(json!({
        "mode": c.mode,
        "delta": c.delta,
        "max_uses": c.max_uses,
        "condition": encode_condition_val(&c.condition)?,
    }))
}

fn decode_die_control_val(val: &Value) -> Result<DieControl, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["mode", "delta", "max_uses", "condition"])?;
    let control = DieControl {
        struct_tag: StructTag::default(),
        mode: ensure_enum(as_str(&obj["mode"])?, &["adjust", "reroll", "select"])?,
        delta: as_i64(&obj["delta"])?,
        max_uses: as_i64(&obj["max_uses"])?,
        condition: decode_condition_val(&obj["condition"])?,
    };
    validate_die_control(&control)?;
    Ok(control)
}

fn encode_potion_val(p: &Potion) -> Result<Value, String> {
    Ok(json!({
        "key": p.key,
        "body": p.body.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
        "outside_combat": p.outside_combat,
        "price": p.price.as_ref().map(encode_quantity_val).transpose()?,
        "lethal_revival": p.lethal_revival.as_ref().map(encode_quantity_val).transpose()?,
        "die_control": p.die_control.as_ref().map(encode_die_control_val).transpose()?,
    }))
}

fn decode_potion_val(val: &Value) -> Result<Potion, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("die_control") {
        obj.insert("die_control".to_owned(), Value::Null);
    }
    if !obj.contains_key("outside_combat") {
        obj.insert("outside_combat".to_owned(), json!(false));
    }
    if !obj.contains_key("price") {
        obj.insert("price".to_owned(), Value::Null);
    }
    require_keys(
        &obj,
        &[
            "key",
            "body",
            "lethal_revival",
            "die_control",
            "outside_combat",
            "price",
        ],
    )?;
    let key = as_str(&obj["key"])?.to_owned();
    if key.is_empty() {
        return Err("invalid potion key".to_owned());
    }
    Ok(Potion {
        struct_tag: StructTag::default(),
        key,
        body: if obj["body"].is_null() {
            None
        } else {
            Some(Box::new(decode_runtime_rule(&obj["body"])?.into_rule()))
        },
        lethal_revival: if obj["lethal_revival"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["lethal_revival"])?)
        },
        die_control: if obj["die_control"].is_null() {
            None
        } else {
            Some(decode_die_control_val(&obj["die_control"])?)
        },
        price: if obj["price"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["price"])?)
        },
        outside_combat: as_bool(&obj["outside_combat"])?,
    })
}

fn encode_run_item_effect_val(e: &RunItemEffect) -> Result<Value, String> {
    Ok(json!({
        "op": e.op,
        "amount": e.amount.as_ref().map(encode_quantity_val).transpose()?,
        "filter": e.filter.as_ref().map(encode_card_filter),
        "minimum": literal_q("count", e.minimum),
    }))
}

const RUN_ITEM_EFFECT_OPS: [&str; 17] = [
    "remove_cards",
    "upgrade_cards",
    "transform_cards",
    "upgrade_first",
    "normal_packs",
    "rare_offer",
    "relic_offer",
    "colorless_offer",
    "boss_offer",
    "gain_curses",
    "gold_offer",
    "block_rest",
    "block_smith",
    "block_curses",
    "redraw_for_purchase",
    "ignore_paths",
    "set_max_hp",
];

fn decode_run_item_effect_val(val: &Value) -> Result<RunItemEffect, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["op", "amount", "filter", "minimum"])?;
    let mut allowed: Vec<&str> = RUN_ITEM_EFFECT_OPS.to_vec();
    allowed.extend(["jump_rooms", "upgrade_obtained", "courier"]);
    let op = ensure_enum(as_str(&obj["op"])?, &allowed)?;
    let minimum = decode_literal_q(&obj["minimum"], "count")?;
    let amount = if obj["amount"].is_null() {
        None
    } else {
        Some(decode_quantity_val(&obj["amount"])?)
    };
    let filter = if obj["filter"].is_null() {
        None
    } else {
        Some(decode_card_filter(&obj["filter"])?)
    };
    Ok(RunItemEffect {
        struct_tag: StructTag::default(),
        op,
        amount,
        filter,
        minimum,
    })
}

fn encode_relic_val(r: &Relic) -> Result<Value, String> {
    let hooks = r
        .run_hooks
        .iter()
        .map(|h| {
            let effects = h
                .effects
                .iter()
                .map(encode_rule_ref)
                .collect::<Result<Vec<_>, _>>()?;
            Ok::<_, String>(json!({
                "event": h.event,
                "effects": effects,
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;

    Ok(json!({
        "key": r.key,
        "abilities": encode_power_val(&r.abilities)?,
        "run_hooks": hooks,
        "price": r.price.as_ref().map(encode_quantity_val).transpose()?,
        "charges": r.charges.as_ref().map(encode_quantity_val).transpose()?,
        "consume_on": r.consume_on,
        "payment": r.payment,
        "inventory_marker": r.inventory_marker,
        "orb_board": r.orb_board,
        "stored_resource": r.stored_resource,
        "die_control": r.die_control.as_ref().map(encode_die_control_val).transpose()?,
    }))
}

fn decode_relic_val(val: &Value) -> Result<Relic, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "key",
            "abilities",
            "run_hooks",
            "price",
            "charges",
            "consume_on",
            "payment",
            "inventory_marker",
            "orb_board",
            "stored_resource",
            "die_control",
        ],
    )?;
    let key = as_str(&obj["key"])?.to_owned();
    if key.is_empty() {
        return Err("invalid relic key".to_owned());
    }
    let hooks = as_array(&obj["run_hooks"])?
        .iter()
        .map(|h| {
            let hobj = as_object(h)?;
            require_keys(hobj, &["event", "effects"])?;
            let event = ensure_enum(
                as_str(&hobj["event"])?,
                &[
                    "equip",
                    "manual",
                    "rest",
                    "event_entered",
                    "passive",
                    "move",
                    "after_relic_offers",
                ],
            )?;
            let effects = as_array(&hobj["effects"])?
                .iter()
                .map(|eff| {
                    if as_object(eff)?.contains_key("minimum") {
                        Ok(Rule::RunItemEffect(decode_run_item_effect_val(eff)?))
                    } else {
                        Ok(decode_runtime_rule(eff)?.into_rule())
                    }
                })
                .collect::<Result<Vec<_>, String>>()?;
            Ok::<_, String>(RunItemHook {
                struct_tag: StructTag::default(),
                event,
                effects,
            })
        })
        .collect::<Result<Vec<_>, _>>()?;

    Ok(Relic {
        struct_tag: StructTag::default(),
        key,
        abilities: decode_power_val(&obj["abilities"])?,
        die_control: if obj["die_control"].is_null() {
            None
        } else {
            Some(decode_die_control_val(&obj["die_control"])?)
        },
        orb_board: if obj["orb_board"].is_null() {
            None
        } else {
            Some(ensure_enum(as_str(&obj["orb_board"])?, &["prismatic"])?)
        },
        stored_resource: if obj["stored_resource"].is_null() {
            None
        } else {
            Some(ensure_enum(
                as_str(&obj["stored_resource"])?,
                &["shivs", "miracles"],
            )?)
        },
        price: if obj["price"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["price"])?)
        },
        charges: if obj["charges"].is_null() {
            None
        } else {
            Some(decode_quantity_val(&obj["charges"])?)
        },
        consume_on: if obj["consume_on"].is_null() {
            None
        } else {
            Some(ensure_enum(
                as_str(&obj["consume_on"])?,
                &["equip", "manual", "depletion"],
            )?)
        },
        payment: as_bool(&obj["payment"])?,
        run_hooks: hooks,
        inventory_marker: as_bool(&obj["inventory_marker"])?,
    })
}

fn encode_enemy_definition_val(def: &EnemyDefinition) -> Result<Value, String> {
    Ok(json!({
        "key": def.key,
        "hp": def.hp,
        "pattern": encode_enemy_pattern_val(&def.pattern)?,
        "traits": def.traits,
    }))
}

fn decode_enemy_definition_val(val: &Value) -> Result<EnemyDefinition, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("traits") {
        obj.insert("traits".to_owned(), json!([]));
    }
    require_keys(&obj, &["key", "hp", "pattern", "traits"])?;
    let traits = as_array(&obj["traits"])?
        .iter()
        .map(|v| ensure_enum(as_str(v)?, &["guarded_ally"]))
        .collect::<Result<Vec<_>, _>>()?;
    let hp = as_i64(&obj["hp"])?;
    if hp <= 0 {
        return Err("enemy HP must be positive".to_owned());
    }
    Ok(EnemyDefinition {
        struct_tag: StructTag::default(),
        key: as_str(&obj["key"])?.to_owned(),
        hp,
        pattern: decode_enemy_pattern_val(&obj["pattern"])?,
        traits,
    })
}

fn encode_enemy_pattern_val(p: &EnemyPattern) -> Result<Value, String> {
    Ok(json!({
        "script": p.script.iter().map(encode_enemy_move_val).collect::<Result<Vec<_>, _>>()?,
        "die_moves": p.die_moves.iter().map(encode_enemy_move_val).collect::<Result<Vec<_>, _>>()?,
        "loop_start": p.loop_start,
        "setup": encode_rule_ref(&p.setup)?,
    }))
}

fn decode_enemy_pattern_val(val: &Value) -> Result<EnemyPattern, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["script", "die_moves", "loop_start", "setup"])?;
    Ok(EnemyPattern {
        struct_tag: StructTag::default(),
        script: as_array(&obj["script"])?
            .iter()
            .map(decode_enemy_move_val)
            .collect::<Result<Vec<_>, _>>()?,
        die_moves: as_array(&obj["die_moves"])?
            .iter()
            .map(decode_enemy_move_val)
            .collect::<Result<Vec<_>, _>>()?,
        loop_start: if obj["loop_start"].is_null() {
            None
        } else {
            Some(as_nonneg_i64(&obj["loop_start"])?)
        },
        setup: Box::new(decode_runtime_rule(&obj["setup"])?.into_rule()),
    })
}

fn encode_enemy_move_val(m: &EnemyMove) -> Result<Value, String> {
    let branches = m
        .branches
        .iter()
        .map(|Tuple { items: (cond, idx) }| {
            Ok::<_, String>(json!({
                "condition": encode_condition_val(cond)?,
                "next_index": idx,
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "body": encode_rule_ref(&m.body)?,
        "faces": m.faces,
        "intent": encode_rule_ref(&m.intent)?,
        "facing": m.facing.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
        "sleep_until": m.sleep_until.as_ref().map(encode_condition_val).transpose()?,
        "next_index": m.next_index,
        "acts_last": m.acts_last,
        "branches": branches,
    }))
}

fn decode_enemy_move_val(val: &Value) -> Result<EnemyMove, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("facing") {
        obj.insert("facing".to_owned(), Value::Null);
    }
    if !obj.contains_key("sleep_until") {
        obj.insert("sleep_until".to_owned(), Value::Null);
    }
    require_keys(
        &obj,
        &[
            "body",
            "intent",
            "faces",
            "next_index",
            "branches",
            "acts_last",
            "facing",
            "sleep_until",
        ],
    )?;
    let branches = as_array(&obj["branches"])?
        .iter()
        .map(|b| {
            let bobj = as_object(b)?;
            require_keys(bobj, &["condition", "next_index"])?;
            Ok::<_, String>(Tuple {
                items: (
                    decode_condition_val(&bobj["condition"])?,
                    as_nonneg_i64(&bobj["next_index"])?,
                ),
            })
        })
        .collect::<Result<Vec<_>, _>>()?;
    let faces = as_array(&obj["faces"])?
        .iter()
        .map(|f| {
            let n = as_i64(f)?;
            if !(1..=6).contains(&n) {
                return Err("enemy move face must be in 1..=6".to_owned());
            }
            Ok(n)
        })
        .collect::<Result<Vec<_>, _>>()?;
    Ok(EnemyMove {
        struct_tag: StructTag::default(),
        body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
        next_index: if obj["next_index"].is_null() {
            None
        } else {
            Some(as_nonneg_i64(&obj["next_index"])?)
        },
        facing: if obj["facing"].is_null() {
            None
        } else {
            Some(Box::new(decode_runtime_rule(&obj["facing"])?.into_rule()))
        },
        sleep_until: if obj["sleep_until"].is_null() {
            None
        } else {
            Some(decode_condition_val(&obj["sleep_until"])?)
        },
        faces,
        intent: Box::new(decode_runtime_rule(&obj["intent"])?.into_rule()),
        branches,
        acts_last: as_bool(&obj["acts_last"])?,
    })
}

// --- RuntimeRule / Rule encoding & decoding ---

fn encode_rule_ref(rule: &Rule) -> Result<Value, String> {
    match rule {
        Rule::Runtime(r) => encode_runtime_rule(r),
        other => encode_ast_rule(other),
    }
}

fn encode_runtime_rule(rule: &RuntimeRule) -> Result<Value, String> {
    match rule {
        RuntimeRule::Ast(r) => encode_rule_ref(r),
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
                "owner": encode_target(&c.owner),
                "copy": c.copy.as_ref().map(encode_card_ref),
                "kind": c.kind,
            })),
            "play_history_card_copy" => Ok(json!({
                "op": "play_history_card_copy",
                "owner": encode_target(&c.owner),
                "history_id": c.history,
                "target": c.target.as_ref().map(encode_target),
                "x_energy": c.x_energy.as_ref().map(encode_quantity_val).transpose()?,
                "retained_last_turn": c.retained_last_turn.as_ref().map(encode_quantity_val).transpose()?,
                "eligibility": c.eligibility.as_ref().map(encode_card_filter),
                "energy_cost": "free",
                "cleanup": "vanish",
                "copies_cannot_be_copied": true,
            })),
            "play_card_copy" => Ok(json!({
                "op": "play_card_copy",
                "owner": encode_target(&c.owner),
                "source": c.source.as_ref().map(encode_card_ref),
                "target": c.target.as_ref().map(encode_target),
                "x_energy": c.x_energy.as_ref().map(encode_quantity_val).transpose()?,
                "retained_last_turn": c.retained_last_turn.as_ref().map(encode_quantity_val).transpose()?,
                "eligibility": c.eligibility.as_ref().map(encode_card_filter),
                "energy_cost": "free",
                "cleanup": "vanish",
                "copies_cannot_be_copied": true,
            })),
            other => Err(format!("unknown CardCopy op: {other}")),
        },
        RuntimeRule::CardHistory(h) => Ok(json!({
            "op": "record_card_body_start",
            "owner": encode_target(&h.owner),
            "card": encode_card_ref(&h.card),
        })),
        RuntimeRule::CardReplay(r) => Ok(json!({
            "op": "resume_original_card",
            "owner": encode_target(&r.owner),
            "card": encode_card_ref(&r.card),
            "target": r.target.as_ref().map(encode_target),
            "body": encode_runtime_rule(&r.body)?,
            "x_energy": literal_q("energy", r.x_energy),
            "retained_last_turn": literal_q("count", r.retained_last_turn),
            "manual_play": literal_q("count", r.manual_play),
        })),
        RuntimeRule::FinishScry(f) => Ok(json!({
            "op": "finish_scry_discards",
            "owner": encode_target(&f.owner),
            "cards": f.cards.iter().map(encode_card_ref).collect::<Vec<_>>(),
        })),
        RuntimeRule::FinishCard(f) => Ok(json!({
            "op": "finish_card",
            "owner": encode_target(&f.owner),
            "card": encode_card_ref(&f.card),
            "kind": f.kind,
            "destination": f.destination,
            "force_destination": f.force_destination,
        })),
    }
}

fn encode_ast_rule(rule: &Rule) -> Result<Value, String> {
    match rule {
        Rule::Runtime(r) => encode_runtime_rule(r),
        Rule::Program(p) => match p {
            Program::Sequence(rules) => Ok(json!({
                "op": "sequence",
                "effects": rules.iter().map(encode_rule_ref).collect::<Result<Vec<_>, _>>()?,
            })),
            Program::Conditional { condition, yes, no } => Ok(json!({
                "op": "conditional",
                "condition": encode_condition_val(condition)?,
                "yes": encode_rule_ref(yes)?,
                "no": encode_rule_ref(no)?,
            })),
            Program::EachEnemy { selection, body } => Ok(json!({
                "op": "each_enemy",
                "selection": encode_enemy_selection(selection),
                "body": encode_rule_ref(body)?,
                "order": "actor_id",
                "candidates": "living_on_entry",
                "skip_defeated": true,
            })),
            Program::Repeat { count, body } => Ok(json!({
                "op": "repeat",
                "count": encode_quantity_val(count)?,
                "body": encode_rule_ref(body)?,
            })),
            Program::Snapshot { quantity, body } => Ok(json!({
                "op": "snapshot",
                "quantity": encode_quantity_val(quantity)?,
                "body": encode_rule_ref(body)?,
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
                "owner": encode_target(owner),
                "from": from,
                "to": to,
                "reason": reason,
                "timing": "simultaneous",
                "filter": encode_card_filter(filter),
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
                "source": encode_target(source),
                "targets": match targets {
                    HitTargets::Selection(sel) => encode_enemy_selection(sel),
                    HitTargets::Targets(ts) => Value::Array(ts.iter().map(encode_target).collect()),
                },
                "amounts": amounts.iter().map(encode_quantity_val).collect::<Result<Vec<_>, _>>()?,
                "count": encode_quantity_val(count)?,
            })),
        },
        Rule::Effect(e) => {
            let mut map = Map::new();
            map.insert("op".to_owned(), json!(e.op));
            let is_sel = matches!(e.target, EffectTarget::Selection(_));
            map.insert(
                "target".to_owned(),
                match &e.target {
                    EffectTarget::Selection(sel) => encode_enemy_selection(sel),
                    EffectTarget::Target(t) => encode_target(t),
                },
            );
            map.insert("amount".to_owned(), encode_quantity_val(&e.amount)?);
            if let Some(src) = &e.source {
                map.insert("source".to_owned(), encode_target(src));
            } else if e.op == "reroll_enemy_die" {
                map.insert("scope".to_owned(), json!("enemy_intents"));
                map.insert("retriggers_lock".to_owned(), json!(false));
            } else if e.op == "apply_poison" && is_sel {
                map.insert("scarce_allocation".to_owned(), json!("random_target_order"));
            }
            Ok(Value::Object(map))
        }
        Rule::Orbs(o) => Ok(json!({
            "op": o.op,
            "owner": encode_target(&o.owner),
            "orb": o.orb_type,
            "count": encode_quantity_val(&o.count)?,
        })),
        Rule::CardEconomy(e) => Ok(json!({
            "op": e.op,
            "owner": encode_target(&e.owner),
            "cost": e.cost.as_ref().map(encode_quantity_val).transpose()?,
            "card": e.card.as_ref().map(encode_card_ref),
            "body": e.body.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
            "otherwise": e.otherwise.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
        })),
        Rule::HpLossGuard(g) => Ok(json!({
            "op": "guard_hp_loss",
            "owner": encode_target(&g.owner),
            "card": encode_card_ref(&g.card),
            "count": encode_quantity_val(&g.count)?,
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
                "owner": encode_target(&s.owner),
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
            "trigger": encode_trigger_val(&d.trigger)?,
        })),
        Rule::SelectedHits(s) => {
            let mut map = Map::new();
            map.insert("op".to_owned(), json!(s.op));
            map.insert("source".to_owned(), encode_target(&s.source));
            map.insert(
                "target".to_owned(),
                s.target.as_ref().map(encode_target).unwrap_or(Value::Null),
            );
            map.insert(
                "amounts".to_owned(),
                Value::Array(
                    s.amounts
                        .iter()
                        .map(encode_quantity_val)
                        .collect::<Result<Vec<_>, _>>()?,
                ),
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
            "hit": encode_rule_ref(&d.hit)?,
            "bonus": encode_rule_ref(&d.bonus)?,
            "eligibility": encode_condition_val(&d.condition)?,
            "eligibility_timing": "before_hit",
            "reward_timing": "same_hit",
        })),
        Rule::RunItemEffect(e) => encode_run_item_effect_val(e),
        Rule::RunItemHandoff(h) => {
            let mut map = Map::new();
            map.insert("op".to_owned(), json!("run_item_handoff"));
            map.insert("owner".to_owned(), encode_target(&h.owner));
            map.insert("effect".to_owned(), encode_run_item_effect_val(&h.effect)?);
            if h.suspended_frames != 0 {
                map.insert("suspended_frames".to_owned(), json!(h.suspended_frames));
            }
            Ok(Value::Object(map))
        }
        Rule::PotionReward(p) => Ok(json!({
            "op": "offer_potions",
            "owner": encode_target(&p.owner),
            "count": encode_quantity_val(&p.count)?,
            "from": "hidden_potion_deck",
        })),
        Rule::DieAbilityCopy(d) => Ok(json!({
            "op": "copy_die_relic_ability",
            "owner": encode_target(&d.owner),
            "faces": d.faces.iter().map(|f| literal_q("die_face", *f)).collect::<Vec<_>>(),
            "fallback": encode_rule_ref(&d.fallback)?,
            "scope": "owned_noncopier_die_abilities",
        })),
        Rule::DrawAndPlay(d) => Ok(json!({
            "op": "draw_and_play",
            "owner": encode_target(&d.owner),
            "count": encode_quantity_val(&d.count)?,
            "drawn": d.drawn,
            "timing": "choose_each_after_previous_play",
            "energy": literal_q("energy", 0),
        })),
        Rule::DrawBranch(d) => Ok(json!({
            "op": "draw_branch",
            "owner": encode_target(&d.owner),
            "count": literal_q("count", 1),
            "filter": encode_card_filter(&d.filter),
            "matched": encode_rule_ref(&d.matched)?,
            "unmatched": encode_rule_ref(&d.unmatched)?,
            "examines": "actually_drawn_card",
            "matched_card_binding": "drawn",
            "timing": "after_mandatory_draw_callback",
        })),
        Rule::TimedPower(t) => Ok(json!({
            "op": "timed_power",
            "owner": encode_target(&t.owner),
            "power": encode_power_val(&t.power)?,
            "remaining": encode_quantity_val(&t.remaining)?,
            "unit": "rounds",
            "activation": t.activation,
            "expiry": t.expiry.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
            "instances": "independent",
            "tick": "chosen_ability_resolution",
        })),
        Rule::VirtualAttack(v) => {
            if v.op == "finish_virtual_attack" {
                Ok(json!({
                    "op": "finish_virtual_attack",
                    "owner": encode_target(&v.owner),
                }))
            } else {
                Ok(json!({
                    "op": "virtual_attack",
                    "owner": encode_target(&v.owner),
                    "body": encode_rule_ref(&v.body)?,
                    "history": v.history.as_ref().map(|c| encode_card_val(c)).transpose()?,
                    "attack_plays": literal_q("count", 1),
                    "card_plays": literal_q("count", 0),
                    "spends_card_budget": false,
                }))
            }
        }
        Rule::Shivs(s) => encode_shivs_val(s),
        Rule::CardAttachment(a) => {
            if a.op == "release_card_attachment" {
                Ok(json!({
                    "op": "release_card_attachment",
                    "owner": encode_target(&a.owner),
                    "card": encode_card_ref(&a.card),
                    "destination": "discard",
                }))
            } else {
                Ok(json!({
                    "op": "attach_card",
                    "owner": encode_target(&a.owner),
                    "card": encode_card_ref(&a.card),
                    "target": a.target.as_ref().map(encode_target),
                    "power": a.power.as_ref().map(|p| encode_power_val(p)).transpose()?,
                    "damage": a.damage.as_ref().map(encode_quantity_val).transpose()?,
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
                "owner": encode_target(&s.owner),
                "template": encode_card_val(&s.template)?,
                "count": encode_quantity_val(&s.count)?,
                "source": "shared_physical_supply",
                "destination": s.destination,
                "matching": if shared_face { "status_face_or_mechanics" } else { "immutable_mechanics" },
                "insufficient_supply": "take_available",
            }))
        }
        Rule::EnemyEscape(e) => Ok(json!({
            "op": "enemy_escape",
            "owner": encode_target(&e.owner),
            "row_player": encode_target(&e.row_player),
            "defeat": false,
        })),
        Rule::Summon(s) => Ok(json!({
            "op": "summon_enemy",
            "owner": encode_target(&s.owner),
            "roster": s.roster.iter().map(encode_enemy_definition_val).collect::<Result<Vec<_>, _>>()?,
            "hidden_roster": s.hidden_roster,
            "inherit_boss": s.inherit_boss,
            "on_arrival": s.on_arrival.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
            "count": encode_quantity_val(&s.count)?,
            "limit": s.limit.map(|l| literal_q("count", l)),
            "placement": s.placement,
            "selection": if s.pool.is_some() { "draw_without_replacement" } else { "ordered" },
            "group": s.group,
            "pool": s.pool,
        })),
        Rule::HistoryCopy(h) => {
            let elig = CardFilter::All(vec![
                CardFilter::Any(vec![
                    CardFilter::Kind("attack".to_owned()),
                    CardFilter::Kind("skill".to_owned()),
                ]),
                CardFilter::Any(vec![
                    CardFilter::Flag("copyable".to_owned(), true),
                    CardFilter::Flag("copyable_by_history".to_owned(), true),
                ]),
            ]);
            Ok(json!({
                "op": "copy_last_matching_history",
                "owner": encode_target(&h.owner),
                "cost": encode_quantity_val(&h.cost)?,
                "target": h.target.as_ref().map(encode_target),
                "scope": "any_player_this_turn",
                "cost_rules": "copying_player_current_cost",
                "eligibility": encode_card_filter(&elig),
            }))
        }
        Rule::Autoplay(a) => Ok(json!({
            "op": "autoplay_card",
            "owner": encode_target(&a.owner),
            "card": encode_card_ref(&a.card),
            "from": a.from,
            "target": a.target.as_ref().map(encode_target),
            "body": a.body.as_ref().map(|r| encode_rule_ref(r)).transpose()?,
            "energy_cost": "free",
            "cleanup": a.cleanup,
            "copies": literal_q("count", a.copies),
            "on_skip": a.on_skip,
        })),
        Rule::Scry(s) => Ok(json!({
            "op": "scry",
            "owner": encode_target(&s.owner),
            "count": encode_quantity_val(&s.count)?,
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
            map.insert("owner".to_owned(), encode_target(&g.owner));
            map.insert("scope".to_owned(), json!(g.scope));
            map.insert(
                "card".to_owned(),
                g.card.as_ref().map(encode_card_ref).unwrap_or(Value::Null),
            );
            map.insert("expires".to_owned(), json!("leaving_hand_or_end_turn"));
            if let Some(amt) = &g.amount {
                map.insert("amount".to_owned(), encode_quantity_val(amt)?);
                map.insert("applies_to".to_owned(), json!("fixed_costs"));
            }
            Ok(Value::Object(map))
        }
        Rule::CardRetention(r) => Ok(json!({
            "op": "retain_card",
            "owner": encode_target(&r.owner),
            "card": encode_card_ref(&r.card),
            "expires": "end_turn_discard",
        })),
        Rule::DrawControl(d) => Ok(json!({
            "op": "set_draw_blocked",
            "owner": encode_target(&d.owner),
            "blocked": d.blocked,
            "expires": "next_turn_reset",
        })),
        Rule::CardMove(m) => Ok(json!({
            "op": "move_card",
            "owner": encode_target(&m.owner),
            "card": encode_card_ref(&m.card),
            "from": m.from,
            "to": m.to,
            "reason": m.reason,
        })),
        Rule::PowerChange(p) => Ok(json!({
            "op": p.op,
            "owner": encode_target(&p.owner),
            "power": encode_power_val(&p.power)?,
            "amount": encode_quantity_val(&p.amount)?,
        })),
        Rule::Shuffle(s) => Ok(json!({
            "op": "shuffle_draw_pile",
            "owner": encode_target(&s.owner),
            "preserve_known_contents": true,
            "reveal_order": false,
        })),
        Rule::ChooseCards(c) => Ok(json!({
            "op": "choose_cards",
            "owner": encode_target(&c.owner),
            "zone": c.zone,
            "minimum": encode_quantity_val(&c.minimum)?,
            "maximum": encode_quantity_val(&c.maximum)?,
            "body": encode_rule_ref(&c.body)?,
            "filter": encode_card_filter(&c.filter),
            "condition": encode_condition_val(&c.condition)?,
            "timing": c.timing,
            "order_by": c.order_by,
            "after_selection": match &c.after_selection {
                Some(r) => encode_rule_ref(r)?,
                None => encode_rule_ref(&Rule::empty_sequence())?,
            },
        })),
        Rule::ChooseOption(c) => Ok(json!({
            "op": "choose_option",
            "owner": encode_target(&c.owner),
            "options": c.options.iter().map(encode_rule_ref).collect::<Result<Vec<_>, _>>()?,
        })),
        Rule::ChoosePlayer(c) => Ok(json!({
            "op": if c.all { "each_player" } else { "choose_player" },
            "owner": encode_target(&c.owner),
            "body": encode_rule_ref(&c.body)?,
            "scope": "living_players",
            "auto_single": c.auto_single,
        })),
        Rule::ChooseEnemy(c) => Ok(json!({
            "op": "choose_enemy",
            "owner": encode_target(&c.owner),
            "scope": c.scope,
            "exclude": c.exclude.iter().map(encode_target).collect::<Vec<_>>(),
            "optional": c.optional,
            "if_none": encode_rule_ref(&c.if_none)?,
            "body": encode_rule_ref(&c.body)?,
        })),
    }
}

fn encode_shivs_val(s: &Shivs) -> Result<Value, String> {
    match s.op.as_str() {
        "gain_shivs" | "shiv_overflow" => Ok(json!({
            "op": s.op,
            "owner": encode_target(&s.owner),
            "count": s.count.as_ref().map(encode_quantity_val).transpose()?,
            "capacity": literal_q("count", 5),
            "overflow": "attack_or_skip",
        })),
        "use_shiv" | "use_excess_shiv" => {
            let target = s.target.as_ref().ok_or("use_shiv requires target")?;
            let bonus = s
                .bonus_damage
                .clone()
                .unwrap_or_else(|| Quantity::literal("damage", 0));
            let dmg = Quantity {
                struct_tag: StructTag::default(),
                unit: "damage".to_owned(),
                expression: QuantityExpr::Add(
                    Box::new(Quantity::literal("damage", 1)),
                    Box::new(bonus.clone()),
                ),
            };
            let attack = json!({
                "op": "virtual_attack",
                "owner": encode_target(&s.owner),
                "body": {
                    "op": "hits",
                    "kind": "shiv_token",
                    "source": encode_target(&s.owner),
                    "targets": [encode_target(target)],
                    "amounts": [encode_quantity_val(&dmg)?],
                    "count": literal_q("count", 1),
                },
                "history": Value::Null,
                "attack_plays": literal_q("count", 1),
                "card_plays": literal_q("count", 0),
                "spends_card_budget": false,
            });
            let surrogate = Card {
                struct_tag: StructTag::default(),
                key: "@shiv-token".to_owned(),
                cost: CardCostSpec::Fixed(Quantity::literal("energy", 0)),
                printed_cost: Some(CardCostSpec::Fixed(Quantity::literal("energy", 0))),
                kind: "attack".to_owned(),
                body: Box::new(Rule::Program(Program::Hits {
                    source: Target::Binding("self".to_owned()),
                    targets: HitTargets::Targets(vec![Target::Binding("target".to_owned())]),
                    amounts: vec![dmg],
                    count: Quantity::literal("count", 1),
                    kind: "ordinary".to_owned(),
                })),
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
            };
            let mut template = encode_card_val(&surrogate)?;
            if let Some(m) = template.as_object_mut() {
                m.remove("key");
            }
            Ok(json!({
                "op": s.op,
                "owner": encode_target(&s.owner),
                "target": encode_target(target),
                "bonus_damage": encode_quantity_val(&bonus)?,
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

#[inline(never)]
fn decode_runtime_rule(val: &Value) -> Result<RuntimeRule, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("rule missing op")?)?;
    match op {
        "sequence"
        | "reaction_checkpoint"
        | "evoke_orb"
        | "remove_orb"
        | "orb_evoke"
        | "channel_orb"
        | "place_orb"
        | "gain_orb_slots"
        | "remove_all_orbs"
        | "recurse_orb"
        | "repeat_orb_passive"
        | "orb_passive"
        | "on_discard_top_cost"
        | "recover_discard_cost"
        | "exhaust_for_energy"
        | "guard_hp_loss"
        | "change_stance"
        | "defer"
        | "selected_hits"
        | "selected_hit"
        | "finish_selected_hits" => decode_runtime_rule_1(op, obj),
        "on_hit_defeat"
        | "run_item_handoff"
        | "offer_potions"
        | "copy_die_relic_ability"
        | "draw_and_play"
        | "draw_branch"
        | "timed_power"
        | "proc_poison"
        | "virtual_attack"
        | "finish_virtual_attack"
        | "gain_shivs"
        | "shiv_overflow"
        | "use_shiv"
        | "use_excess_shiv" => decode_runtime_rule_2(op, obj, val),
        "resume_original_card"
        | "attach_card"
        | "release_card_attachment"
        | "gain_card_from_supply"
        | "enemy_escape"
        | "summon_enemy" => decode_runtime_rule_3(op, obj),
        "record_card_body_start"
        | "copy_last_matching_history"
        | "play_history_card_copy"
        | "play_card_copy"
        | "finish_card_copy"
        | "autoplay_card"
        | "finish_scry_discards" => decode_runtime_rule_4(op, obj),
        "finish_card" | "scry" | "waive_card_cost" | "discount_card_cost" | "retain_card"
        | "set_draw_blocked" | "conditional" | "repeat" | "snapshot" | "each_enemy"
        | "transfer_all" => decode_runtime_rule_5(op, obj),
        _ => decode_runtime_rule_6(op, obj),
    }
}

#[inline(never)]
fn decode_runtime_rule_1(op: &str, obj: &Map<String, Value>) -> Result<RuntimeRule, String> {
    match op {
        "sequence" => {
            require_keys(obj, &["op", "effects"])?;
            let effects = as_array(&obj["effects"])?
                .iter()
                .map(|v| Ok(decode_runtime_rule(v)?.into_rule()))
                .collect::<Result<Vec<_>, String>>()?;
            Ok(RuntimeRule::Ast(Rule::Program(Program::Sequence(effects))))
        }
        "reaction_checkpoint" => {
            require_keys(obj, &["op", "wait_for"])?;
            if as_str(&obj["wait_for"])? != "all_pending_reactions" {
                return Err("invalid reaction checkpoint".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Program(Program::ReactionCheckpoint)))
        }
        "evoke_orb" | "remove_orb" | "orb_evoke" | "channel_orb" | "place_orb"
        | "gain_orb_slots" | "remove_all_orbs" | "recurse_orb" | "repeat_orb_passive"
        | "orb_passive" => {
            require_keys(obj, &["op", "owner", "orb", "count"])?;
            let orb_type = if obj["orb"].is_null() {
                None
            } else {
                Some(ensure_enum(
                    as_str(&obj["orb"])?,
                    &["dark", "frost", "lightning"],
                )?)
            };
            let needs_none = matches!(
                op,
                "evoke_orb"
                    | "gain_orb_slots"
                    | "remove_all_orbs"
                    | "recurse_orb"
                    | "repeat_orb_passive"
            );
            if needs_none != orb_type.is_none() {
                return Err("invalid Orb rule".to_owned());
            }
            let count = decode_quantity_val(&obj["count"])?;
            if count.unit != "count" {
                return Err("Orb count must have count unit".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Orbs(Orbs {
                op: op.to_owned(),
                owner: decode_target(&obj["owner"])?,
                orb_type,
                count,
            })))
        }
        "on_discard_top_cost" | "recover_discard_cost" | "exhaust_for_energy" => {
            require_keys(obj, &["op", "owner", "cost", "card", "body", "otherwise"])?;
            Ok(RuntimeRule::Ast(Rule::CardEconomy(CardEconomy {
                op: op.to_owned(),
                owner: decode_target(&obj["owner"])?,
                cost: if obj["cost"].is_null() {
                    None
                } else {
                    Some(decode_quantity_val(&obj["cost"])?)
                },
                card: if obj["card"].is_null() {
                    None
                } else {
                    Some(decode_card_ref(&obj["card"])?)
                },
                body: if obj["body"].is_null() {
                    None
                } else {
                    Some(Box::new(decode_runtime_rule(&obj["body"])?.into_rule()))
                },
                otherwise: if obj["otherwise"].is_null() {
                    None
                } else {
                    Some(Box::new(
                        decode_runtime_rule(&obj["otherwise"])?.into_rule(),
                    ))
                },
            })))
        }
        "guard_hp_loss" => {
            require_keys(
                obj,
                &["op", "owner", "card", "count", "scope", "on_depletion"],
            )?;
            if as_str(&obj["scope"])? != "any_hp_loss"
                || as_str(&obj["on_depletion"])? != "exhaust_source"
            {
                return Err("invalid HP-loss guard policy".to_owned());
            }
            let count = decode_quantity_val(&obj["count"])?;
            if count.unit != "count" {
                return Err("HpLossGuard count must have count unit".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::HpLossGuard(HpLossGuard {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                count,
            })))
        }
        "change_stance" => {
            require_keys(obj, &["op", "owner", "stance"])?;
            let sobj = as_object(&obj["stance"])?;
            let stance = ensure_enum(
                as_str(sobj.get("stance").ok_or("change_stance missing stance")?)?,
                &["neutral", "calm", "wrath"],
            )?;
            let rule = RuntimeRule::Ast(Rule::StanceChange(StanceChange {
                owner: decode_target(&obj["owner"])?,
                stance,
            }));
            let expected = encode_runtime_rule(&rule)?;
            if obj["stance"] != expected["stance"] {
                return Err("incorrect shared stance rules".to_owned());
            }
            Ok(rule)
        }
        "defer" => {
            require_keys(obj, &["op", "lifetime", "trigger"])?;
            if as_str(&obj["lifetime"])? != "once" {
                return Err("invalid defer lifetime".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Deferred(Deferred {
                trigger: Box::new(decode_trigger_val(&obj["trigger"])?),
            })))
        }
        "selected_hits" | "selected_hit" | "finish_selected_hits" => {
            let mut mobj = obj.clone();
            let totals_val = mobj
                .remove("damage_totals")
                .unwrap_or_else(|| Value::Object(Map::new()));
            require_keys(
                &mobj,
                &[
                    "op",
                    "source",
                    "target",
                    "amounts",
                    "modifiers",
                    "vulnerability",
                    "cleanup",
                ],
            )?;
            if as_str(&mobj["cleanup"])? != "once_per_attack" {
                return Err("invalid selected-hit cleanup".to_owned());
            }
            let modifiers = if mobj["modifiers"].is_null() {
                None
            } else {
                let mo = as_object(&mobj["modifiers"])?;
                require_keys(mo, &["strength", "weak", "stance_bonus", "power_bonus"])?;
                Some(SelectedHitsModifiers {
                    strength: decode_literal_q(&mo["strength"], "strength")?,
                    weak: as_bool(&mo["weak"])?,
                    stance_bonus: decode_literal_q(&mo["stance_bonus"], "damage")?,
                    power_bonus: decode_literal_q(&mo["power_bonus"], "damage")?,
                })
            };
            let mut damage_totals = BTreeMap::new();
            for (k, v) in as_object(&totals_val)? {
                damage_totals.insert(k.clone(), decode_literal_q(v, "hp")?);
            }
            let mut vulnerability = BTreeMap::new();
            for (k, v) in as_object(&mobj["vulnerability"])? {
                vulnerability.insert(k.clone(), as_bool(v)?);
            }
            let amounts = as_array(&mobj["amounts"])?
                .iter()
                .map(decode_quantity_val)
                .collect::<Result<Vec<_>, _>>()?;
            Ok(RuntimeRule::Ast(Rule::SelectedHits(SelectedHits {
                op: op.to_owned(),
                source: decode_target(&mobj["source"])?,
                target: if mobj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&mobj["target"])?)
                },
                amounts,
                damage_totals,
                modifiers,
                vulnerability,
            })))
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn decode_runtime_rule_2(
    op: &str,
    obj: &Map<String, Value>,
    val: &Value,
) -> Result<RuntimeRule, String> {
    match op {
        "on_hit_defeat" => {
            require_keys(
                obj,
                &[
                    "op",
                    "hit",
                    "bonus",
                    "eligibility",
                    "eligibility_timing",
                    "reward_timing",
                ],
            )?;
            if as_str(&obj["eligibility_timing"])? != "before_hit"
                || as_str(&obj["reward_timing"])? != "same_hit"
            {
                return Err("invalid defeat bonus timing".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::DefeatBonus(DefeatBonus {
                hit: Box::new(decode_runtime_rule(&obj["hit"])?.into_rule()),
                bonus: Box::new(decode_runtime_rule(&obj["bonus"])?.into_rule()),
                condition: decode_condition_val(&obj["eligibility"])?,
            })))
        }
        "run_item_handoff" => {
            let mut mobj = obj.clone();
            let frames = match mobj.remove("suspended_frames") {
                None => 0,
                Some(v) => as_nonneg_i64(&v)?,
            };
            require_keys(&mobj, &["op", "owner", "effect"])?;
            let effect = decode_run_item_effect_val(&mobj["effect"])?;
            Ok(RuntimeRule::Ast(Rule::RunItemHandoff(RunItemHandoff {
                owner: decode_target(&mobj["owner"])?,
                effect,
                suspended_frames: frames,
            })))
        }
        "offer_potions" => {
            require_keys(obj, &["op", "owner", "count", "from"])?;
            if as_str(&obj["from"])? != "hidden_potion_deck" {
                return Err("invalid potion reward source".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::PotionReward(PotionReward {
                owner: decode_target(&obj["owner"])?,
                count: decode_quantity_val(&obj["count"])?,
            })))
        }
        "copy_die_relic_ability" => {
            require_keys(obj, &["op", "owner", "faces", "fallback", "scope"])?;
            if as_str(&obj["scope"])? != "owned_noncopier_die_abilities" {
                return Err("invalid die ability copy scope".to_owned());
            }
            let faces = as_array(&obj["faces"])?
                .iter()
                .map(|v| decode_literal_q(v, "die_face"))
                .collect::<Result<Vec<_>, _>>()?;
            Ok(RuntimeRule::Ast(Rule::DieAbilityCopy(DieAbilityCopy {
                owner: decode_target(&obj["owner"])?,
                faces,
                fallback: Box::new(decode_runtime_rule(&obj["fallback"])?.into_rule()),
            })))
        }
        "draw_and_play" => {
            require_keys(obj, &["op", "owner", "count", "drawn", "timing", "energy"])?;
            if as_str(&obj["timing"])? != "choose_each_after_previous_play"
                || decode_literal_q(&obj["energy"], "energy")? != 0
            {
                return Err("invalid draw-and-play policy".to_owned());
            }
            let drawn = if obj["drawn"].is_null() {
                None
            } else {
                Some(
                    as_array(&obj["drawn"])?
                        .iter()
                        .map(|v| Ok(as_str(v)?.to_owned()))
                        .collect::<Result<Vec<_>, String>>()?,
                )
            };
            Ok(RuntimeRule::Ast(Rule::DrawAndPlay(DrawAndPlay {
                owner: decode_target(&obj["owner"])?,
                count: decode_quantity_val(&obj["count"])?,
                drawn,
            })))
        }
        "draw_branch" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "count",
                    "filter",
                    "matched",
                    "unmatched",
                    "examines",
                    "timing",
                    "matched_card_binding",
                ],
            )?;
            if decode_literal_q(&obj["count"], "count")? != 1
                || as_str(&obj["examines"])? != "actually_drawn_card"
                || as_str(&obj["matched_card_binding"])? != "drawn"
                || as_str(&obj["timing"])? != "after_mandatory_draw_callback"
            {
                return Err("invalid draw branch semantics".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::DrawBranch(DrawBranch {
                owner: decode_target(&obj["owner"])?,
                filter: decode_card_filter(&obj["filter"])?,
                matched: Box::new(decode_runtime_rule(&obj["matched"])?.into_rule()),
                unmatched: Box::new(decode_runtime_rule(&obj["unmatched"])?.into_rule()),
            })))
        }
        "timed_power" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "power",
                    "remaining",
                    "unit",
                    "activation",
                    "expiry",
                    "instances",
                    "tick",
                ],
            )?;
            if as_str(&obj["unit"])? != "rounds"
                || as_str(&obj["instances"])? != "independent"
                || as_str(&obj["tick"])? != "chosen_ability_resolution"
            {
                return Err("invalid timed Power lifecycle".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::TimedPower(TimedPower {
                owner: decode_target(&obj["owner"])?,
                power: Box::new(decode_power_val(&obj["power"])?),
                remaining: decode_quantity_val(&obj["remaining"])?,
                activation: ensure_enum(
                    as_str(&obj["activation"])?,
                    &["each_tick", "expiry_only", "except_final"],
                )?,
                expiry: Some(Box::new(decode_runtime_rule(&obj["expiry"])?.into_rule())),
            })))
        }
        "proc_poison" => {
            let rule = RuntimeRule::Poison(Poison {});
            if *val != encode_runtime_rule(&rule)? {
                return Err("invalid Poison HP-loss rule".to_owned());
            }
            Ok(rule)
        }
        "virtual_attack" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "body",
                    "history",
                    "attack_plays",
                    "card_plays",
                    "spends_card_budget",
                ],
            )?;
            if decode_literal_q(&obj["attack_plays"], "count")? != 1
                || decode_literal_q(&obj["card_plays"], "count")? != 0
                || as_bool(&obj["spends_card_budget"])?
            {
                return Err("incorrect non-card Attack lifecycle".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::VirtualAttack(VirtualAttack {
                op: "virtual_attack".to_owned(),
                owner: decode_target(&obj["owner"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
                history: if obj["history"].is_null() {
                    None
                } else {
                    Some(Box::new(decode_card_val(&obj["history"])?))
                },
            })))
        }
        "finish_virtual_attack" => {
            require_keys(obj, &["op", "owner"])?;
            Ok(RuntimeRule::Ast(Rule::VirtualAttack(VirtualAttack {
                op: "finish_virtual_attack".to_owned(),
                owner: decode_target(&obj["owner"])?,
                body: Box::new(Rule::empty_sequence()),
                history: None,
            })))
        }
        "gain_shivs" | "shiv_overflow" => {
            require_keys(obj, &["op", "owner", "count", "capacity", "overflow"])?;
            let count = decode_quantity_val(&obj["count"])?;
            if op == "shiv_overflow" {
                match (&count.unit[..], &count.expression) {
                    ("count", QuantityExpr::Literal(n)) if *n > 0 => {}
                    _ => return Err("invalid Shiv overflow count".to_owned()),
                }
            }
            let rule = RuntimeRule::Ast(Rule::Shivs(Shivs {
                op: op.to_owned(),
                owner: decode_target(&obj["owner"])?,
                target: None,
                count: Some(count),
                bonus_damage: Some(Quantity::literal("damage", 0)),
            }));
            if *val != encode_runtime_rule(&rule)? {
                return Err("incorrect Shiv capacity or overflow rule".to_owned());
            }
            Ok(rule)
        }
        "use_shiv" | "use_excess_shiv" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "target",
                    "bonus_damage",
                    "attack",
                    "history",
                    "tokens_spent",
                ],
            )?;
            let bonus = decode_quantity_val(&obj["bonus_damage"])?;
            if bonus.unit != "damage" {
                return Err("Shiv bonus must be a damage quantity".to_owned());
            }
            let rule = RuntimeRule::Ast(Rule::Shivs(Shivs {
                op: op.to_owned(),
                owner: decode_target(&obj["owner"])?,
                target: Some(decode_target(&obj["target"])?),
                count: None,
                bonus_damage: Some(bonus),
            }));
            if *val != encode_runtime_rule(&rule)? {
                return Err("incorrect Shiv Attack or spending rule".to_owned());
            }
            Ok(rule)
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn decode_runtime_rule_3(op: &str, obj: &Map<String, Value>) -> Result<RuntimeRule, String> {
    match op {
        "resume_original_card" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "card",
                    "target",
                    "body",
                    "x_energy",
                    "retained_last_turn",
                    "manual_play",
                ],
            )?;
            let x_energy = decode_literal_q(&obj["x_energy"], "energy")?;
            let retained_last_turn = decode_literal_q(&obj["retained_last_turn"], "count")?;
            let manual_play = decode_literal_q(&obj["manual_play"], "count")?;
            if (retained_last_turn != 0 && retained_last_turn != 1)
                || (manual_play != 0 && manual_play != 1)
            {
                return Err("invalid reserved original play".to_owned());
            }
            Ok(RuntimeRule::CardReplay(CardReplay {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                target: if obj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&obj["target"])?)
                },
                body: Box::new(decode_runtime_rule(&obj["body"])?),
                x_energy,
                retained_last_turn,
                manual_play,
            }))
        }
        "attach_card" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "card",
                    "target",
                    "power",
                    "damage",
                    "uniqueness",
                    "copy_marker",
                    "terminal_cleanup",
                ],
            )?;
            if as_str(&obj["uniqueness"])? != "combat_per_definition"
                || as_str(&obj["copy_marker"])? != "physical_source"
                || as_str(&obj["terminal_cleanup"])? != "discard_without_damage"
            {
                return Err("invalid physical attachment policy".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::CardAttachment(CardAttachment {
                op: "attach_card".to_owned(),
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                target: Some(decode_target(&obj["target"])?),
                power: Some(Box::new(decode_power_val(&obj["power"])?)),
                damage: Some(decode_quantity_val(&obj["damage"])?),
            })))
        }
        "release_card_attachment" => {
            require_keys(obj, &["op", "owner", "card", "destination"])?;
            if as_str(&obj["destination"])? != "discard" {
                return Err("invalid attachment release destination".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::CardAttachment(CardAttachment {
                op: "release_card_attachment".to_owned(),
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                target: None,
                power: None,
                damage: None,
            })))
        }
        "gain_card_from_supply" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "template",
                    "count",
                    "source",
                    "destination",
                    "matching",
                    "insufficient_supply",
                ],
            )?;
            let template = decode_card_val(&obj["template"])?;
            let shared_face = template.kind == "status"
                && !template.ethereal
                && template.tags.iter().any(|t| t == "board_game_status");
            let expected_matching = if shared_face {
                "status_face_or_mechanics"
            } else {
                "immutable_mechanics"
            };
            let matching = as_str(&obj["matching"])?;
            if as_str(&obj["source"])? != "shared_physical_supply"
                || (matching != "immutable_mechanics" && matching != expected_matching)
                || as_str(&obj["insufficient_supply"])? != "take_available"
            {
                return Err("invalid physical supply policy".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::CardSupply(CardSupply {
                owner: decode_target(&obj["owner"])?,
                template: Box::new(template),
                destination: ensure_enum(as_str(&obj["destination"])?, &["draw_top", "discard"])?,
                count: decode_quantity_val(&obj["count"])?,
            })))
        }
        "enemy_escape" => {
            require_keys(obj, &["op", "owner", "row_player", "defeat"])?;
            if as_bool(&obj["defeat"])? {
                return Err("escape is not defeat".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::EnemyEscape(EnemyEscape {
                owner: decode_target(&obj["owner"])?,
                row_player: decode_target(&obj["row_player"])?,
            })))
        }
        "summon_enemy" => {
            let mut mobj = obj.clone();
            if !mobj.contains_key("hidden_roster") {
                mobj.insert("hidden_roster".to_owned(), json!(false));
            }
            if !mobj.contains_key("inherit_boss") {
                mobj.insert("inherit_boss".to_owned(), json!(false));
            }
            if !mobj.contains_key("on_arrival") {
                mobj.insert("on_arrival".to_owned(), Value::Null);
            }
            require_keys(
                &mobj,
                &[
                    "op",
                    "owner",
                    "roster",
                    "count",
                    "limit",
                    "placement",
                    "selection",
                    "group",
                    "pool",
                    "hidden_roster",
                    "inherit_boss",
                    "on_arrival",
                ],
            )?;
            let pool = opt_str(&mobj["pool"])?;
            let expected_sel = if pool.is_some() {
                "draw_without_replacement"
            } else {
                "ordered"
            };
            if as_str(&mobj["selection"])? != expected_sel {
                return Err("invalid summon selection".to_owned());
            }
            let limit = if mobj["limit"].is_null() {
                None
            } else {
                Some(decode_literal_q(&mobj["limit"], "count")?)
            };
            Ok(RuntimeRule::Ast(Rule::Summon(Summon {
                owner: decode_target(&mobj["owner"])?,
                roster: as_array(&mobj["roster"])?
                    .iter()
                    .map(decode_enemy_definition_val)
                    .collect::<Result<Vec<_>, _>>()?,
                count: decode_quantity_val(&mobj["count"])?,
                limit,
                group: opt_str(&mobj["group"])?,
                pool,
                placement: ensure_enum(as_str(&mobj["placement"])?, &["left", "right"])?,
                hidden_roster: as_bool(&mobj["hidden_roster"])?,
                inherit_boss: as_bool(&mobj["inherit_boss"])?,
                on_arrival: if mobj["on_arrival"].is_null() {
                    None
                } else {
                    Some(Box::new(
                        decode_runtime_rule(&mobj["on_arrival"])?.into_rule(),
                    ))
                },
            })))
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn decode_runtime_rule_4(op: &str, obj: &Map<String, Value>) -> Result<RuntimeRule, String> {
    match op {
        "record_card_body_start" => {
            require_keys(obj, &["op", "owner", "card"])?;
            Ok(RuntimeRule::CardHistory(CardHistory {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
            }))
        }
        "copy_last_matching_history" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "cost",
                    "target",
                    "scope",
                    "cost_rules",
                    "eligibility",
                ],
            )?;
            if as_str(&obj["scope"])? != "any_player_this_turn"
                || as_str(&obj["cost_rules"])? != "copying_player_current_cost"
            {
                return Err("invalid history copy policy".to_owned());
            }
            let expected_elig = CardFilter::All(vec![
                CardFilter::Any(vec![
                    CardFilter::Kind("attack".to_owned()),
                    CardFilter::Kind("skill".to_owned()),
                ]),
                CardFilter::Any(vec![
                    CardFilter::Flag("copyable".to_owned(), true),
                    CardFilter::Flag("copyable_by_history".to_owned(), true),
                ]),
            ]);
            if decode_card_filter(&obj["eligibility"])? != expected_elig {
                return Err("invalid history copy eligibility".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::HistoryCopy(HistoryCopy {
                owner: decode_target(&obj["owner"])?,
                cost: decode_quantity_val(&obj["cost"])?,
                target: if obj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&obj["target"])?)
                },
            })))
        }
        "play_history_card_copy" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "history_id",
                    "target",
                    "x_energy",
                    "retained_last_turn",
                    "eligibility",
                    "energy_cost",
                    "cleanup",
                    "copies_cannot_be_copied",
                ],
            )?;
            if as_str(&obj["energy_cost"])? != "free"
                || as_str(&obj["cleanup"])? != "vanish"
                || !as_bool(&obj["copies_cannot_be_copied"])?
            {
                return Err("invalid history instance policy".to_owned());
            }
            let history_id = as_i64(&obj["history_id"])?;
            if history_id <= 0 {
                return Err("invalid history_id".to_owned());
            }
            Ok(RuntimeRule::CardCopy(CardCopy {
                op: "play_history_card_copy".to_owned(),
                owner: decode_target(&obj["owner"])?,
                source: None,
                target: if obj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&obj["target"])?)
                },
                copy: None,
                kind: None,
                x_energy: Some(decode_quantity_val(&obj["x_energy"])?),
                retained_last_turn: Some(decode_quantity_val(&obj["retained_last_turn"])?),
                eligibility: Some(decode_card_filter(&obj["eligibility"])?),
                history: Some(history_id),
            }))
        }
        "play_card_copy" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "source",
                    "target",
                    "x_energy",
                    "retained_last_turn",
                    "eligibility",
                    "energy_cost",
                    "cleanup",
                    "copies_cannot_be_copied",
                ],
            )?;
            if as_str(&obj["energy_cost"])? != "free"
                || as_str(&obj["cleanup"])? != "vanish"
                || !as_bool(&obj["copies_cannot_be_copied"])?
            {
                return Err("invalid copy policy".to_owned());
            }
            Ok(RuntimeRule::CardCopy(CardCopy {
                op: "play_card_copy".to_owned(),
                owner: decode_target(&obj["owner"])?,
                source: Some(decode_card_ref(&obj["source"])?),
                target: if obj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&obj["target"])?)
                },
                copy: None,
                kind: None,
                x_energy: Some(decode_quantity_val(&obj["x_energy"])?),
                retained_last_turn: Some(decode_quantity_val(&obj["retained_last_turn"])?),
                eligibility: Some(decode_card_filter(&obj["eligibility"])?),
                history: None,
            }))
        }
        "finish_card_copy" => {
            require_keys(obj, &["op", "owner", "copy", "kind"])?;
            Ok(RuntimeRule::CardCopy(CardCopy {
                op: "finish_card_copy".to_owned(),
                owner: decode_target(&obj["owner"])?,
                source: None,
                target: None,
                copy: Some(decode_card_ref(&obj["copy"])?),
                kind: Some(ensure_enum(as_str(&obj["kind"])?, &["attack", "skill"])?),
                x_energy: None,
                retained_last_turn: None,
                eligibility: None,
                history: None,
            }))
        }
        "autoplay_card" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "card",
                    "from",
                    "target",
                    "body",
                    "energy_cost",
                    "cleanup",
                    "on_skip",
                    "copies",
                ],
            )?;
            if as_str(&obj["energy_cost"])? != "free" {
                return Err("autoplay energy_cost must be free".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Autoplay(Autoplay {
                owner: decode_target(&obj["owner"])?,
                from: ensure_enum(
                    as_str(&obj["from"])?,
                    &["hand", "draw", "discard", "exhaust", "scry", "playing"],
                )?,
                card: decode_card_ref(&obj["card"])?,
                target: if obj["target"].is_null() {
                    None
                } else {
                    Some(decode_target(&obj["target"])?)
                },
                body: if obj["body"].is_null() {
                    None
                } else {
                    Some(Box::new(decode_runtime_rule(&obj["body"])?.into_rule()))
                },
                cleanup: ensure_enum(
                    as_str(&obj["cleanup"])?,
                    &["normal", "exhaust_unless_power", "exhaust_after_play"],
                )?,
                on_skip: ensure_enum(as_str(&obj["on_skip"])?, &["leave", "discard"])?,
                copies: decode_literal_q(&obj["copies"], "count")?,
            })))
        }
        "finish_scry_discards" => {
            require_keys(obj, &["op", "owner", "cards"])?;
            Ok(RuntimeRule::FinishScry(FinishScry {
                owner: decode_target(&obj["owner"])?,
                cards: as_array(&obj["cards"])?
                    .iter()
                    .map(decode_card_ref)
                    .collect::<Result<Vec<_>, _>>()?,
            }))
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn decode_runtime_rule_5(op: &str, obj: &Map<String, Value>) -> Result<RuntimeRule, String> {
    match op {
        "finish_card" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "card",
                    "kind",
                    "destination",
                    "force_destination",
                ],
            )?;
            Ok(RuntimeRule::FinishCard(FinishCard {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                kind: ensure_enum(as_str(&obj["kind"])?, &CARD_KINDS)?,
                destination: ensure_enum(
                    as_str(&obj["destination"])?,
                    &["draw", "discard", "exhaust", "powers"],
                )?,
                force_destination: as_bool(&obj["force_destination"])?,
            }))
        }
        "scry" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "count",
                    "reshuffle",
                    "remainder_order",
                    "discard_limit",
                ],
            )?;
            if as_bool(&obj["reshuffle"])?
                || as_str(&obj["remainder_order"])? != "preserve"
                || as_str(&obj["discard_limit"])? != "any_revealed"
            {
                return Err("incorrect shared Scry rules".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Scry(Scry {
                owner: decode_target(&obj["owner"])?,
                count: decode_quantity_val(&obj["count"])?,
            })))
        }
        "waive_card_cost" => {
            require_keys(obj, &["op", "owner", "scope", "card", "expires"])?;
            if as_str(&obj["expires"])? != "leaving_hand_or_end_turn" {
                return Err("invalid free-card lifetime".to_owned());
            }
            let scope = as_str(&obj["scope"])?;
            let card = match (scope, obj["card"].is_null()) {
                ("hand", true) => None,
                ("card", false) => Some(decode_card_ref(&obj["card"])?),
                _ => return Err("invalid free-card scope".to_owned()),
            };
            Ok(RuntimeRule::Ast(Rule::CardCostGrant(CardCostGrant {
                owner: decode_target(&obj["owner"])?,
                card,
                amount: None,
                scope: scope.to_owned(),
            })))
        }
        "discount_card_cost" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "scope",
                    "card",
                    "expires",
                    "amount",
                    "applies_to",
                ],
            )?;
            if as_str(&obj["expires"])? != "leaving_hand_or_end_turn"
                || as_str(&obj["applies_to"])? != "fixed_costs"
            {
                return Err("invalid discount grant lifetime".to_owned());
            }
            let scope = as_str(&obj["scope"])?;
            let card = match (scope, obj["card"].is_null()) {
                ("card", false) => Some(decode_card_ref(&obj["card"])?),
                ("hand", true) | ("retained", true) => None,
                _ => return Err("invalid discount grant scope".to_owned()),
            };
            Ok(RuntimeRule::Ast(Rule::CardCostGrant(CardCostGrant {
                owner: decode_target(&obj["owner"])?,
                card,
                amount: Some(decode_quantity_val(&obj["amount"])?),
                scope: scope.to_owned(),
            })))
        }
        "retain_card" => {
            require_keys(obj, &["op", "owner", "card", "expires"])?;
            if as_str(&obj["expires"])? != "end_turn_discard" {
                return Err("invalid retain_card expires".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::CardRetention(CardRetention {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
            })))
        }
        "set_draw_blocked" => {
            require_keys(obj, &["op", "owner", "blocked", "expires"])?;
            if as_str(&obj["expires"])? != "next_turn_reset" {
                return Err("invalid set_draw_blocked expires".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::DrawControl(DrawControl {
                owner: decode_target(&obj["owner"])?,
                blocked: as_bool(&obj["blocked"])?,
            })))
        }
        "conditional" => {
            require_keys(obj, &["op", "condition", "yes", "no"])?;
            Ok(RuntimeRule::Ast(Rule::Program(Program::Conditional {
                condition: decode_condition_val(&obj["condition"])?,
                yes: Box::new(decode_runtime_rule(&obj["yes"])?.into_rule()),
                no: Box::new(decode_runtime_rule(&obj["no"])?.into_rule()),
            })))
        }
        "repeat" => {
            require_keys(obj, &["op", "count", "body"])?;
            Ok(RuntimeRule::Ast(Rule::Program(Program::Repeat {
                count: decode_quantity_val(&obj["count"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
            })))
        }
        "snapshot" => {
            require_keys(obj, &["op", "quantity", "body"])?;
            Ok(RuntimeRule::Ast(Rule::Program(Program::Snapshot {
                quantity: decode_quantity_val(&obj["quantity"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
            })))
        }
        "each_enemy" => {
            require_keys(
                obj,
                &[
                    "op",
                    "selection",
                    "body",
                    "order",
                    "candidates",
                    "skip_defeated",
                ],
            )?;
            if as_str(&obj["order"])? != "actor_id"
                || as_str(&obj["candidates"])? != "living_on_entry"
                || !as_bool(&obj["skip_defeated"])?
            {
                return Err("invalid enemy iteration policy".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Program(Program::EachEnemy {
                selection: decode_enemy_selection(&obj["selection"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
            })))
        }
        "transfer_all" => {
            require_keys(
                obj,
                &[
                    "op", "owner", "from", "to", "reason", "timing", "filter", "order_by",
                ],
            )?;
            if as_str(&obj["timing"])? != "simultaneous" {
                return Err("invalid transfer_all timing".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Program(Program::TransferAll {
                owner: decode_target(&obj["owner"])?,
                from: ensure_enum(
                    as_str(&obj["from"])?,
                    &["hand", "draw", "discard", "exhaust"],
                )?,
                to: ensure_enum(as_str(&obj["to"])?, &["discard", "exhaust"])?,
                reason: ensure_enum(
                    as_str(&obj["reason"])?,
                    &[
                        "effect",
                        "manual_discard",
                        "end_turn",
                        "ethereal",
                        "cleanup",
                        "scry",
                        "expiry",
                    ],
                )?,
                filter: decode_card_filter(&obj["filter"])?,
                order_by: ensure_enum(as_str(&obj["order_by"])?, &["source", "energy_desc"])?,
            })))
        }
        _ => unreachable!(),
    }
}

#[inline(never)]
fn decode_runtime_rule_6(op: &str, obj: &Map<String, Value>) -> Result<RuntimeRule, String> {
    match op {
        "hits" => {
            require_keys(
                obj,
                &["op", "kind", "source", "targets", "amounts", "count"],
            )?;
            let targets = if let Some(arr) = obj["targets"].as_array() {
                HitTargets::Targets(
                    arr.iter()
                        .map(decode_target)
                        .collect::<Result<Vec<_>, _>>()?,
                )
            } else {
                HitTargets::Selection(decode_enemy_selection(&obj["targets"])?)
            };
            Ok(RuntimeRule::Ast(Rule::Program(Program::Hits {
                source: decode_target(&obj["source"])?,
                targets,
                amounts: as_array(&obj["amounts"])?
                    .iter()
                    .map(decode_quantity_val)
                    .collect::<Result<Vec<_>, _>>()?,
                count: decode_quantity_val(&obj["count"])?,
                kind: ensure_enum(as_str(&obj["kind"])?, &["ordinary", "shiv_token"])?,
            })))
        }
        "move_card" => {
            require_keys(obj, &["op", "owner", "card", "from", "to", "reason"])?;
            Ok(RuntimeRule::Ast(Rule::CardMove(CardMove {
                owner: decode_target(&obj["owner"])?,
                card: decode_card_ref(&obj["card"])?,
                from: ensure_enum(as_str(&obj["from"])?, &Zones::ALL_ZONES)?,
                to: ensure_enum(as_str(&obj["to"])?, &Zones::ALL_ZONES)?,
                reason: ensure_enum(
                    as_str(&obj["reason"])?,
                    &[
                        "effect",
                        "manual_discard",
                        "end_turn",
                        "ethereal",
                        "cleanup",
                        "scry",
                        "expiry",
                    ],
                )?,
            })))
        }
        "apply_power" | "remove_power" => {
            require_keys(obj, &["op", "owner", "power", "amount"])?;
            Ok(RuntimeRule::Ast(Rule::PowerChange(PowerChange {
                op: op.to_owned(),
                owner: decode_target(&obj["owner"])?,
                power: Box::new(decode_power_val(&obj["power"])?),
                amount: decode_quantity_val(&obj["amount"])?,
            })))
        }
        "shuffle_draw_pile" => {
            require_keys(
                obj,
                &["op", "owner", "preserve_known_contents", "reveal_order"],
            )?;
            if !as_bool(&obj["preserve_known_contents"])? || as_bool(&obj["reveal_order"])? {
                return Err("invalid shuffle visibility policy".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::Shuffle(Shuffle {
                owner: decode_target(&obj["owner"])?,
            })))
        }
        "choose_cards" => {
            require_keys(
                obj,
                &[
                    "op",
                    "owner",
                    "zone",
                    "minimum",
                    "maximum",
                    "body",
                    "filter",
                    "timing",
                    "after_selection",
                    "condition",
                    "order_by",
                ],
            )?;
            Ok(RuntimeRule::Ast(Rule::ChooseCards(ChooseCards {
                owner: decode_target(&obj["owner"])?,
                zone: ensure_enum(
                    as_str(&obj["zone"])?,
                    &["hand", "draw", "discard", "exhaust"],
                )?,
                filter: decode_card_filter(&obj["filter"])?,
                minimum: decode_quantity_val(&obj["minimum"])?,
                maximum: decode_quantity_val(&obj["maximum"])?,
                order_by: ensure_enum(as_str(&obj["order_by"])?, &["source", "energy_desc"])?,
                timing: ensure_enum(as_str(&obj["timing"])?, &["ordered", "simultaneous"])?,
                condition: decode_condition_val(&obj["condition"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
                after_selection: Some(Box::new(
                    decode_runtime_rule(&obj["after_selection"])?.into_rule(),
                )),
            })))
        }
        "choose_option" => {
            require_keys(obj, &["op", "owner", "options"])?;
            let options = as_array(&obj["options"])?
                .iter()
                .map(|r| Ok(decode_runtime_rule(r)?.into_rule()))
                .collect::<Result<Vec<_>, String>>()?;
            Ok(RuntimeRule::Ast(Rule::ChooseOption(ChooseOption {
                owner: decode_target(&obj["owner"])?,
                options,
            })))
        }
        "choose_player" | "each_player" => {
            require_keys(obj, &["op", "owner", "body", "scope", "auto_single"])?;
            if as_str(&obj["scope"])? != "living_players" {
                return Err("invalid player scope".to_owned());
            }
            Ok(RuntimeRule::Ast(Rule::ChoosePlayer(ChoosePlayer {
                owner: decode_target(&obj["owner"])?,
                all: op == "each_player",
                auto_single: as_bool(&obj["auto_single"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
            })))
        }
        "choose_enemy" => {
            require_keys(
                obj,
                &[
                    "op", "owner", "scope", "body", "exclude", "optional", "if_none",
                ],
            )?;
            Ok(RuntimeRule::Ast(Rule::ChooseEnemy(ChooseEnemy {
                owner: decode_target(&obj["owner"])?,
                scope: ensure_enum(as_str(&obj["scope"])?, &["enemy", "enemy_row"])?,
                exclude: as_array(&obj["exclude"])?
                    .iter()
                    .map(decode_target)
                    .collect::<Result<Vec<_>, _>>()?,
                optional: as_bool(&obj["optional"])?,
                body: Box::new(decode_runtime_rule(&obj["body"])?.into_rule()),
                if_none: Box::new(decode_runtime_rule(&obj["if_none"])?.into_rule()),
            })))
        }
        other => {
            let allowed_effects = [
                "defeat_if_hp_at_most",
                "gain_miracles",
                "spend_miracles",
                "apply_poison",
                "roll_die",
                "reroll_enemy_die",
                "gain_strength",
                "lose_strength",
                "apply_weak",
                "remove_weak",
                "apply_vulnerable",
                "remove_vulnerable",
                "damage",
                "gain_block",
                "lose_block",
                "lose_hp",
                "heal",
                "gain_energy",
                "gain_gold",
                "lose_gold",
                "lose_energy",
                "spend_energy",
                "draw",
            ];
            let op_name = ensure_enum(other, &allowed_effects)?;
            let target_val = obj.get("target").ok_or("Effect missing target")?;
            let is_selection = target_val
                .as_object()
                .is_some_and(|m| m.contains_key("scope"));
            let mut expected = vec!["op", "target", "amount"];
            if op_name == "reroll_enemy_die" {
                expected.extend(["scope", "retriggers_lock"]);
            } else if op_name == "damage" && obj.contains_key("source") {
                expected.push("source");
            } else if is_selection && op_name == "apply_poison" {
                expected.push("scarce_allocation");
            }
            require_keys(obj, &expected)?;

            if is_selection
                && op_name == "apply_poison"
                && as_str(&obj["scarce_allocation"])? != "random_target_order"
            {
                return Err("invalid scarce Poison allocation".to_owned());
            }
            if op_name == "reroll_enemy_die"
                && (as_str(&obj["scope"])? != "enemy_intents" || as_bool(&obj["retriggers_lock"])?)
            {
                return Err("invalid enemy die reroll policy".to_owned());
            }

            let target = if is_selection {
                EffectTarget::Selection(decode_enemy_selection(target_val)?)
            } else {
                EffectTarget::Target(decode_target(target_val)?)
            };
            let source = if expected.contains(&"source") {
                Some(decode_target(&obj["source"])?)
            } else {
                None
            };
            let amount = decode_quantity_val(&obj["amount"])?;
            Ok(RuntimeRule::Ast(Rule::Effect(Effect {
                op: op_name,
                target,
                amount,
                source,
            })))
        }
    }
}

// --- Action & CombatAction ---

fn encode_action_val(a: &Action) -> Value {
    json!({
        "op": "play_card",
        "copy": a.copy,
        "target": a.target,
        "x_energy": a.x_energy,
    })
}

fn decode_action_val(val: &Value) -> Result<Action, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["op", "copy", "target", "x_energy"])?;
    if as_str(&obj["op"])? != "play_card" {
        return Err("unknown action".to_owned());
    }
    let copy = as_str(&obj["copy"])?;
    let target = opt_str(&obj["target"])?;
    let x_energy = if obj["x_energy"].is_null() {
        None
    } else {
        Some(as_nonneg_i64(&obj["x_energy"])?)
    };
    Action::play_card(copy, target, x_energy)
}

fn encode_combat_action_val(a: &CombatAction) -> Result<Value, String> {
    Ok(match a {
        CombatAction::EndTurn => json!({ "op": "end_turn" }),
        CombatAction::LockDie => json!({ "op": "lock_die" }),
        CombatAction::FaceRow(row) => json!({ "op": "face_row", "row": row }),
        CombatAction::DieControl { id, choice } => json!({
            "op": "die_control",
            "id": id,
            "choice": choice,
        }),
        CombatAction::Reaction(id) => json!({ "op": "reaction", "id": id }),
        CombatAction::DiscardPotion(idx) => json!({ "op": "discard_potion", "index": idx }),
        CombatAction::SkipPotionOffer(idx) => json!({ "op": "skip_potion_offer", "index": idx }),
        CombatAction::ClaimPotionOffer(idx) => json!({ "op": "claim_potion_offer", "index": idx }),
        CombatAction::UsePotion(idx) => json!({ "op": "use_potion", "index": idx }),
        CombatAction::UseMiracle => json!({ "op": "use_miracle" }),
        CombatAction::Discard(copy) => json!({ "op": "discard", "copy": copy }),
        CombatAction::ChooseCards(cards) => json!({ "op": "choose_cards", "cards": cards }),
        CombatAction::ChooseScryDiscards(cards) => {
            json!({ "op": "choose_scry_discards", "cards": cards })
        }
        CombatAction::ChooseShivOverflow(targets) => {
            json!({ "op": "choose_shiv_overflow", "targets": targets })
        }
        CombatAction::UseShiv(target) => json!({ "op": "use_shiv", "target": target }),
        CombatAction::UseRelic(key) => json!({ "op": "use_relic", "key": key }),
        CombatAction::ActivatePower(key) => json!({ "op": "activate_power", "key": key }),
        CombatAction::ChooseOption(idx) => json!({ "op": "choose_option", "index": idx }),
        CombatAction::ChoosePlayer(target) => json!({ "op": "choose_player", "target": target }),
        CombatAction::ChooseEnemy(sel) => json!({ "op": "choose_enemy", "target": sel }),
        CombatAction::Play(action) => json!({
            "op": "play",
            "action": wrap_envelope("action", encode_action_val(action)),
        }),
    })
}

fn decode_combat_action_val(val: &Value) -> Result<CombatAction, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("combat_action missing op")?)?;
    match op {
        "use_relic" => {
            require_keys(obj, &["op", "key"])?;
            Ok(CombatAction::UseRelic(as_str(&obj["key"])?.to_owned()))
        }
        "activate_power" => {
            require_keys(obj, &["op", "key"])?;
            Ok(CombatAction::ActivatePower(as_str(&obj["key"])?.to_owned()))
        }
        "lock_die" => {
            require_keys(obj, &["op"])?;
            Ok(CombatAction::LockDie)
        }
        "face_row" => {
            require_keys(obj, &["op", "row"])?;
            Ok(CombatAction::FaceRow(as_nonneg_usize(&obj["row"])?))
        }
        "die_control" => {
            require_keys(obj, &["op", "id", "choice"])?;
            let id = as_str(&obj["id"])?.to_owned();
            let choice = if obj["choice"].is_null() {
                None
            } else {
                let c = as_i64(&obj["choice"])?;
                if !(1..=6).contains(&c) {
                    return Err("invalid die-control choice".to_owned());
                }
                Some(c)
            };
            Ok(CombatAction::DieControl { id, choice })
        }
        "discard_potion" | "skip_potion_offer" | "claim_potion_offer" => {
            require_keys(obj, &["op", "index"])?;
            let idx = as_nonneg_usize(&obj["index"])?;
            Ok(match op {
                "discard_potion" => CombatAction::DiscardPotion(idx),
                "skip_potion_offer" => CombatAction::SkipPotionOffer(idx),
                _ => CombatAction::ClaimPotionOffer(idx),
            })
        }
        "use_potion" => {
            require_keys(obj, &["op", "index"])?;
            Ok(CombatAction::UsePotion(as_nonneg_usize(&obj["index"])?))
        }
        "use_miracle" => {
            require_keys(obj, &["op"])?;
            Ok(CombatAction::UseMiracle)
        }
        "end_turn" => {
            require_keys(obj, &["op"])?;
            Ok(CombatAction::EndTurn)
        }
        "reaction" => {
            require_keys(obj, &["op", "id"])?;
            let id = u64::try_from(as_nonneg_i64(&obj["id"])?)
                .map_err(|_| "invalid reaction id".to_owned())?;
            Ok(CombatAction::Reaction(id))
        }
        "discard" => {
            require_keys(obj, &["op", "copy"])?;
            Ok(CombatAction::Discard(as_str(&obj["copy"])?.to_owned()))
        }
        "choose_cards" | "choose_scry_discards" => {
            require_keys(obj, &["op", "cards"])?;
            let cards = as_array(&obj["cards"])?
                .iter()
                .map(|v| Ok(as_str(v)?.to_owned()))
                .collect::<Result<Vec<_>, String>>()?;
            let uniq: BTreeSet<&str> = cards.iter().map(String::as_str).collect();
            if uniq.len() != cards.len() {
                return Err("invalid selected copies".to_owned());
            }
            if op == "choose_cards" {
                Ok(CombatAction::ChooseCards(cards))
            } else {
                Ok(CombatAction::ChooseScryDiscards(cards))
            }
        }
        "choose_shiv_overflow" => {
            require_keys(obj, &["op", "targets"])?;
            let targets = as_array(&obj["targets"])?
                .iter()
                .map(|v| Ok(as_str(v)?.to_owned()))
                .collect::<Result<Vec<_>, String>>()?;
            if targets.len() > 1 {
                return Err("invalid Shiv overflow target".to_owned());
            }
            Ok(CombatAction::ChooseShivOverflow(targets))
        }
        "choose_option" => {
            require_keys(obj, &["op", "index"])?;
            Ok(CombatAction::ChooseOption(as_nonneg_usize(&obj["index"])?))
        }
        "choose_player" => {
            require_keys(obj, &["op", "target"])?;
            Ok(CombatAction::ChoosePlayer(
                as_str(&obj["target"])?.to_owned(),
            ))
        }
        "choose_enemy" => {
            require_keys(obj, &["op", "target"])?;
            let target = if let Some(s) = obj["target"].as_str() {
                ChooseEnemyTarget::Single(s.to_owned())
            } else {
                let arr = as_array(&obj["target"])?;
                if arr.len() > 1 {
                    return Err("invalid selected enemy".to_owned());
                }
                let list = arr
                    .iter()
                    .map(|v| Ok(as_str(v)?.to_owned()))
                    .collect::<Result<Vec<_>, String>>()?;
                ChooseEnemyTarget::Optional(list)
            };
            Ok(CombatAction::ChooseEnemy(target))
        }
        "use_shiv" => {
            require_keys(obj, &["op", "target"])?;
            Ok(CombatAction::UseShiv(as_str(&obj["target"])?.to_owned()))
        }
        "play" => {
            require_keys(obj, &["op", "action"])?;
            let inner = unwrap_envelope(&obj["action"], "action")?;
            Ok(CombatAction::Play(decode_action_val(inner)?))
        }
        _ => Err("unknown combat action".to_owned()),
    }
}

// --- State ---

fn encode_state_val(state: &State) -> Result<Value, String> {
    let mut map = Map::new();

    let mut card_instances = Map::new();
    for (copy, card) in &state.card_instances {
        card_instances.insert(copy.clone(), encode_card_val(card)?);
    }
    map.insert("card_instances".to_owned(), Value::Object(card_instances));
    map.insert(
        "next_card_instance".to_owned(),
        json!(state.next_card_instance),
    );

    let mut card_copies = Map::new();
    for (copy, entry) in &state.card_copies {
        let val = if let Some(history) = entry.history {
            json!({
                "owner": entry.owner,
                "source": entry.source,
                "history": history,
            })
        } else {
            json!({
                "owner": entry.owner,
                "source": entry.source,
            })
        };
        card_copies.insert(copy.clone(), val);
    }
    map.insert("card_copies".to_owned(), Value::Object(card_copies));

    let mut snapshots = Map::new();
    for (copy, entry) in &state.card_play_snapshots {
        snapshots.insert(
            copy.clone(),
            json!({
                "owner": entry.owner,
                "entered": entry.entered,
                "fixed_zero": entry.fixed_zero,
                "card": encode_card_val(&entry.card)?,
                "x_energy": literal_q("energy", entry.x_energy),
            }),
        );
    }
    map.insert("card_play_snapshots".to_owned(), Value::Object(snapshots));

    let history = state
        .card_history
        .iter()
        .map(|entry| {
            Ok::<_, String>(json!({
                "id": entry.id,
                "owner": entry.owner,
                "source": entry.source,
                "fixed_zero": entry.fixed_zero,
                "card": encode_card_val(&entry.card)?,
                "x_energy": literal_q("energy", entry.x_energy),
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;
    map.insert("card_history".to_owned(), Value::Array(history));
    map.insert("play_stack".to_owned(), json!(state.play_stack));
    map.insert(
        "next_card_history".to_owned(),
        json!(state.next_card_history),
    );

    let mut attachments = Map::new();
    for (card, entry) in &state.card_attachments {
        attachments.insert(
            card.clone(),
            json!({
                "id": entry.id,
                "owner": entry.owner,
                "target": entry.target,
                "phase": entry.phase,
                "power": encode_power_val(&entry.power)?,
                "damage": literal_q("damage", entry.damage),
            }),
        );
    }
    map.insert("card_attachments".to_owned(), Value::Object(attachments));
    map.insert(
        "next_card_attachment".to_owned(),
        json!(state.next_card_attachment),
    );
    map.insert("hp_loss_guards".to_owned(), json!(state.hp_loss_guards));
    map.insert("actors".to_owned(), json!(state.actors));
    map.insert("stances".to_owned(), json!(state.stances));
    map.insert("shivs".to_owned(), json!(state.shivs));
    map.insert("poison".to_owned(), json!(state.poison));
    map.insert("enemy_layout".to_owned(), json!(state.enemy_layout));

    let mut intents = Map::new();
    for (id, rule) in &state.enemy_intents {
        intents.insert(id.clone(), encode_runtime_rule(rule)?);
    }
    map.insert("enemy_intents".to_owned(), Value::Object(intents));

    let mut summons = Map::new();
    for (id, entry) in &state.summons {
        summons.insert(
            id.clone(),
            json!({
                "definition": encode_enemy_definition_val(&entry.definition)?,
                "owner": entry.owner,
                "group": entry.group,
                "placement": entry.placement,
                "index": entry.index,
            }),
        );
    }
    map.insert("summons".to_owned(), Value::Object(summons));
    map.insert("summon_pools".to_owned(), json!(state.summon_pools));
    map.insert("next_summon".to_owned(), json!(state.next_summon));

    let mut arrivals = Map::new();
    for (id, rules) in &state.death_arrivals {
        arrivals.insert(
            id.clone(),
            Value::Array(
                rules
                    .iter()
                    .map(encode_runtime_rule)
                    .collect::<Result<Vec<_>, _>>()?,
            ),
        );
    }
    map.insert("death_arrivals".to_owned(), Value::Object(arrivals));
    map.insert("enemy_jumps".to_owned(), json!(state.enemy_jumps));
    map.insert("escaped".to_owned(), json!(state.escaped));

    let mut regrowing = Map::new();
    for (owner, power) in &state.regrowing {
        regrowing.insert(owner.clone(), encode_power_val(power)?);
    }
    map.insert("regrowing".to_owned(), Value::Object(regrowing));
    map.insert("rng".to_owned(), json!(state.rng.state()));
    map.insert("zones".to_owned(), json!(state.zones));
    map.insert(
        "reactions".to_owned(),
        encode_reactions_val(&state.reactions)?,
    );
    map.insert("die".to_owned(), json!(state.die));

    let mut controls = Map::new();
    for (id, ctrl) in &state.die_controls {
        controls.insert(id.clone(), encode_die_control_val(ctrl)?);
    }
    map.insert("die_controls".to_owned(), Value::Object(controls));
    map.insert("die_control_uses".to_owned(), json!(state.die_control_uses));

    map.insert(
        "potion_deck".to_owned(),
        match &state.potion_deck {
            None => Value::Null,
            Some(deck) => Value::Array(
                deck.iter()
                    .map(encode_potion_val)
                    .collect::<Result<Vec<_>, _>>()?,
            ),
        },
    );

    let mut potion_offers = Map::new();
    for (owner, offers) in &state.potion_offers {
        potion_offers.insert(
            owner.clone(),
            Value::Array(
                offers
                    .iter()
                    .map(encode_potion_val)
                    .collect::<Result<Vec<_>, _>>()?,
            ),
        );
    }
    map.insert("potion_offers".to_owned(), Value::Object(potion_offers));

    map.insert(
        "run_item_request".to_owned(),
        match &state.run_item_request {
            None => Value::Null,
            Some(req) => encode_rule_ref(&Rule::RunItemHandoff(req.clone()))?,
        },
    );

    let mut potions = Map::new();
    for (owner, inv) in &state.potions {
        potions.insert(
            owner.clone(),
            json!({
                "limit": inv.limit,
                "items": inv.items.iter().map(encode_potion_val).collect::<Result<Vec<_>, _>>()?,
            }),
        );
    }
    map.insert("potions".to_owned(), Value::Object(potions));

    map.insert(
        "pending_choice".to_owned(),
        encode_pending_choice(&state.pending_choice)?,
    );

    let continuations = state
        .reaction_continuations
        .iter()
        .map(|frame| {
            Ok::<_, String>(json!({
                "body": encode_runtime_rule(&frame.body)?,
                "combat": frame.combat,
                "catalog": frame.catalog.as_ref().map(|c| Ok::<_, String>(wrap_envelope("catalog", encode_catalog_val(c)?))).transpose()?,
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;
    map.insert(
        "reaction_continuations".to_owned(),
        Value::Array(continuations),
    );
    map.insert("turn_stats".to_owned(), json!(state.turn_stats));
    map.insert("combat_stats".to_owned(), json!(state.combat_stats));

    let mut powers = Map::new();
    for (owner, entries) in &state.powers {
        let mut pmap = Map::new();
        for (key, entry) in entries {
            pmap.insert(
                key.clone(),
                json!({
                    "definition": encode_power_val(&entry.definition)?,
                    "stacks": entry.stacks,
                }),
            );
        }
        powers.insert(owner.clone(), Value::Object(pmap));
    }
    map.insert("powers".to_owned(), Value::Object(powers));

    if !state.enemy_die_intents.is_empty() {
        let mut die_intents = Map::new();
        for (id, groups) in &state.enemy_die_intents {
            let glist = groups
                .iter()
                .map(|g| {
                    Ok::<_, String>(json!({
                        "faces": g.faces,
                        "body": encode_runtime_rule(&g.body)?,
                    }))
                })
                .collect::<Result<Vec<_>, _>>()?;
            die_intents.insert(id.clone(), Value::Array(glist));
        }
        map.insert("enemy_die_intents".to_owned(), Value::Object(die_intents));
    }

    Ok(Value::Object(map))
}

fn encode_reactions_val(r: &ReactionState) -> Result<Value, String> {
    let mut triggers = Map::new();
    for (id, trigger) in &r.triggers {
        triggers.insert(id.clone(), encode_trigger_val(trigger)?);
    }
    let pending = r
        .pending
        .iter()
        .map(|p| {
            Ok::<_, String>(json!({
                "id": p.id,
                "batch": p.batch,
                "trigger": p.trigger,
                "body": encode_runtime_rule(&p.body)?,
                "condition": encode_condition_val(&p.condition)?,
            }))
        })
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "triggers": Value::Object(triggers),
        "pending": Value::Array(pending),
        "turn_uses": r.turn_uses,
        "combat_uses": r.combat_uses,
        "next_id": r.next_id,
        "next_batch": r.next_batch,
        "one_shots": r.one_shots,
        "next_schedule": r.next_schedule,
    }))
}

fn decode_reactions_val(val: &Value) -> Result<ReactionState, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "triggers",
            "pending",
            "turn_uses",
            "combat_uses",
            "next_id",
            "next_batch",
            "one_shots",
            "next_schedule",
        ],
    )?;

    let mut triggers = BTreeMap::new();
    for (id, tval) in as_object(&obj["triggers"])? {
        triggers.insert(id.clone(), decode_trigger_val(tval)?);
    }

    let pending = as_array(&obj["pending"])?
        .iter()
        .map(|p| {
            let pobj = as_object(p)?;
            require_keys(pobj, &["id", "batch", "trigger", "body", "condition"])?;
            Ok::<_, String>(PendingReaction {
                id: u64::try_from(as_nonneg_i64(&pobj["id"])?)
                    .map_err(|_| "invalid reaction id".to_owned())?,
                batch: u64::try_from(as_nonneg_i64(&pobj["batch"])?)
                    .map_err(|_| "invalid reaction batch".to_owned())?,
                trigger: as_str(&pobj["trigger"])?.to_owned(),
                body: decode_runtime_rule(&pobj["body"])?,
                condition: decode_condition_val(&pobj["condition"])?,
            })
        })
        .collect::<Result<Vec<_>, _>>()?;

    let next_id =
        u64::try_from(as_nonneg_i64(&obj["next_id"])?).map_err(|_| "invalid next_id".to_owned())?;
    let next_batch = u64::try_from(as_nonneg_i64(&obj["next_batch"])?)
        .map_err(|_| "invalid next_batch".to_owned())?;
    let next_schedule = u64::try_from(as_nonneg_i64(&obj["next_schedule"])?)
        .map_err(|_| "invalid next_schedule".to_owned())?;

    let one_shots = as_array(&obj["one_shots"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;
    let mut sorted_oneshots = one_shots.clone();
    sorted_oneshots.sort();
    sorted_oneshots.dedup();
    if sorted_oneshots != one_shots {
        return Err("inconsistent one-shot ability registry".to_owned());
    }
    for id in &one_shots {
        if !triggers.contains_key(id) {
            return Err("one_shot missing trigger".to_owned());
        }
        let num_str = id
            .strip_prefix("@scheduled/")
            .ok_or_else(|| "invalid one_shot prefix".to_owned())?;
        let n: u64 = num_str
            .parse()
            .map_err(|_| "invalid one_shot number".to_owned())?;
        if n >= next_schedule || format!("@scheduled/{n}") != *id {
            return Err("inconsistent one-shot ability registry".to_owned());
        }
    }

    let mut prev_id = None;
    let mut prev_batch = None;
    for p in &pending {
        if p.id >= next_id || p.batch >= next_batch {
            return Err("inconsistent reaction queue".to_owned());
        }
        if let Some(pi) = prev_id {
            if p.id <= pi {
                return Err("reaction pending IDs must be strictly increasing".to_owned());
            }
        }
        if let Some(pb) = prev_batch {
            if p.batch < pb {
                return Err("reaction pending batches must be nondecreasing".to_owned());
            }
        }
        prev_id = Some(p.id);
        prev_batch = Some(p.batch);
    }

    let mut turn_uses = BTreeMap::new();
    for (k, v) in as_object(&obj["turn_uses"])? {
        turn_uses.insert(k.clone(), as_nonneg_i64(v)?);
    }
    let mut combat_uses = BTreeMap::new();
    for (k, v) in as_object(&obj["combat_uses"])? {
        combat_uses.insert(k.clone(), as_nonneg_i64(v)?);
    }

    Ok(ReactionState {
        triggers: triggers.into(),
        pending,
        turn_uses,
        combat_uses,
        next_id,
        next_batch,
        one_shots,
        next_schedule,
    })
}

fn encode_pending_choice(choice: &Option<PendingChoice>) -> Result<Value, String> {
    let Some(c) = choice else {
        return Ok(Value::Null);
    };
    Ok(json!({
        "spec": encode_runtime_rule(&c.spec)?,
        "minimum": c.minimum,
        "maximum": c.maximum,
        "candidates": c.candidates,
        "continuation": c.continuation.iter().map(encode_runtime_rule).collect::<Result<Vec<_>, _>>()?,
        "completion": c.completion.as_ref().map(|comp| Ok::<_, String>(json!({
            "owner": comp.owner,
            "copy": comp.copy,
            "card": encode_card_val(&comp.card)?,
        }))).transpose()?,
        "ethereal": c.ethereal,
        "catalog": c.catalog.as_ref().map(|cat| Ok::<_, String>(wrap_envelope("catalog", encode_catalog_val(cat)?))).transpose()?,
    }))
}

fn decode_pending_choice(val: &Value) -> Result<Option<PendingChoice>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "spec",
            "minimum",
            "maximum",
            "candidates",
            "continuation",
            "completion",
            "ethereal",
            "catalog",
        ],
    )?;
    let spec = decode_runtime_rule(&obj["spec"])?;
    let is_option = matches!(spec, RuntimeRule::Ast(Rule::ChooseOption(_)));
    let valid_spec = matches!(
        spec,
        RuntimeRule::Ast(
            Rule::ChooseCards(_)
                | Rule::ChooseEnemy(_)
                | Rule::ChoosePlayer(_)
                | Rule::ChooseOption(_)
                | Rule::Scry(_)
        )
    ) || matches!(&spec, RuntimeRule::Ast(Rule::Shivs(s)) if s.op == "shiv_overflow");
    if !valid_spec {
        return Err("invalid choice spec".to_owned());
    }

    let minimum = as_nonneg_usize(&obj["minimum"])?;
    let maximum = as_nonneg_usize(&obj["maximum"])?;
    let candidates_arr = as_array(&obj["candidates"])?;
    let mut candidates = Vec::with_capacity(candidates_arr.len());
    let mut seen = BTreeSet::new();
    for v in candidates_arr {
        let cand = if is_option {
            ChoiceCandidate::Index(as_nonneg_usize(v)?)
        } else {
            ChoiceCandidate::Id(as_str(v)?.to_owned())
        };
        if !seen.insert(cand.clone()) {
            return Err("duplicate candidate in pending choice".to_owned());
        }
        candidates.push(cand);
    }
    if matches!(&spec, RuntimeRule::Ast(Rule::ChooseCards(choice)) if choice.zone == "discard") {
        candidates.sort();
    }

    if minimum > maximum || maximum > candidates.len() || maximum == 0 {
        return Err("invalid pending choice bounds".to_owned());
    }
    let continuation = as_array(&obj["continuation"])?
        .iter()
        .map(decode_runtime_rule)
        .collect::<Result<Vec<_>, _>>()?;
    let completion = if obj["completion"].is_null() {
        None
    } else {
        let cobj = as_object(&obj["completion"])?;
        require_keys(cobj, &["owner", "copy", "card"])?;
        Some(CardCompletion {
            owner: as_str(&cobj["owner"])?.to_owned(),
            copy: as_str(&cobj["copy"])?.to_owned(),
            card: decode_card_val(&cobj["card"])?,
        })
    };
    let catalog = if obj["catalog"].is_null() {
        None
    } else {
        Some(decode_catalog_val(unwrap_envelope(
            &obj["catalog"],
            "catalog",
        )?)?)
    };
    Ok(Some(PendingChoice {
        spec,
        minimum,
        maximum,
        candidates,
        continuation,
        completion,
        catalog,
        ethereal: as_bool(&obj["ethereal"])?,
    }))
}

fn decode_state_val(val: &Value) -> Result<State, String> {
    let mut data = as_object(val)?.clone();
    let defaults: &[(&str, Value)] = &[
        ("hp_loss_guards", json!({})),
        ("potions", json!({})),
        ("potion_deck", Value::Null),
        ("potion_offers", json!({})),
        ("run_item_request", Value::Null),
        ("enemy_die_intents", json!({})),
        ("summons", json!({})),
        ("summon_pools", json!({})),
        ("next_summon", json!(1)),
        ("death_arrivals", json!({})),
        ("enemy_jumps", json!({})),
        ("regrowing", json!({})),
        ("escaped", json!([])),
        ("play_stack", json!([])),
    ];
    for (k, v) in defaults {
        if !data.contains_key(*k) {
            data.insert((*k).to_owned(), v.clone());
        }
    }
    require_keys(
        &data,
        &[
            "actors",
            "card_instances",
            "next_card_instance",
            "card_copies",
            "card_play_snapshots",
            "card_history",
            "play_stack",
            "next_card_history",
            "card_attachments",
            "next_card_attachment",
            "hp_loss_guards",
            "stances",
            "shivs",
            "poison",
            "enemy_layout",
            "enemy_intents",
            "enemy_die_intents",
            "summons",
            "summon_pools",
            "next_summon",
            "death_arrivals",
            "enemy_jumps",
            "regrowing",
            "escaped",
            "rng",
            "zones",
            "reactions",
            "die",
            "die_controls",
            "die_control_uses",
            "powers",
            "potions",
            "potion_deck",
            "potion_offers",
            "run_item_request",
            "pending_choice",
            "reaction_continuations",
            "turn_stats",
            "combat_stats",
        ],
    )?;

    let mut actors = BTreeMap::new();
    for (id, fields) in as_object(&data["actors"])? {
        let mut fobj = as_object(fields)?.clone();
        for (k, v) in [
            ("orb_slots", json!(0)),
            ("orbs", json!([])),
            ("orb_board", Value::Null),
            ("enemy_traits", json!([])),
        ] {
            if !fobj.contains_key(k) {
                fobj.insert(k.to_owned(), v);
            }
        }
        require_keys(
            &fobj,
            &[
                "role",
                "enemy_traits",
                "miracles",
                "orb_board",
                "orb_slots",
                "orbs",
                "hp",
                "max_hp",
                "hp_lost_this_turn",
                "hp_loss_cap_remaining",
                "block",
                "energy",
                "gold",
                "strength",
                "weak",
                "vulnerable",
            ],
        )?;
        let mut actor: Actor =
            serde_json::from_value(Value::Object(fobj)).map_err(|e| format!("Actor: {e}"))?;
        actor.validate()?;
        actors.insert(id.clone(), actor);
    }

    let rng_seed = as_u64(&data["rng"])?;
    let mut state = State::new(actors, 0)?;
    state.rng = Rng::from_state(rng_seed);

    for (id, zval) in as_object(&data["zones"])? {
        let zobj = as_object(zval)?;
        require_keys(
            zobj,
            &[
                "supply",
                "draw",
                "hand",
                "discard",
                "exhaust",
                "playing",
                "powers",
                "scry",
                "attached",
                "draw_blocked",
                "retained",
                "retain_grants",
                "free_grants",
                "cost_discounts",
                "known_top",
                "known_draw",
            ],
        )?;
        let zones: Zones =
            serde_json::from_value(zval.clone()).map_err(|e| format!("Zones: {e}"))?;
        state.put_zones(id, zones)?;
    }

    let stances_obj = as_object(&data["stances"])?;
    let expected_players: BTreeSet<String> = state
        .actors
        .iter()
        .filter(|(_, a)| a.role == ActorRole::Player)
        .map(|(id, _)| id.clone())
        .collect();
    let actual_stance_keys: BTreeSet<String> = stances_obj.keys().cloned().collect();
    if actual_stance_keys != expected_players {
        return Err("stances must cover exactly the player actors".to_owned());
    }
    for (owner, sval) in stances_obj {
        let stance: Stance =
            serde_json::from_value(sval.clone()).map_err(|e| format!("Stance: {e}"))?;
        state.put_stance(owner, stance)?;
    }

    let shivs_obj = as_object(&data["shivs"])?;
    let actual_shiv_keys: BTreeSet<String> = shivs_obj.keys().cloned().collect();
    if actual_shiv_keys != expected_players {
        return Err("shivs must cover exactly the player actors".to_owned());
    }
    for (owner, nval) in shivs_obj {
        let n = as_i64(nval)?;
        if !(0..=5).contains(&n) {
            return Err("Shiv count must be in 0..=5".to_owned());
        }
        state.shivs.insert(owner.clone(), n);
    }

    let mut layout_obj = as_object(&data["enemy_layout"])?.clone();
    if !layout_obj.contains_key("player_rows") {
        layout_obj.insert("player_rows".to_owned(), json!({}));
    }
    if layout_obj.contains_key("boss") && !layout_obj.contains_key("bosses") {
        if let Some(boss) = layout_obj.remove("boss") {
            let bosses = if boss.is_null() {
                json!([])
            } else {
                json!([boss])
            };
            layout_obj.insert("bosses".to_owned(), bosses);
        }
    }
    require_keys(&layout_obj, &["rows", "bosses", "player_rows"])?;
    let layout: EnemyLayout = serde_json::from_value(Value::Object(layout_obj))
        .map_err(|e| format!("EnemyLayout: {e}"))?;
    layout.validate(&state.actors)?;
    state.enemy_layout = layout;

    let die_obj = as_object(&data["die"])?;
    require_keys(die_obj, &["face", "initial", "locked", "pending"])?;
    let die: Die = serde_json::from_value(data["die"].clone()).map_err(|e| format!("Die: {e}"))?;
    die.validate()?;
    state.die = die;

    for (id, ctrl_val) in as_object(&data["die_controls"])? {
        state
            .die_controls
            .insert(id.clone(), decode_die_control_val(ctrl_val)?);
    }
    for (id, uval) in as_object(&data["die_control_uses"])? {
        let uses = as_nonneg_i64(uval)?;
        let ctrl = state
            .die_controls
            .get(id)
            .ok_or_else(|| "invalid die-control usage".to_owned())?;
        if uses > ctrl.max_uses {
            return Err("die-control uses exceed max_uses".to_owned());
        }
        state.die_control_uses.insert(id.clone(), uses);
    }

    state.reactions = decode_reactions_val(&data["reactions"])?;

    for (copy, cval) in as_object(&data["card_instances"])? {
        state
            .card_instances
            .insert(copy.clone(), decode_card_val(cval)?);
    }
    state.next_card_instance = as_i64(&data["next_card_instance"])?;

    for (copy, eval) in as_object(&data["card_copies"])? {
        let eobj = as_object(eval)?;
        let entry = if eobj.contains_key("history") {
            require_keys(eobj, &["owner", "source", "history"])?;
            CardCopyEntry {
                owner: as_str(&eobj["owner"])?.to_owned(),
                source: opt_str(&eobj["source"])?,
                history: Some(as_i64(&eobj["history"])?),
            }
        } else {
            require_keys(eobj, &["owner", "source"])?;
            CardCopyEntry {
                owner: as_str(&eobj["owner"])?.to_owned(),
                source: Some(as_str(&eobj["source"])?.to_owned()),
                history: None,
            }
        };
        state.card_copies.insert(copy.clone(), entry);
    }

    for (copy, sval) in as_object(&data["card_play_snapshots"])? {
        let mut sobj = as_object(sval)?.clone();
        if !sobj.contains_key("fixed_zero") {
            sobj.insert("fixed_zero".to_owned(), json!(false));
        }
        require_keys(
            &sobj,
            &["owner", "card", "x_energy", "entered", "fixed_zero"],
        )?;
        state.card_play_snapshots.insert(
            copy.clone(),
            CardPlaySnapshot {
                owner: as_str(&sobj["owner"])?.to_owned(),
                card: decode_card_val(&sobj["card"])?,
                x_energy: decode_literal_q(&sobj["x_energy"], "energy")?,
                entered: as_bool(&sobj["entered"])?,
                fixed_zero: as_bool(&sobj["fixed_zero"])?,
            },
        );
    }

    for eval in as_array(&data["card_history"])? {
        let mut eobj = as_object(eval)?.clone();
        if !eobj.contains_key("fixed_zero") {
            eobj.insert("fixed_zero".to_owned(), json!(false));
        }
        require_keys(
            &eobj,
            &["id", "owner", "source", "card", "x_energy", "fixed_zero"],
        )?;
        state.card_history.push(CardHistoryEntry {
            id: as_i64(&eobj["id"])?,
            owner: as_str(&eobj["owner"])?.to_owned(),
            source: opt_str(&eobj["source"])?,
            card: decode_card_val(&eobj["card"])?,
            x_energy: decode_literal_q(&eobj["x_energy"], "energy")?,
            fixed_zero: as_bool(&eobj["fixed_zero"])?,
        });
    }
    state.next_card_history = as_i64(&data["next_card_history"])?;

    for pval in as_array(&data["play_stack"])? {
        let mut pobj = as_object(pval)?.clone();
        if !pobj.contains_key("retaliations") {
            pobj.insert("retaliations".to_owned(), json!({}));
        }
        require_keys(&pobj, &["owner", "copy", "kind", "retaliations"])?;
        let mut retaliations = BTreeMap::new();
        for (k, v) in as_object(&pobj["retaliations"])? {
            retaliations.insert(k.clone(), as_i64(v)?);
        }
        state.play_stack.push(PlayStackEntry {
            owner: as_str(&pobj["owner"])?.to_owned(),
            copy: opt_str(&pobj["copy"])?,
            kind: ensure_enum(as_str(&pobj["kind"])?, &CARD_KINDS)?,
            retaliations,
        });
    }

    for (card, aval) in as_object(&data["card_attachments"])? {
        let aobj = as_object(aval)?;
        require_keys(aobj, &["id", "owner", "target", "phase", "power", "damage"])?;
        let phase: AttachmentPhase =
            serde_json::from_value(aobj["phase"].clone()).map_err(|e| format!("phase: {e}"))?;
        state.card_attachments.insert(
            card.clone(),
            CardAttachmentEntry {
                id: as_i64(&aobj["id"])?,
                owner: as_str(&aobj["owner"])?.to_owned(),
                target: as_str(&aobj["target"])?.to_owned(),
                phase,
                power: decode_power_val(&aobj["power"])?,
                damage: decode_literal_q(&aobj["damage"], "damage")?,
            },
        );
    }
    state.next_card_attachment = as_i64(&data["next_card_attachment"])?;

    for (owner, gval) in as_object(&data["hp_loss_guards"])? {
        let guards = as_array(gval)?
            .iter()
            .map(|g| {
                let gobj = as_object(g)?;
                require_keys(gobj, &["card", "remaining"])?;
                Ok::<_, String>(HpLossGuardEntry {
                    card: as_str(&gobj["card"])?.to_owned(),
                    remaining: as_i64(&gobj["remaining"])?,
                })
            })
            .collect::<Result<Vec<_>, _>>()?;
        state.hp_loss_guards.insert(owner.clone(), guards);
    }

    for (id, rval) in as_object(&data["enemy_intents"])? {
        state
            .enemy_intents
            .insert(id.clone(), decode_runtime_rule(rval)?);
    }
    for (id, gval) in as_object(&data["enemy_die_intents"])? {
        let groups = as_array(gval)?
            .iter()
            .map(|g| {
                let gobj = as_object(g)?;
                require_keys(gobj, &["faces", "body"])?;
                let faces = as_array(&gobj["faces"])?
                    .iter()
                    .map(as_i64)
                    .collect::<Result<Vec<_>, _>>()?;
                Ok::<_, String>(EnemyDieIntent {
                    faces,
                    body: decode_runtime_rule(&gobj["body"])?,
                })
            })
            .collect::<Result<Vec<_>, _>>()?;
        state.enemy_die_intents.insert(id.clone(), groups);
    }

    for (id, sval) in as_object(&data["summons"])? {
        let sobj = as_object(sval)?;
        require_keys(
            sobj,
            &["definition", "owner", "group", "placement", "index"],
        )?;
        let placement: SummonPlacement = serde_json::from_value(sobj["placement"].clone())
            .map_err(|e| format!("placement: {e}"))?;
        state.summons.insert(
            id.clone(),
            SummonEntry {
                definition: decode_enemy_definition_val(&sobj["definition"])?,
                owner: as_str(&sobj["owner"])?.to_owned(),
                group: opt_str(&sobj["group"])?,
                placement,
                index: as_i64(&sobj["index"])?,
            },
        );
    }
    state.summon_pools = serde_json::from_value(data["summon_pools"].clone())
        .map_err(|e| format!("summon_pools: {e}"))?;
    state.next_summon = as_i64(&data["next_summon"])?;

    for (id, rval) in as_object(&data["death_arrivals"])? {
        let rules = as_array(rval)?
            .iter()
            .map(decode_runtime_rule)
            .collect::<Result<Vec<_>, _>>()?;
        state.death_arrivals.insert(id.clone(), rules);
    }
    state.enemy_jumps = serde_json::from_value(data["enemy_jumps"].clone())
        .map_err(|e| format!("enemy_jumps: {e}"))?;
    state.escaped =
        serde_json::from_value(data["escaped"].clone()).map_err(|e| format!("escaped: {e}"))?;

    for (owner, pval) in as_object(&data["regrowing"])? {
        state
            .regrowing
            .insert(owner.clone(), decode_power_val(pval)?);
    }
    state.poison =
        serde_json::from_value(data["poison"].clone()).map_err(|e| format!("poison: {e}"))?;

    state.pending_choice = decode_pending_choice(&data["pending_choice"])?;

    for fval in as_array(&data["reaction_continuations"])? {
        let fobj = as_object(fval)?;
        require_keys(fobj, &["body", "combat", "catalog"])?;
        state.reaction_continuations.push(ReactionContinuation {
            body: decode_runtime_rule(&fobj["body"])?,
            combat: as_bool(&fobj["combat"])?,
            catalog: if fobj["catalog"].is_null() {
                None
            } else {
                Some(decode_catalog_val(unwrap_envelope(
                    &fobj["catalog"],
                    "catalog",
                )?)?)
            },
        });
    }

    for (actor, tval) in as_object(&data["turn_stats"])? {
        let _ = state.actor(actor)?;
        let tobj = as_object(tval)?;
        require_keys(
            tobj,
            &[
                "cards_played",
                "attacks_played",
                "skills_played",
                "powers_played",
                "manual_discards",
                "discard_actions",
                "cards_exhausted",
                "cards_drawn",
                "hits_dealt",
                "stance_changes",
                "leftover_block",
            ],
        )?;
        let stats: TurnStats =
            serde_json::from_value(tval.clone()).map_err(|e| format!("TurnStats: {e}"))?;
        stats.validate()?;
        state.turn_stats.insert(actor.clone(), stats);
    }

    for (actor, cval) in as_object(&data["combat_stats"])? {
        let _ = state.actor(actor)?;
        let cobj = as_object(cval)?;
        require_keys(cobj, &["hp_lost", "rounds_started", "shuffles"])?;
        let stats: CombatStats =
            serde_json::from_value(cval.clone()).map_err(|e| format!("CombatStats: {e}"))?;
        stats.validate()?;
        state.combat_stats.insert(actor.clone(), stats);
    }

    for (owner, pmap_val) in as_object(&data["powers"])? {
        let _ = state.actor(owner)?;
        let mut pmap = BTreeMap::new();
        for (key, eval) in as_object(pmap_val)? {
            let eobj = as_object(eval)?;
            require_keys(eobj, &["definition", "stacks"])?;
            let definition = decode_power_val(&eobj["definition"])?;
            let stacks = as_i64(&eobj["stacks"])?;
            let is_budget = definition
                .restriction
                .as_ref()
                .is_some_and(|r| r.op == "card_play_budget");
            if &definition.key != key || !(stacks > 0 || (stacks == 0 && is_budget)) {
                return Err("invalid Power stack state".to_owned());
            }
            pmap.insert(
                key.clone(),
                PowerEntry {
                    definition: crate::types::Shared::new(definition),
                    stacks,
                },
            );
        }
        state.powers.insert(owner.clone(), pmap);
    }

    for (owner, ival) in as_object(&data["potions"])? {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("only players can own potions".to_owned());
        }
        let iobj = as_object(ival)?;
        require_keys(iobj, &["limit", "items"])?;
        let limit = as_nonneg_usize(&iobj["limit"])?;
        let items = as_array(&iobj["items"])?
            .iter()
            .map(decode_potion_val)
            .collect::<Result<Vec<_>, _>>()?;
        state
            .potions
            .insert(owner.clone(), PotionInventory::new(items, limit)?);
    }

    if !data["potion_deck"].is_null() {
        let deck = as_array(&data["potion_deck"])?
            .iter()
            .map(decode_potion_val)
            .collect::<Result<Vec<_>, _>>()?;
        state.potion_deck = Some(deck.into());
    }

    for (owner, oval) in as_object(&data["potion_offers"])? {
        if state.actor(owner)?.role != ActorRole::Player {
            return Err("only players can receive potion offers".to_owned());
        }
        let items = as_array(oval)?
            .iter()
            .map(decode_potion_val)
            .collect::<Result<Vec<_>, _>>()?;
        if items.is_empty() {
            return Err("invalid potion offer".to_owned());
        }
        state.potion_offers.insert(owner.clone(), items);
    }

    if !data["run_item_request"].is_null() {
        match decode_runtime_rule(&data["run_item_request"])? {
            RuntimeRule::Ast(Rule::RunItemHandoff(req)) => {
                let owner = match &req.owner {
                    Target::Id(id) => id.as_str(),
                    _ => return Err("invalid run item request owner".to_owned()),
                };
                if state.actor(owner)?.role != ActorRole::Player
                    || req.suspended_frames < 0
                    || (req.suspended_frames as usize) > state.reaction_continuations.len()
                {
                    return Err("invalid run item request".to_owned());
                }
                state.run_item_request = Some(req);
            }
            _ => return Err("invalid run item request rule".to_owned()),
        }
    }

    Catalog::validate_instances(&state, None)?;
    Ok(state)
}

// --- Combat ---

fn encode_encounter_reward(reward: &Option<EncounterReward>) -> Value {
    let Some(r) = reward else {
        return Value::Null;
    };
    let mut map = Map::new();
    map.insert("key".to_owned(), json!(r.key));
    map.insert("gold".to_owned(), json!(r.gold));
    map.insert("potion".to_owned(), json!(r.potion));
    map.insert("relic".to_owned(), json!(r.relic));
    map.insert("upgrade".to_owned(), json!(r.upgrade));
    if r.card_reward {
        map.insert("card_reward".to_owned(), json!(true));
    }
    Value::Object(map)
}

fn decode_encounter_reward(val: &Value) -> Result<Option<EncounterReward>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("card_reward") {
        obj.insert("card_reward".to_owned(), json!(false));
    }
    require_keys(
        &obj,
        &["key", "gold", "potion", "relic", "upgrade", "card_reward"],
    )?;
    let key = as_str(&obj["key"])?.to_owned();
    let gold = as_nonneg_i64(&obj["gold"])?;
    if key.is_empty() {
        return Err("invalid encounter reward key".to_owned());
    }
    Ok(Some(EncounterReward {
        struct_tag: StructTag::default(),
        key,
        gold,
        potion: as_bool(&obj["potion"])?,
        relic: as_bool(&obj["relic"])?,
        upgrade: as_bool(&obj["upgrade"])?,
        card_reward: as_bool(&obj["card_reward"])?,
    }))
}

fn encode_combat_val(c: &Combat) -> Result<Value, String> {
    let mut enemy_rules = Map::new();
    for (id, pattern) in &c.enemy_rules {
        enemy_rules.insert(id.clone(), encode_enemy_pattern_val(pattern)?);
    }
    Ok(json!({
        "state": wrap_envelope("state", encode_state_val(&c.state)?),
        "catalog": wrap_envelope("catalog", encode_catalog_val(&c.catalog)?),
        "player": c.player,
        "encounter_reward": encode_encounter_reward(&c.encounter_reward),
        "run_encounter": c.run_encounter,
        "enemy_order": c.enemy_order,
        "enemy_rules": Value::Object(enemy_rules),
        "enemy_tracks": c.enemy_tracks,
        "pending_intents": c.pending_intents,
        "phase": c.phase,
        "turn": c.turn,
        "hand_size": c.hand_size,
        "energy_per_turn": c.energy_per_turn,
        "remaining_enemies": c.remaining_enemies,
        "acting_enemy": c.acting_enemy,
        "end_protected": c.end_protected,
        "ethereal_reactions": c.ethereal_reactions,
        "wrath_end_pending": c.wrath_end_pending,
    }))
}

fn decode_combat_val(val: &Value) -> Result<Combat, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("encounter_reward") {
        obj.insert("encounter_reward".to_owned(), Value::Null);
    }
    if !obj.contains_key("run_encounter") {
        obj.insert("run_encounter".to_owned(), Value::Null);
    }
    require_keys(
        &obj,
        &[
            "state",
            "catalog",
            "player",
            "encounter_reward",
            "run_encounter",
            "enemy_order",
            "enemy_rules",
            "enemy_tracks",
            "pending_intents",
            "phase",
            "turn",
            "hand_size",
            "energy_per_turn",
            "remaining_enemies",
            "acting_enemy",
            "end_protected",
            "ethereal_reactions",
            "wrath_end_pending",
        ],
    )?;

    let state = decode_state_val(unwrap_envelope(&obj["state"], "state")?)?;
    let catalog = decode_catalog_val(unwrap_envelope(&obj["catalog"], "catalog")?)?;
    Catalog::validate_instances(&state, Some(&catalog))?;

    let mut enemy_rules = BTreeMap::new();
    for (id, pval) in as_object(&obj["enemy_rules"])? {
        enemy_rules.insert(id.clone(), decode_enemy_pattern_val(pval)?);
    }
    let mut enemy_tracks = BTreeMap::new();
    for (id, tval) in as_object(&obj["enemy_tracks"])? {
        let tobj = as_object(tval)?;
        require_keys(tobj, &["turns_taken", "forced_index", "selection"])?;
        let pattern = enemy_rules
            .get(id)
            .ok_or_else(|| format!("missing enemy rule for track {id}"))?;
        let turns_taken = as_nonneg_usize(&tobj["turns_taken"])?;
        let forced_index = if tobj["forced_index"].is_null() {
            None
        } else {
            let idx = as_nonneg_usize(&tobj["forced_index"])?;
            if idx >= pattern.script.len() {
                return Err("forced_index outside script".to_owned());
            }
            Some(idx)
        };
        let selection = if tobj["selection"].is_null() {
            None
        } else {
            let sobj = as_object(&tobj["selection"])?;
            require_keys(sobj, &["kind", "index"])?;
            let kind: EnemySelectionKind = serde_json::from_value(sobj["kind"].clone())
                .map_err(|e| format!("selection kind: {e}"))?;
            let index = as_nonneg_usize(&sobj["index"])?;
            let len = match kind {
                EnemySelectionKind::Script => pattern.script.len(),
                EnemySelectionKind::Die => pattern.die_moves.len(),
            };
            if index >= len {
                return Err("selected move outside enemy pattern".to_owned());
            }
            Some(EnemyTrackSelection { kind, index })
        };
        enemy_tracks.insert(
            id.clone(),
            EnemyTrack {
                turns_taken,
                forced_index,
                selection,
            },
        );
    }

    let phase: CombatPhase =
        serde_json::from_value(obj["phase"].clone()).map_err(|e| format!("phase: {e}"))?;
    let run_encounter = if obj["run_encounter"].is_null() {
        None
    } else {
        let n = as_i64(&obj["run_encounter"])?;
        if n <= 0 {
            return Err("invalid run encounter sequence".to_owned());
        }
        Some(n)
    };

    let mut combat = Combat {
        state,
        catalog,
        player: as_str(&obj["player"])?.to_owned(),
        enemy_order: serde_json::from_value(obj["enemy_order"].clone())
            .map_err(|e| format!("enemy_order: {e}"))?,
        enemy_rules: crate::types::SharedEnemyRules::new(enemy_rules),
        acting_enemy: opt_str(&obj["acting_enemy"])?,
        encounter_reward: decode_encounter_reward(&obj["encounter_reward"])?,
        run_encounter,
        phase,
        turn: as_nonneg_usize(&obj["turn"])?,
        hand_size: as_nonneg_usize(&obj["hand_size"])?,
        energy_per_turn: as_i64(&obj["energy_per_turn"])?,
        remaining_enemies: serde_json::from_value(obj["remaining_enemies"].clone())
            .map_err(|e| format!("remaining_enemies: {e}"))?,
        enemy_tracks,
        pending_intents: serde_json::from_value(obj["pending_intents"].clone())
            .map_err(|e| format!("pending_intents: {e}"))?,
        end_protected: serde_json::from_value(obj["end_protected"].clone())
            .map_err(|e| format!("end_protected: {e}"))?,
        ethereal_reactions: serde_json::from_value(obj["ethereal_reactions"].clone())
            .map_err(|e| format!("ethereal_reactions: {e}"))?,
        wrath_end_pending: as_bool(&obj["wrath_end_pending"])?,
    };
    combat.validate()?;
    crate::enemies::EnemyIntentOps::sync(&mut combat)?;
    Ok(combat)
}

// --- Run, RunItems, RunAction, RunItemAction ---

fn run_string(val: &Value) -> Result<String, String> {
    let s = as_str(val)?;
    if s.is_empty() {
        return Err("invalid run identifier".to_owned());
    }
    Ok(s.to_owned())
}

fn run_strings(val: &Value) -> Result<Vec<String>, String> {
    as_array(val)?.iter().map(run_string).collect()
}

fn drop_retired_fields(
    obj: &mut Map<String, Value>,
    defaults: &[(&str, Value)],
) -> Result<(), String> {
    for (key, default) in defaults {
        if let Some(val) = obj.remove(*key) {
            if &val != default {
                return Err("checkpoint uses a retired run mode".to_owned());
            }
        }
    }
    Ok(())
}

fn encode_run_item_action_val(action: &RunItemAction) -> Result<Value, String> {
    Ok(match action {
        RunItemAction::SkipRunReward => json!({ "op": "skip_run_reward" }),
        RunItemAction::ClaimGold => json!({ "op": "claim_gold" }),
        RunItemAction::SkipEncounterGold => json!({ "op": "skip_encounter_gold" }),
        RunItemAction::BuyItem => json!({ "op": "buy_item" }),
        RunItemAction::SkipItemPurchase => json!({ "op": "skip_item_purchase" }),
        RunItemAction::LockEventDie => json!({ "op": "lock_event_die" }),
        RunItemAction::JumpRoom(room) => json!({ "op": "jump_room", "value": room }),
        RunItemAction::ClaimRunReward(idx) => json!({ "op": "claim_run_reward", "value": idx }),
        RunItemAction::ChooseRunCards(cards) => json!({ "op": "choose_run_cards", "value": cards }),
        RunItemAction::SelectItemDeck(deck) => {
            json!({ "op": "select_item_deck", "value": deck.as_str() })
        }
        RunItemAction::RevealEncounterReward(kind) => {
            json!({ "op": "reveal_encounter_reward", "value": kind.as_str() })
        }
        RunItemAction::SkipEncounterReward(kind) => {
            json!({ "op": "skip_encounter_reward", "value": kind.as_str() })
        }
        RunItemAction::Shared(combat_action) => json!({
            "op": "shared",
            "action": wrap_envelope("combat_action", encode_combat_action_val(combat_action)?),
        }),
    })
}

fn decode_run_item_action_val(val: &Value) -> Result<RunItemAction, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("run_item_action missing op")?)?;
    match op {
        "skip_run_reward" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::SkipRunReward)
        }
        "claim_gold" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::ClaimGold)
        }
        "skip_encounter_gold" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::SkipEncounterGold)
        }
        "buy_item" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::BuyItem)
        }
        "skip_item_purchase" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::SkipItemPurchase)
        }
        "lock_event_die" => {
            require_keys(obj, &["op"])?;
            Ok(RunItemAction::LockEventDie)
        }
        "jump_room" => {
            require_keys(obj, &["op", "value"])?;
            Ok(RunItemAction::JumpRoom(as_str(&obj["value"])?.to_owned()))
        }
        "claim_run_reward" => {
            require_keys(obj, &["op", "value"])?;
            Ok(RunItemAction::ClaimRunReward(as_nonneg_usize(
                &obj["value"],
            )?))
        }
        "choose_run_cards" => {
            require_keys(obj, &["op", "value"])?;
            let arr = as_array(&obj["value"])?;
            let mut cards = Vec::with_capacity(arr.len());
            let mut seen = BTreeSet::new();
            for v in arr {
                let s = as_str(v)?;
                if !seen.insert(s) {
                    return Err("invalid master-deck selection".to_owned());
                }
                cards.push(s.to_owned());
            }
            Ok(RunItemAction::ChooseRunCards(cards))
        }
        "select_item_deck" => {
            require_keys(obj, &["op", "value"])?;
            Ok(RunItemAction::SelectItemDeck(PurchaseDeckKind::from_str(
                as_str(&obj["value"])?,
            )?))
        }
        "reveal_encounter_reward" => {
            require_keys(obj, &["op", "value"])?;
            Ok(RunItemAction::RevealEncounterReward(
                EncounterRewardKind::from_str(as_str(&obj["value"])?)?,
            ))
        }
        "skip_encounter_reward" => {
            require_keys(obj, &["op", "value"])?;
            Ok(RunItemAction::SkipEncounterReward(
                EncounterRewardKind::from_str(as_str(&obj["value"])?)?,
            ))
        }
        "shared" => {
            require_keys(obj, &["op", "action"])?;
            let payload = unwrap_envelope(&obj["action"], "combat_action")?;
            Ok(RunItemAction::Shared(decode_combat_action_val(payload)?))
        }
        _ => Err("invalid run item action".to_owned()),
    }
}

fn encode_shop_action_val(action: &ShopAction) -> Value {
    match action {
        ShopAction::CloseShop => json!(["close_shop"]),
        ShopAction::ReturnShopStock => json!(["return_shop_stock"]),
        ShopAction::ReturnShopItem(idx) => json!(["return_shop_item", idx]),
        ShopAction::BuyShopItem(idx) => json!(["buy_shop_item", idx]),
        ShopAction::DiscardShopPotion(idx) => json!(["discard_shop_potion", idx]),
        ShopAction::ShopRemove(copy) => json!(["shop_remove", copy]),
    }
}

fn decode_shop_action_val(val: &Value) -> Result<ShopAction, String> {
    let arr = as_array(val)?;
    match arr.as_slice() {
        [op] => match as_str(op)? {
            "close_shop" => Ok(ShopAction::CloseShop),
            "return_shop_stock" => Ok(ShopAction::ReturnShopStock),
            other => Err(format!("unknown shop action: {other}")),
        },
        [op, arg] => match as_str(op)? {
            "shop_remove" => Ok(ShopAction::ShopRemove(run_string(arg)?)),
            "buy_shop_item" => Ok(ShopAction::BuyShopItem(as_nonneg_usize(arg)?)),
            "discard_shop_potion" => Ok(ShopAction::DiscardShopPotion(as_nonneg_usize(arg)?)),
            "return_shop_item" => Ok(ShopAction::ReturnShopItem(as_nonneg_usize(arg)?)),
            other => Err(format!("unknown shop action: {other}")),
        },
        _ => Err("invalid shop action array".to_owned()),
    }
}

fn encode_event_payment_val(p: &EventPayment) -> Value {
    match p {
        EventPayment::Relic(key) => json!(["relic", key]),
        EventPayment::Potion(idx) => json!(["potion", idx]),
        EventPayment::Card(copy) => json!(["card", copy]),
    }
}

fn decode_event_payment_val(val: &Value) -> Result<EventPayment, String> {
    if val.is_null() {
        return Err("unexpected null event payment".to_owned());
    }
    let arr = as_array(val)?;
    match arr.as_slice() {
        [tag, v] => match as_str(tag)? {
            "potion" => Ok(EventPayment::Potion(as_nonneg_usize(v)?)),
            "card" => Ok(EventPayment::Card(run_string(v)?)),
            "relic" => Ok(EventPayment::Relic(run_string(v)?)),
            other => Err(format!("unknown payment tag: {other}")),
        },
        _ => Err("invalid payment tuple".to_owned()),
    }
}

#[inline(never)]
fn encode_run_action_val(action: &RunAction) -> Result<Value, String> {
    Ok(match action {
        RunAction::Item(ia) => json!({
            "op": "item",
            "action": wrap_envelope("run_item_action", encode_run_item_action_val(ia)?),
        }),
        RunAction::CombatItem(ia) => json!({
            "op": "combat_item",
            "action": wrap_envelope("run_item_action", encode_run_item_action_val(ia)?),
        }),
        RunAction::Combat(ca) => json!({
            "op": "combat",
            "action": wrap_envelope("combat_action", encode_combat_action_val(ca)?),
        }),
        RunAction::Reward(ra) => match ra {
            RewardAction::RevealReward(k) => json!({ "op": "reveal_reward", "value": k.as_str() }),
            RewardAction::SkipReward(k) => json!({ "op": "skip_reward", "value": k.as_str() }),
            RewardAction::ClaimGoldReward => json!({ "op": "claim_reward", "value": "gold" }),
            RewardAction::ClaimReward(kind, claim) => {
                let act = match claim {
                    RewardClaim::Take => Value::Null,
                    RewardClaim::Item(ia) => {
                        wrap_envelope("run_item_action", encode_run_item_action_val(ia)?)
                    }
                };
                json!({ "op": "claim_reward", "kind": kind.as_str(), "action": act })
            }
            RewardAction::DiscardForReward(idx) => {
                json!({ "op": "discard_for_reward", "value": idx })
            }
            RewardAction::ClaimBonusPotion(idx) => {
                json!({ "op": "claim_bonus_potion", "value": idx })
            }
            RewardAction::SkipBonusPotion(idx) => {
                json!({ "op": "skip_bonus_potion", "value": idx })
            }
        },
        RunAction::Event(ev) => match &ev.payment {
            None => json!({ "op": "event", "value": ev.key }),
            Some(pay) => json!({
                "op": "event",
                "value": ev.key,
                "payment": encode_event_payment_val(pay),
            }),
        },
        RunAction::IgnorePath(key, room) => {
            json!({ "op": "ignore_path", "value": [key, room] })
        }
        RunAction::Shop(sa) => json!({ "op": "shop", "action": encode_shop_action_val(sa) }),
        RunAction::ActivateRelic(key) => json!({ "op": "activate_relic", "value": key }),
        RunAction::EnterRoom(room) => json!({ "op": "enter_room", "value": room }),
        RunAction::Neow(key) => json!({ "op": "neow", "value": key }),
        RunAction::Smith(copy) => json!({ "op": "smith", "value": copy }),
        RunAction::AdvanceRegion => json!({ "op": "advance_region" }),
        RunAction::BeginCombat => json!({ "op": "begin_combat" }),
        RunAction::ClaimSapphire => json!({ "op": "claim_sapphire" }),
        RunAction::EndRun => json!({ "op": "end_run" }),
        RunAction::FinishCombat => json!({ "op": "finish_combat" }),
        RunAction::FinishRoom => json!({ "op": "finish_room" }),
        RunAction::OpenCombatItem => json!({ "op": "open_combat_item" }),
        RunAction::Recall => json!({ "op": "recall" }),
        RunAction::Rest => json!({ "op": "rest" }),
        RunAction::ResumeCombatItem => json!({ "op": "resume_combat_item" }),
    })
}

#[inline(never)]
fn decode_run_action_val(val: &Value) -> Result<RunAction, String> {
    let obj = as_object(val)?;
    let op = as_str(obj.get("op").ok_or("run_action missing op")?)?;
    match op {
        "item" => {
            require_keys(obj, &["op", "action"])?;
            let payload = unwrap_envelope(&obj["action"], "run_item_action")?;
            Ok(RunAction::Item(decode_run_item_action_val(payload)?))
        }
        "combat_item" => {
            require_keys(obj, &["op", "action"])?;
            let payload = unwrap_envelope(&obj["action"], "run_item_action")?;
            Ok(RunAction::CombatItem(decode_run_item_action_val(payload)?))
        }
        "combat" => {
            require_keys(obj, &["op", "action"])?;
            let payload = unwrap_envelope(&obj["action"], "combat_action")?;
            Ok(RunAction::Combat(decode_combat_action_val(payload)?))
        }
        "shop" => {
            require_keys(obj, &["op", "action"])?;
            Ok(RunAction::Shop(decode_shop_action_val(&obj["action"])?))
        }
        "claim_reward" if obj.contains_key("kind") => {
            require_keys(obj, &["op", "kind", "action"])?;
            let kind = RewardKind::from_str(as_str(&obj["kind"])?)?;
            let claim = if obj["action"].is_null() {
                RewardClaim::Take
            } else {
                let payload = unwrap_envelope(&obj["action"], "run_item_action")?;
                RewardClaim::Item(decode_run_item_action_val(payload)?)
            };
            Ok(RunAction::Reward(RewardAction::ClaimReward(kind, claim)))
        }
        "event" if obj.contains_key("payment") => {
            require_keys(obj, &["op", "value", "payment"])?;
            Ok(RunAction::Event(EventAction {
                key: run_string(&obj["value"])?,
                payment: Some(decode_event_payment_val(&obj["payment"])?),
            }))
        }
        _ if obj.contains_key("value") => {
            require_keys(obj, &["op", "value"])?;
            let v = &obj["value"];
            match op {
                "event" => Ok(RunAction::Event(EventAction {
                    key: run_string(v)?,
                    payment: None,
                })),
                "ignore_path" => {
                    let arr = as_array(v)?;
                    match arr.as_slice() {
                        [k, r] => Ok(RunAction::IgnorePath(run_string(k)?, run_string(r)?)),
                        _ => Err("invalid ignore_path pair".to_owned()),
                    }
                }
                "reveal_reward" => Ok(RunAction::Reward(RewardAction::RevealReward(
                    RewardKind::from_str(as_str(v)?)?,
                ))),
                "skip_reward" => Ok(RunAction::Reward(RewardAction::SkipReward(
                    RewardKind::from_str(as_str(v)?)?,
                ))),
                "claim_reward" => {
                    let k = RewardKind::from_str(as_str(v)?)?;
                    if k == RewardKind::Gold {
                        Ok(RunAction::Reward(RewardAction::ClaimGoldReward))
                    } else {
                        Ok(RunAction::Reward(RewardAction::ClaimReward(
                            k,
                            RewardClaim::Take,
                        )))
                    }
                }
                "discard_for_reward" => Ok(RunAction::Reward(RewardAction::DiscardForReward(
                    as_nonneg_usize(v)?,
                ))),
                "claim_bonus_potion" => Ok(RunAction::Reward(RewardAction::ClaimBonusPotion(
                    as_nonneg_usize(v)?,
                ))),
                "skip_bonus_potion" => Ok(RunAction::Reward(RewardAction::SkipBonusPotion(
                    as_nonneg_usize(v)?,
                ))),
                "activate_relic" => Ok(RunAction::ActivateRelic(run_string(v)?)),
                "enter_room" => Ok(RunAction::EnterRoom(run_string(v)?)),
                "neow" => Ok(RunAction::Neow(run_string(v)?)),
                "smith" => Ok(RunAction::Smith(run_string(v)?)),
                other => Err(format!("unknown parameterized run action: {other}")),
            }
        }
        _ => {
            require_keys(obj, &["op"])?;
            match op {
                "advance_region" => Ok(RunAction::AdvanceRegion),
                "begin_combat" => Ok(RunAction::BeginCombat),
                "claim_sapphire" => Ok(RunAction::ClaimSapphire),
                "end_run" => Ok(RunAction::EndRun),
                "finish_combat" => Ok(RunAction::FinishCombat),
                "finish_room" => Ok(RunAction::FinishRoom),
                "open_combat_item" => Ok(RunAction::OpenCombatItem),
                "recall" => Ok(RunAction::Recall),
                "rest" => Ok(RunAction::Rest),
                "resume_combat_item" => Ok(RunAction::ResumeCombatItem),
                other => Err(format!("unknown run action: {other}")),
            }
        }
    }
}

fn encode_deck_item_val(item: &DeckItem) -> Result<Value, String> {
    Ok(match item {
        DeckItem::Card(c) => encode_card_val(c)?,
        DeckItem::Relic(r) => encode_relic_val(r)?,
        DeckItem::GoldenTicket => json!("golden_ticket"),
    })
}

fn decode_deck_item_val(val: &Value, kind: RunItemDeckKind) -> Result<DeckItem, String> {
    if val.as_str() == Some("golden_ticket") {
        return Ok(DeckItem::GoldenTicket);
    }
    match kind {
        RunItemDeckKind::Relic | RunItemDeckKind::Boss => {
            Ok(DeckItem::Relic(decode_relic_val(val)?))
        }
        _ => Ok(DeckItem::Card(decode_card_val(val)?)),
    }
}

fn encode_run_offer_item_val(item: &RunOfferItem) -> Result<Value, String> {
    match item {
        RunOfferItem::Card(c) => encode_card_val(c),
        RunOfferItem::Relic(r) => encode_relic_val(r),
    }
}

fn decode_run_offer_item_val(val: &Value, kind: RunItemDeckKind) -> Result<RunOfferItem, String> {
    match kind {
        RunItemDeckKind::Relic | RunItemDeckKind::Boss => {
            Ok(RunOfferItem::Relic(decode_relic_val(val)?))
        }
        _ => Ok(RunOfferItem::Card(decode_card_val(val)?)),
    }
}

fn encode_run_offer_val(offer: &Option<RunItemPending>) -> Result<Value, String> {
    let Some(p) = offer else {
        return Ok(Value::Null);
    };
    Ok(match p {
        RunItemPending::Pack {
            kind,
            cards,
            sources,
            packs,
            size,
            minimum,
            upgraded,
        } => {
            let cards_json: Vec<Value> = cards
                .iter()
                .map(encode_run_offer_item_val)
                .collect::<Result<Vec<_>, _>>()?;
            let sources_json: Vec<&str> = sources.iter().map(|s| s.as_str()).collect();
            let mut map = Map::new();
            map.insert("kind".to_owned(), json!(kind.as_str()));
            map.insert("cards".to_owned(), Value::Array(cards_json));
            map.insert("sources".to_owned(), json!(sources_json));
            map.insert("packs".to_owned(), json!(packs));
            map.insert("size".to_owned(), json!(size));
            map.insert("minimum".to_owned(), json!(minimum));
            if *upgraded {
                map.insert("upgraded".to_owned(), json!(true));
            }
            Value::Object(map)
        }
        RunItemPending::Cards {
            op,
            candidates,
            minimum,
            maximum,
        } => json!({
            "kind": "cards",
            "op": op.as_str(),
            "candidates": candidates,
            "minimum": minimum,
            "maximum": maximum,
        }),
        RunItemPending::Purchase { item } => json!({
            "kind": "purchase",
            "item": match item {
                PurchaseItem::Relic(r) => encode_relic_val(r)?,
                PurchaseItem::Potion(p) => encode_potion_val(p)?,
            },
        }),
        RunItemPending::PurchaseDeck { decks } => json!({
            "kind": "purchase_deck",
            "decks": decks.iter().map(|d| d.as_str()).collect::<Vec<_>>(),
        }),
        RunItemPending::EventDie => json!({ "kind": "event_die" }),
        RunItemPending::Gold { amount } => json!({
            "kind": "gold",
            "amount": encode_quantity_val(amount)?,
        }),
        RunItemPending::Rooms { targets } => json!({
            "kind": "rooms",
            "targets": targets,
        }),
    })
}

fn decode_run_offer_val(val: &Value) -> Result<Option<RunItemPending>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let obj = as_object(val)?;
    let kind_str = as_str(obj.get("kind").ok_or("run offer missing kind")?)?;
    match kind_str {
        "normal" | "rare" | "relic" | "colorless" | "boss" => {
            let mut check = obj.clone();
            let upgraded = check.remove("upgraded").is_some_and(|v| v == json!(true));
            require_keys(
                &check,
                &["kind", "cards", "sources", "packs", "size", "minimum"],
            )?;
            let kind = RunItemDeckKind::from_str(kind_str)?;
            let sources: Vec<RunItemDeckKind> = as_array(&obj["sources"])?
                .iter()
                .map(|s| RunItemDeckKind::from_str(as_str(s)?))
                .collect::<Result<Vec<_>, _>>()?;
            let cards: Vec<RunOfferItem> = as_array(&obj["cards"])?
                .iter()
                .map(|c| decode_run_offer_item_val(c, kind))
                .collect::<Result<Vec<_>, _>>()?;
            if sources.len() != cards.len() {
                return Err("invalid physical reward sources".to_owned());
            }
            Ok(Some(RunItemPending::Pack {
                kind,
                cards,
                sources,
                packs: as_nonneg_usize(&obj["packs"])?,
                size: as_nonneg_usize(&obj["size"])?,
                minimum: as_nonneg_usize(&obj["minimum"])?,
                upgraded,
            }))
        }
        "cards" => {
            require_keys(obj, &["kind", "op", "candidates", "minimum", "maximum"])?;
            let op = RunOfferCardOp::from_str(as_str(&obj["op"])?)?;
            let candidates: Vec<String> = as_array(&obj["candidates"])?
                .iter()
                .map(|v| Ok(as_str(v)?.to_owned()))
                .collect::<Result<Vec<_>, String>>()?;
            Ok(Some(RunItemPending::Cards {
                op,
                candidates,
                minimum: as_nonneg_usize(&obj["minimum"])?,
                maximum: as_nonneg_usize(&obj["maximum"])?,
            }))
        }
        "purchase" => {
            require_keys(obj, &["kind", "item"])?;
            let item_obj = as_object(&obj["item"])?;
            let item = if item_obj.contains_key("abilities") {
                PurchaseItem::Relic(decode_relic_val(&obj["item"])?)
            } else {
                PurchaseItem::Potion(decode_potion_val(&obj["item"])?)
            };
            Ok(Some(RunItemPending::Purchase { item }))
        }
        "purchase_deck" => {
            require_keys(obj, &["kind", "decks"])?;
            let decks = as_array(&obj["decks"])?
                .iter()
                .map(|v| PurchaseDeckKind::from_str(as_str(v)?))
                .collect::<Result<Vec<_>, _>>()?;
            Ok(Some(RunItemPending::PurchaseDeck { decks }))
        }
        "event_die" => {
            require_keys(obj, &["kind"])?;
            Ok(Some(RunItemPending::EventDie))
        }
        "gold" => {
            require_keys(obj, &["kind", "amount"])?;
            Ok(Some(RunItemPending::Gold {
                amount: decode_quantity_val(&obj["amount"])?,
            }))
        }
        "rooms" => {
            require_keys(obj, &["kind", "targets"])?;
            let targets: Vec<String> = as_array(&obj["targets"])?
                .iter()
                .map(|v| Ok(as_str(v)?.to_owned()))
                .collect::<Result<Vec<_>, String>>()?;
            Ok(Some(RunItemPending::Rooms { targets }))
        }
        other => Err(format!("unknown run offer kind: {other}")),
    }
}

fn encode_run_queue_item_val(item: &RunQueueItem) -> Result<Value, String> {
    match item {
        RunQueueItem::RunItemEffect(e) => encode_run_item_effect_val(e),
        RunQueueItem::Effect(e) => encode_rule_ref(&Rule::Effect(e.clone())),
        RunQueueItem::PotionReward(p) => encode_rule_ref(&Rule::PotionReward(p.clone())),
        RunQueueItem::DiscardRelic { source, relic } => Ok(json!({
            "op": "discard_relic",
            "source": source.as_str(),
            "relic": encode_relic_val(relic)?,
        })),
    }
}

fn decode_run_queue_item_val(val: &Value) -> Result<RunQueueItem, String> {
    let obj = as_object(val)?;
    if obj.get("op").and_then(Value::as_str) == Some("discard_relic") {
        require_keys(obj, &["op", "source", "relic"])?;
        return Ok(RunQueueItem::DiscardRelic {
            source: RelicSource::from_str(as_str(&obj["source"])?)?,
            relic: decode_relic_val(&obj["relic"])?,
        });
    }
    if obj.contains_key("minimum") {
        return Ok(RunQueueItem::RunItemEffect(decode_run_item_effect_val(
            val,
        )?));
    }
    match decode_runtime_rule(val)?.into_rule() {
        Rule::Effect(e) => Ok(RunQueueItem::Effect(e)),
        Rule::PotionReward(p) => Ok(RunQueueItem::PotionReward(p)),
        Rule::RunItemEffect(e) => Ok(RunQueueItem::RunItemEffect(e)),
        _ => Err("unsupported rule in run queue".to_owned()),
    }
}

#[inline(never)]
fn encode_run_items_val(items: &RunItems) -> Result<Value, String> {
    let mut relics = Map::new();
    for (key, entry) in &items.relics {
        relics.insert(
            key.clone(),
            json!({
                "relic": encode_relic_val(&entry.relic)?,
                "charges": entry.charges,
                "source": entry.source.map(|s| s.as_str()),
            }),
        );
    }

    let mut decks = Map::new();
    for (kind, cards) in &items.decks {
        let encoded: Vec<Value> = cards
            .iter()
            .map(encode_deck_item_val)
            .collect::<Result<Vec<_>, _>>()?;
        decks.insert(kind.clone(), Value::Array(encoded));
    }

    let queue: Vec<Value> = items
        .queue
        .iter()
        .map(encode_run_queue_item_val)
        .collect::<Result<Vec<_>, _>>()?;

    let combat_item = match &items.combat_item {
        None => Value::Null,
        Some(req) => encode_rule_ref(&Rule::RunItemHandoff(req.clone()))?,
    };

    let mut map = Map::new();
    map.insert(
        "state".to_owned(),
        wrap_envelope("state", encode_state_val(&items.state)?),
    );
    map.insert(
        "catalog".to_owned(),
        wrap_envelope("catalog", encode_catalog_val(&items.catalog)?),
    );
    map.insert("owner".to_owned(), json!(items.owner));
    map.insert("deck".to_owned(), json!(items.deck));
    map.insert("bottled".to_owned(), json!(items.bottled));
    map.insert("relics".to_owned(), Value::Object(relics));
    map.insert("order".to_owned(), json!(items.order));
    map.insert("decks".to_owned(), Value::Object(decks));
    map.insert("pending".to_owned(), encode_run_offer_val(&items.pending)?);
    map.insert("queue".to_owned(), Value::Array(queue));
    map.insert("room_targets".to_owned(), json!(items.room_targets));
    map.insert("room_jump".to_owned(), json!(items.room_jump));
    map.insert("active_encounter".to_owned(), json!(items.active_encounter));
    map.insert(
        "encounter_sequence".to_owned(),
        json!(items.encounter_sequence),
    );
    map.insert("encounter_gold".to_owned(), json!(items.encounter_gold));
    map.insert(
        "encounter_items".to_owned(),
        json!(items
            .encounter_items
            .iter()
            .map(|k| k.as_str())
            .collect::<Vec<_>>()),
    );
    map.insert("combat_item".to_owned(), combat_item);

    let order_set: BTreeSet<String> = items.order.iter().cloned().collect();
    if items.relic_history != order_set {
        let hist: Vec<&String> = items.relic_history.iter().collect();
        map.insert("relic_history".to_owned(), json!(hist));
    }

    Ok(Value::Object(map))
}

#[inline(never)]
fn decode_run_items_val(val: &Value) -> Result<RunItems, String> {
    let mut obj = as_object(val)?.clone();
    if !obj.contains_key("relic_history") {
        let order = obj.get("order").cloned().ok_or("run_items missing order")?;
        obj.insert("relic_history".to_owned(), order);
    }
    obj.entry("active_encounter".to_owned())
        .or_insert(Value::Null);
    obj.entry("encounter_sequence".to_owned())
        .or_insert(json!(0));
    obj.entry("encounter_gold".to_owned()).or_insert(json!(0));
    obj.entry("encounter_items".to_owned()).or_insert(json!([]));
    drop_retired_fields(
        &mut obj,
        &[
            ("reward_modifiers", json!([])),
            ("reward_character", Value::Null),
        ],
    )?;

    require_keys(
        &obj,
        &[
            "state",
            "catalog",
            "owner",
            "deck",
            "bottled",
            "relics",
            "order",
            "relic_history",
            "decks",
            "pending",
            "queue",
            "room_targets",
            "room_jump",
            "active_encounter",
            "encounter_sequence",
            "encounter_gold",
            "encounter_items",
            "combat_item",
        ],
    )?;

    let state = decode_state_val(unwrap_envelope(&obj["state"], "state")?)?;
    let catalog = decode_catalog_val(unwrap_envelope(&obj["catalog"], "catalog")?)?;

    let mut decks: BTreeMap<String, Vec<DeckItem>> = BTreeMap::new();
    for (kind_str, cards_val) in as_object(&obj["decks"])? {
        let kind = RunItemDeckKind::from_str(kind_str)?;
        let cards = as_array(cards_val)?
            .iter()
            .map(|c| decode_deck_item_val(c, kind))
            .collect::<Result<Vec<_>, _>>()?;
        decks.insert(kind_str.clone(), cards);
    }

    let mut decoded_relics: BTreeMap<String, OwnedRelic> = BTreeMap::new();
    for (key, entry_val) in as_object(&obj["relics"])? {
        let mut entry = as_object(entry_val)?.clone();
        entry.entry("source".to_owned()).or_insert(Value::Null);
        require_keys(&entry, &["relic", "charges", "source"])?;
        let relic = decode_relic_val(&entry["relic"])?;
        if &relic.key != key {
            return Err("invalid owned relic key".to_owned());
        }
        let charges = if entry["charges"].is_null() {
            None
        } else {
            Some(as_nonneg_i64(&entry["charges"])?)
        };
        let source = match opt_str(&entry["source"])? {
            None => None,
            Some(s) => Some(RelicSource::from_str(&s)?),
        };
        decoded_relics.insert(
            key.clone(),
            OwnedRelic {
                relic,
                charges,
                source,
            },
        );
    }

    let order: Vec<String> = as_array(&obj["order"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;
    let mut sorted_order = order.clone();
    sorted_order.sort();
    let relic_keys: Vec<String> = decoded_relics.keys().cloned().collect();
    if sorted_order != relic_keys {
        return Err("invalid acquired relic order".to_owned());
    }

    let deck: Vec<String> = as_array(&obj["deck"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;
    let bottled: Vec<String> = as_array(&obj["bottled"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;
    let room_targets: Vec<String> = as_array(&obj["room_targets"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;
    let relic_history: BTreeSet<String> = run_strings(&obj["relic_history"])?.into_iter().collect();

    let active_encounter = if obj["active_encounter"].is_null() {
        None
    } else {
        Some(as_u64(&obj["active_encounter"])?)
    };
    let encounter_sequence = as_u64(&obj["encounter_sequence"])?;
    let encounter_gold = as_nonneg_i64(&obj["encounter_gold"])?;
    let encounter_items = as_array(&obj["encounter_items"])?
        .iter()
        .map(|v| EncounterRewardKind::from_str(as_str(v)?))
        .collect::<Result<Vec<_>, _>>()?;
    let combat_item = if obj["combat_item"].is_null() {
        None
    } else {
        match decode_runtime_rule(&obj["combat_item"])? {
            RuntimeRule::Ast(Rule::RunItemHandoff(req)) => Some(req),
            _ => return Err("invalid combat_item rule".to_owned()),
        }
    };

    let run_items = RunItems {
        owner: as_str(&obj["owner"])?.to_owned(),
        state,
        catalog,
        deck,
        bottled,
        relics: decoded_relics.into(),
        relic_history,
        order,
        decks: decks.into(),
        queue: as_array(&obj["queue"])?
            .iter()
            .map(decode_run_queue_item_val)
            .collect::<Result<Vec<_>, _>>()?,
        pending: decode_run_offer_val(&obj["pending"])?,
        combat_item,
        active_encounter,
        encounter_items,
        encounter_gold,
        encounter_sequence,
        room_jump: opt_str(&obj["room_jump"])?,
        room_targets,
    };
    crate::run::validate_run_items(&run_items)?;
    Ok(run_items)
}

fn encode_run_map_val(map: &RunMap) -> Value {
    let rooms: Vec<Value> = map
        .rooms
        .values()
        .map(|r| {
            json!({
                "key": r.key,
                "kind": r.kind.as_str(),
                "row": r.row,
                "token": r.token,
                "token_back": r.token_back.map(TokenColor::as_str),
                "burning": r.burning,
            })
        })
        .collect();
    let paths: Vec<Value> = map.paths.iter().map(|(a, b)| json!([a, b])).collect();
    json!({
        "rooms": rooms,
        "start": map.start,
        "paths": paths,
    })
}

fn decode_run_map_val(val: &Value) -> Result<RunMap, String> {
    let obj = as_object(val)?;
    require_keys(obj, &["rooms", "start", "paths"])?;
    let mut rooms = Vec::new();
    for rval in as_array(&obj["rooms"])? {
        let mut robj = as_object(rval)?.clone();
        robj.entry("token_back".to_owned()).or_insert(Value::Null);
        require_keys(
            &robj,
            &["key", "kind", "row", "token", "token_back", "burning"],
        )?;
        let token_back = match opt_str(&robj["token_back"])? {
            None => None,
            Some(s) => Some(TokenColor::from_str(&s)?),
        };
        rooms.push(RunMapRoom {
            key: as_str(&robj["key"])?.to_owned(),
            kind: RoomKind::from_str(as_str(&robj["kind"])?)?,
            row: as_i64(&robj["row"])?,
            token: as_bool(&robj["token"])?,
            token_back,
            burning: as_bool(&robj["burning"])?,
        });
    }
    let mut paths = Vec::new();
    for pval in as_array(&obj["paths"])? {
        let arr = as_array(pval)?;
        match arr.as_slice() {
            [a, b] => paths.push((run_string(a)?, run_string(b)?)),
            _ => return Err("invalid map path edge".to_owned()),
        }
    }
    RunMap::new(rooms, paths, run_string(&obj["start"])?)
}

fn encode_run_rewards_val(rewards: &RunRewards) -> Result<Value, String> {
    let mut hidden = Map::new();
    for (k, v) in &rewards.hidden {
        hidden.insert(k.as_str().to_owned(), json!(v));
    }
    let bonus_potions: Vec<Value> = rewards
        .bonus_potions
        .iter()
        .map(encode_potion_val)
        .collect::<Result<Vec<_>, _>>()?;
    let mut revealed = Map::new();
    for (k, rev) in &rewards.revealed {
        let val = match rev {
            RevealedReward::Potion(p) => encode_potion_val(p)?,
            RevealedReward::Offer(o) => encode_run_offer_val(&Some(o.clone()))?,
        };
        revealed.insert(k.as_str().to_owned(), val);
    }
    Ok(json!({
        "hidden": Value::Object(hidden),
        "bonus_potions": bonus_potions,
        "revealed": Value::Object(revealed),
    }))
}

fn decode_run_rewards_val(val: &Value) -> Result<RunRewards, String> {
    let mut obj = as_object(val)?.clone();
    obj.entry("bonus_potions".to_owned()).or_insert(json!([]));
    require_keys(&obj, &["hidden", "revealed", "bonus_potions"])?;
    let bonus_potions = as_array(&obj["bonus_potions"])?
        .iter()
        .map(decode_potion_val)
        .collect::<Result<Vec<_>, _>>()?;
    let mut hidden = BTreeMap::new();
    for (k, v) in as_object(&obj["hidden"])? {
        hidden.insert(RewardKind::from_str(k)?, as_nonneg_usize(v)?);
    }
    let mut revealed = BTreeMap::new();
    for (k, v) in as_object(&obj["revealed"])? {
        let kind = RewardKind::from_str(k)?;
        let rev = if kind == RewardKind::Potion {
            RevealedReward::Potion(decode_potion_val(v)?)
        } else {
            let offer = decode_run_offer_val(v)?
                .ok_or_else(|| "revealed reward cannot be null".to_owned())?;
            RevealedReward::Offer(offer)
        };
        revealed.insert(kind, rev);
    }
    Ok(RunRewards {
        hidden,
        revealed,
        bonus_potions,
    })
}

fn encode_run_shop_val(shop: &Option<Merchant>) -> Result<Value, String> {
    let Some(s) = shop else {
        return Ok(Value::Null);
    };
    let stock: Vec<Value> = s
        .stock
        .iter()
        .map(|offer| {
            let item = match &offer.item {
                ShopItem::Card(c) => encode_card_val(c)?,
                ShopItem::Relic(r) => encode_relic_val(r)?,
                ShopItem::Potion(p) => encode_potion_val(p)?,
            };
            Ok(json!({
                "source": offer.source.as_str(),
                "item": item,
                "price": offer.price,
            }))
        })
        .collect::<Result<Vec<_>, String>>()?;
    Ok(json!({
        "closing": s.closing,
        "removed": s.removed,
        "stock": stock,
    }))
}

fn decode_run_shop_val(val: &Value) -> Result<Option<Merchant>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let obj = as_object(val)?;
    require_keys(obj, &["closing", "removed", "stock"])?;
    let mut stock = Vec::new();
    for oval in as_array(&obj["stock"])? {
        let oobj = as_object(oval)?;
        require_keys(oobj, &["source", "item", "price"])?;
        let source = ShopSource::from_str(as_str(&oobj["source"])?)?;
        let item = match source {
            ShopSource::Potion => ShopItem::Potion(decode_potion_val(&oobj["item"])?),
            ShopSource::Relic => ShopItem::Relic(decode_relic_val(&oobj["item"])?),
            _ => ShopItem::Card(decode_card_val(&oobj["item"])?),
        };
        stock.push(ShopOffer {
            source,
            item,
            price: as_nonneg_i64(&oobj["price"])?,
        });
    }
    Ok(Some(Merchant {
        closing: as_bool(&obj["closing"])?,
        removed: as_bool(&obj["removed"])?,
        stock,
    }))
}

fn encode_run_event_rule_val(rule: &RunEventRule) -> Result<Value, String> {
    Ok(json!({
        "op": rule.op,
        "amount": encode_quantity_val(&rule.amount)?,
        "card_tag": rule.card_tag,
        "card_rarity": rule.card_rarity,
        "die_success": rule.die_success,
        "relic": rule.relic,
        "character": rule.character,
        "rarities": rule.rarities,
    }))
}

const RUN_EVENT_OPS: [&str; 37] = [
    "boss_offer",
    "colorless_packs",
    "damage",
    "equip",
    "gain_colorless",
    "gain_curses",
    "gain_gold",
    "gain_max_hp",
    "gain_normal",
    "gain_potions",
    "gain_rare",
    "gain_relic",
    "heal",
    "heal_full",
    "lose_all_gold",
    "lose_gold",
    "lose_hp",
    "lose_max_hp",
    "normal_offer",
    "normal_packs",
    "pay_potion",
    "pay_relic",
    "random_upgrade",
    "rare_offer",
    "relic_offer",
    "remove_cards",
    "remove_curses",
    "remove_revealed",
    "remove_tag",
    "roll",
    "take_hidden_relic",
    "take_revealed_relic",
    "trade_relic",
    "transform_cards",
    "upgrade_cards",
    "upgrade_first",
    "heal",
];

fn decode_run_event_rule_val(val: &Value) -> Result<RunEventRule, String> {
    let obj = as_object(val)?;
    require_keys(
        obj,
        &[
            "op",
            "amount",
            "card_tag",
            "card_rarity",
            "die_success",
            "relic",
            "character",
            "rarities",
        ],
    )?;
    let op = ensure_enum(as_str(&obj["op"])?, &RUN_EVENT_OPS)?;
    let amount = decode_quantity_val(&obj["amount"])?;
    let card_tag = match opt_str(&obj["card_tag"])? {
        None => None,
        Some(s) => Some(ensure_enum(&s, &CARD_TAGS)?),
    };
    let card_rarity = match opt_str(&obj["card_rarity"])? {
        None => None,
        Some(s) => Some(ensure_enum(&s, &CARD_RARITIES)?),
    };
    let die_success = if obj["die_success"].is_null() {
        None
    } else {
        Some(as_bool(&obj["die_success"])?)
    };
    let relic = if obj["relic"].is_null() {
        None
    } else if obj["relic"].is_object() {
        Some(decode_relic_val(&obj["relic"])?.key)
    } else {
        Some(run_string(&obj["relic"])?)
    };
    let character = match opt_str(&obj["character"])? {
        None => None,
        Some(s) => {
            let _ = Character::from_str(&s)?;
            Some(s)
        }
    };
    let rarities = as_array(&obj["rarities"])?
        .iter()
        .map(|v| ensure_enum(as_str(v)?, &CARD_RARITIES))
        .collect::<Result<Vec<_>, _>>()?;

    Ok(RunEventRule {
        struct_tag: StructTag::default(),
        op,
        amount,
        card_tag,
        card_rarity,
        die_success,
        relic,
        character,
        rarities,
    })
}

fn encode_run_event_option_val(opt: &Option<RunEventOption>) -> Result<Value, String> {
    let Some(o) = opt else {
        return Ok(Value::Null);
    };
    let encounter = match &o.encounter {
        None => Value::Null,
        Some(OptionEncounter::Kind(s)) => json!(s),
        Some(OptionEncounter::Explicit(keys)) => json!(keys),
    };
    let effects = o
        .effects
        .iter()
        .map(encode_run_event_rule_val)
        .collect::<Result<Vec<_>, _>>()?;
    Ok(json!({
        "key": o.key,
        "effects": effects,
        "next_stage": o.next_stage,
        "required_relic": o.required_relic,
        "required_potion": o.required_potion,
        "die_success": o.die_success,
        "revealed_card_slot": o.revealed_card_slot,
        "encounter": encounter,
        "combat_reward": encode_encounter_reward(&o.combat_reward),
        "excluded_character": o.excluded_character,
        "stage": o.stage,
        "min_gold": o.min_gold,
        "min_transforms": o.min_transforms,
        "min_upgrades": o.min_upgrades,
        "min_cards": o.min_cards,
        "min_relics": o.min_relics,
        "min_potions": o.min_potions,
        "die_faces": o.die_faces,
        "no_removable_revealed": o.no_removable_revealed,
        "encounter_room": o.encounter_room,
        "opens_shop": o.opens_shop,
    }))
}

fn decode_run_event_option_val(val: &Value) -> Result<Option<RunEventOption>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let mut obj = as_object(val)?.clone();
    obj.entry("encounter_room".to_owned())
        .or_insert(json!(false));
    require_keys(
        &obj,
        &[
            "key",
            "effects",
            "next_stage",
            "required_relic",
            "required_potion",
            "die_success",
            "revealed_card_slot",
            "encounter",
            "combat_reward",
            "excluded_character",
            "stage",
            "min_gold",
            "min_transforms",
            "min_upgrades",
            "min_cards",
            "min_relics",
            "min_potions",
            "die_faces",
            "no_removable_revealed",
            "encounter_room",
            "opens_shop",
        ],
    )?;
    let encounter = if obj["encounter"].is_null() {
        None
    } else if obj["encounter"].is_array() {
        Some(OptionEncounter::Explicit(run_strings(&obj["encounter"])?))
    } else {
        Some(OptionEncounter::Kind(ensure_enum(
            as_str(&obj["encounter"])?,
            &["combat", "elite"],
        )?))
    };
    let excluded_character = match opt_str(&obj["excluded_character"])? {
        None => None,
        Some(s) => {
            let _ = Character::from_str(&s)?;
            Some(s)
        }
    };
    let effects = as_array(&obj["effects"])?
        .iter()
        .map(decode_run_event_rule_val)
        .collect::<Result<Vec<_>, _>>()?;
    let die_faces = as_array(&obj["die_faces"])?
        .iter()
        .map(as_i64)
        .collect::<Result<Vec<_>, _>>()?;

    Ok(Some(RunEventOption {
        struct_tag: StructTag::default(),
        key: as_str(&obj["key"])?.to_owned(),
        effects,
        next_stage: opt_str(&obj["next_stage"])?,
        required_relic: opt_str(&obj["required_relic"])?,
        required_potion: opt_str(&obj["required_potion"])?,
        die_success: if obj["die_success"].is_null() {
            None
        } else {
            Some(as_bool(&obj["die_success"])?)
        },
        revealed_card_slot: if obj["revealed_card_slot"].is_null() {
            None
        } else {
            Some(as_i64(&obj["revealed_card_slot"])?)
        },
        encounter,
        combat_reward: decode_encounter_reward(&obj["combat_reward"])?,
        excluded_character,
        stage: as_str(&obj["stage"])?.to_owned(),
        min_gold: as_i64(&obj["min_gold"])?,
        min_transforms: as_i64(&obj["min_transforms"])?,
        min_upgrades: as_i64(&obj["min_upgrades"])?,
        min_cards: as_i64(&obj["min_cards"])?,
        min_relics: as_i64(&obj["min_relics"])?,
        min_potions: as_i64(&obj["min_potions"])?,
        die_faces,
        no_removable_revealed: as_bool(&obj["no_removable_revealed"])?,
        encounter_room: as_bool(&obj["encounter_room"])?,
        opens_shop: as_bool(&obj["opens_shop"])?,
    }))
}

#[inline(never)]
fn encode_run_event_val(event: &Option<RunEventState>) -> Result<Value, String> {
    let Some(ev) = event else {
        return Ok(Value::Null);
    };
    let def_options = ev
        .definition
        .options
        .iter()
        .map(|o| encode_run_event_option_val(&Some(o.clone())))
        .collect::<Result<Vec<_>, _>>()?;
    let definition = json!({
        "key": ev.definition.key,
        "options": def_options,
        "first_skip_option": ev.definition.first_skip_option,
        "reveal_cards": ev.definition.reveal_cards,
        "select_relic": ev.definition.select_relic,
        "locks_relic_activation": ev.definition.locks_relic_activation,
        "first_floor_skip": ev.definition.first_floor_skip,
    });
    let effects = ev
        .effects
        .iter()
        .map(encode_run_event_rule_val)
        .collect::<Result<Vec<_>, _>>()?;
    let available: Vec<&str> = ev.available_encounters.iter().map(|k| k.as_str()).collect();
    Ok(json!({
        "definition": definition,
        "option": encode_run_event_option_val(&ev.option)?,
        "roll": ev.roll,
        "revealed_relic": ev.revealed_relic,
        "hidden_relic": ev.hidden_relic,
        "payment": ev.payment.as_ref().map(encode_event_payment_val),
        "payment_rarity": ev.payment_rarity,
        "skip_option": ev.skip_option,
        "available_encounters": available,
        "stage": ev.stage,
        "effects": effects,
        "revealed_cards": ev.revealed_cards,
    }))
}

#[inline(never)]
fn decode_run_event_val(val: &Value) -> Result<Option<RunEventState>, String> {
    if val.is_null() {
        return Ok(None);
    }
    let mut obj = as_object(val)?.clone();
    obj.entry("available_encounters".to_owned())
        .or_insert(json!(["combat", "elite"]));
    obj.remove("pending_curse");
    drop_retired_fields(
        &mut obj,
        &[("modifiers", json!([])), ("reward_sources", Value::Null)],
    )?;
    require_keys(
        &obj,
        &[
            "definition",
            "option",
            "roll",
            "revealed_relic",
            "hidden_relic",
            "payment",
            "payment_rarity",
            "skip_option",
            "available_encounters",
            "stage",
            "effects",
            "revealed_cards",
        ],
    )?;

    let def_obj = as_object(&obj["definition"])?;
    require_keys(
        def_obj,
        &[
            "key",
            "options",
            "first_skip_option",
            "reveal_cards",
            "select_relic",
            "locks_relic_activation",
            "first_floor_skip",
        ],
    )?;
    let options = as_array(&def_obj["options"])?
        .iter()
        .map(|o| {
            decode_run_event_option_val(o)?
                .ok_or_else(|| "event definition option cannot be null".to_owned())
        })
        .collect::<Result<Vec<_>, _>>()?;
    let select_relic = match opt_str(&def_obj["select_relic"])? {
        None => None,
        Some(s) => Some(ensure_enum(&s, &["hidden", "visible"])?),
    };
    let definition = RunEventDefinition {
        struct_tag: StructTag::default(),
        key: as_str(&def_obj["key"])?.to_owned(),
        options,
        first_skip_option: opt_str(&def_obj["first_skip_option"])?,
        reveal_cards: as_i64(&def_obj["reveal_cards"])?,
        select_relic,
        locks_relic_activation: as_bool(&def_obj["locks_relic_activation"])?,
        first_floor_skip: as_bool(&def_obj["first_floor_skip"])?,
    };

    let payment = if obj["payment"].is_null() {
        None
    } else {
        Some(decode_event_payment_val(&obj["payment"])?)
    };
    let payment_rarity = match opt_str(&obj["payment_rarity"])? {
        None => None,
        Some(s) => Some(ensure_enum(&s, &CARD_RARITIES)?),
    };
    let available_encounters = as_array(&obj["available_encounters"])?
        .iter()
        .map(|v| EncounterCategoryShort::from_str(as_str(v)?))
        .collect::<Result<Vec<_>, _>>()?;
    let effects = as_array(&obj["effects"])?
        .iter()
        .map(decode_run_event_rule_val)
        .collect::<Result<Vec<_>, _>>()?;
    let revealed_cards = as_array(&obj["revealed_cards"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;

    Ok(Some(RunEventState {
        definition,
        option: decode_run_event_option_val(&obj["option"])?,
        roll: if obj["roll"].is_null() {
            None
        } else {
            Some(as_i64(&obj["roll"])?)
        },
        revealed_relic: opt_str(&obj["revealed_relic"])?,
        hidden_relic: opt_str(&obj["hidden_relic"])?,
        payment,
        payment_rarity,
        skip_option: opt_str(&obj["skip_option"])?,
        available_encounters,
        stage: opt_str(&obj["stage"])?,
        effects,
        revealed_cards,
    }))
}

#[inline(never)]
fn encode_run_val(run: &Run) -> Result<Value, String> {
    let mut maps = Map::new();
    for (region, map) in &run.maps {
        maps.insert(region.as_str().to_owned(), encode_run_map_val(map));
    }
    let mut event_decks = Map::new();
    for (region, keys) in &run.event_decks {
        event_decks.insert(region.as_str().to_owned(), json!(keys));
    }
    let mut encounter_decks = Map::new();
    for (region, deck) in &run.encounter_decks {
        let mut inner = Map::new();
        if *region != ActRegion::Ending {
            inner.insert("first".to_owned(), json!(deck.first));
        }
        inner.insert("combat".to_owned(), json!(deck.combat));
        inner.insert("elite".to_owned(), json!(deck.elite));
        inner.insert("boss".to_owned(), json!(deck.boss));
        encounter_decks.insert(region.as_str().to_owned(), Value::Object(inner));
    }

    let combat = match &run.combat {
        None => Value::Null,
        Some(c) => wrap_envelope("combat", encode_combat_val(c)?),
    };
    let active_encounter = match &run.active_encounter {
        None => Value::Null,
        Some((kind, key)) => json!([kind.as_str(), key]),
    };

    Ok(json!({
        "items": wrap_envelope("run_items", encode_run_items_val(&run.items)?),
        "maps": Value::Object(maps),
        "rng": run.rng.state(),
        "position": run.position,
        "combat": combat,
        "active_encounter": active_encounter,
        "shop": encode_run_shop_val(&run.shop)?,
        "event": encode_run_event_val(&run.event)?,
        "event_encounter": encode_run_event_option_val(&run.event_encounter)?,
        "opening": encode_run_event_val(&run.opening)?,
        "character": run.character.map(Character::as_str),
        "floor": run.floor,
        "event_decks": Value::Object(event_decks),
        "colorless_unlocked": run.colorless_unlocked,
        "region": run.region.as_str(),
        "maps_revealed": run.maps_revealed,
        "phase": run.phase.as_str(),
        "ascension": run.ascension,
        "bosses_defeated": run.bosses_defeated,
        "act_keys": run.act_keys.iter().map(|k| k.as_str()).collect::<Vec<_>>(),
        "act_four_unlocked": run.act_four_unlocked,
        "rewards": encode_run_rewards_val(&run.rewards)?,
        "encounter_decks": Value::Object(encounter_decks),
        "enemy_pools": run.enemy_pools,
    }))
}

#[inline(never)]
fn decode_run_val(val: &Value) -> Result<Run, String> {
    let mut obj = as_object(val)?.clone();
    drop_retired_fields(
        &mut obj,
        &[
            ("daily", json!([])),
            ("daily_event", json!(false)),
            ("daily_transform", json!(false)),
            (
                "daily_outcomes",
                json!({ "specialized_card": Value::Null, "sealed_rarities": Value::Null }),
            ),
            ("quick_start", Value::Null),
            ("draft", Value::Null),
            ("specialized", json!([])),
            ("uncertain_future", json!(false)),
        ],
    )?;
    obj.remove("neow_complete");

    require_keys(
        &obj,
        &[
            "items",
            "maps",
            "rng",
            "position",
            "combat",
            "active_encounter",
            "shop",
            "event",
            "event_encounter",
            "opening",
            "character",
            "floor",
            "event_decks",
            "colorless_unlocked",
            "region",
            "maps_revealed",
            "phase",
            "ascension",
            "bosses_defeated",
            "act_keys",
            "act_four_unlocked",
            "rewards",
            "encounter_decks",
            "enemy_pools",
        ],
    )?;

    let mut maps = BTreeMap::new();
    for (region_str, map_val) in as_object(&obj["maps"])? {
        maps.insert(
            ActRegion::from_str(region_str)?,
            decode_run_map_val(map_val)?,
        );
    }

    let region = ActRegion::from_str(as_str(&obj["region"])?)?;
    let phase = RunPhase::from_str(as_str(&obj["phase"])?)?;
    let rng = Rng::from_state(as_u64(&obj["rng"])?);
    let asc_i64 = as_nonneg_i64(&obj["ascension"])?;
    if asc_i64 > 13 {
        return Err("invalid run ascension".to_owned());
    }
    let ascension = asc_i64 as u8;
    let position = opt_str(&obj["position"])?;
    let maps_revealed = as_array(&obj["maps_revealed"])?
        .iter()
        .map(|v| Ok(as_str(v)?.to_owned()))
        .collect::<Result<Vec<_>, String>>()?;

    let combat = if obj["combat"].is_null() {
        None
    } else {
        Some(decode_combat_val(unwrap_envelope(
            &obj["combat"],
            "combat",
        )?)?)
    };

    let map = maps
        .get(&region)
        .ok_or_else(|| "missing current region map".to_owned())?;
    if position
        .as_ref()
        .is_some_and(|p| !map.rooms.contains_key(p))
        || !maps_revealed.iter().all(|r| map.rooms.contains_key(r))
        || (phase == RunPhase::Combat) != combat.is_some()
    {
        return Err("invalid run checkpoint".to_owned());
    }

    let character = match opt_str(&obj["character"])? {
        None => None,
        Some(s) => Some(Character::from_str(&s)?),
    };
    let items = decode_run_items_val(unwrap_envelope(&obj["items"], "run_items")?)?;

    let active_encounter = if obj["active_encounter"].is_null() {
        None
    } else {
        let arr = as_array(&obj["active_encounter"])?;
        match arr.as_slice() {
            [k, v] => Some((ActiveEncounterKind::from_str(as_str(k)?)?, run_string(v)?)),
            _ => return Err("invalid active_encounter tuple".to_owned()),
        }
    };

    let mut event_decks = BTreeMap::new();
    for (rstr, keys_val) in as_object(&obj["event_decks"])? {
        event_decks.insert(ActRegion::from_str(rstr)?, run_strings(keys_val)?);
    }

    let mut encounter_decks = BTreeMap::new();
    for (rstr, deck_val) in as_object(&obj["encounter_decks"])? {
        let dobj = as_object(deck_val)?;
        let mut deck = RunEncounterDeck::default();
        for (cat, keys_val) in dobj {
            let keys = run_strings(keys_val)?;
            match cat.as_str() {
                "first" => deck.first = keys,
                "combat" => deck.combat = keys,
                "elite" => deck.elite = keys,
                "boss" => deck.boss = keys,
                other => return Err(format!("unknown encounter deck category: {other}")),
            }
        }
        encounter_decks.insert(ActRegion::from_str(rstr)?, deck);
    }

    let mut enemy_pools = BTreeMap::new();
    for (k, v) in as_object(&obj["enemy_pools"])? {
        if k.is_empty() {
            return Err("invalid enemy pool key".to_owned());
        }
        enemy_pools.insert(k.clone(), run_strings(v)?);
    }

    let act_keys = as_array(&obj["act_keys"])?
        .iter()
        .map(|v| ActKey::from_str(as_str(v)?))
        .collect::<Result<Vec<_>, _>>()?;

    let run = Run {
        items,
        maps: maps.into(),
        rng,
        position,
        combat,
        active_encounter,
        shop: decode_run_shop_val(&obj["shop"])?,
        event: decode_run_event_val(&obj["event"])?,
        event_encounter: decode_run_event_option_val(&obj["event_encounter"])?,
        opening: decode_run_event_val(&obj["opening"])?,
        character,
        floor: as_nonneg_i64(&obj["floor"])?,
        event_decks: event_decks.into(),
        colorless_unlocked: as_bool(&obj["colorless_unlocked"])?,
        region,
        maps_revealed,
        phase,
        ascension,
        bosses_defeated: as_nonneg_i64(&obj["bosses_defeated"])?,
        act_keys,
        act_four_unlocked: as_bool(&obj["act_four_unlocked"])?,
        rewards: decode_run_rewards_val(&obj["rewards"])?,
        encounter_decks: encounter_decks.into(),
        enemy_pools: enemy_pools.into(),
        catalog: None,
    };
    run.validate()?;
    Ok(run)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;

    #[test]
    fn round_trips_all_combat_documents_in_elixir_codec_v1_fixture() {
        let fixture_json = include_str!("../tests/fixtures/codec_v1.json");
        let fixture: Value = serde_json::from_str(fixture_json).unwrap();
        let obj = fixture.as_object().unwrap();

        macro_rules! check_kind {
            ($key:literal, $decode:ident, $encode:ident) => {{
                let doc = &obj[$key];
                let expected_canonical = serde_json::to_string(doc).unwrap();
                let decoded = $decode(&expected_canonical)
                    .unwrap_or_else(|e| panic!("failed decoding {}: {e}", $key));
                let reencoded =
                    $encode(&decoded).unwrap_or_else(|e| panic!("failed encoding {}: {e}", $key));
                assert_eq!(
                    reencoded, expected_canonical,
                    "canonical parity mismatch for {}",
                    $key
                );
            }};
        }

        check_kind!("action", decode_action, encode_action);
        check_kind!("card", decode_card, encode_card);
        check_kind!("catalog", decode_catalog, encode_catalog);
        check_kind!("combat", decode_combat, encode_combat);
        check_kind!("combat_action", decode_combat_action, encode_combat_action);
        check_kind!("die_control", decode_die_control, encode_die_control);
        check_kind!("enemy_pattern", decode_enemy_pattern, encode_enemy_pattern);
        check_kind!("potion", decode_potion, encode_potion);
        check_kind!("relic", decode_relic, encode_relic);
        check_kind!("rule", decode_rule, encode_rule);
        check_kind!("state", decode_state, encode_state);

        // Also check trigger
        let trig_doc = &obj["trigger"];
        let trig_canonical = serde_json::to_string(trig_doc).unwrap();
        let trig = decode_trigger(&trig_canonical).unwrap();
        assert_eq!(encode_trigger(&trig).unwrap(), trig_canonical);
    }

    #[test]
    fn round_trips_entire_board_game_catalog_through_spire_codec() {
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();

        for (key, card) in &bg.cards {
            let enc = encode_card(card).unwrap_or_else(|e| panic!("encode card {key}: {e}"));
            let dec = decode_card(&enc).unwrap_or_else(|e| panic!("decode card {key}: {e}"));
            assert_eq!(&dec, card, "card round-trip mismatch: {key}");
        }
        for (key, potion) in &bg.potions {
            let enc = encode_potion(potion).unwrap_or_else(|e| panic!("encode potion {key}: {e}"));
            let dec = decode_potion(&enc).unwrap_or_else(|e| panic!("decode potion {key}: {e}"));
            assert_eq!(&dec, potion, "potion round-trip mismatch: {key}");
        }
        for (key, relic) in &bg.relics {
            let enc = encode_relic(relic).unwrap_or_else(|e| panic!("encode relic {key}: {e}"));
            let dec = decode_relic(&enc).unwrap_or_else(|e| panic!("decode relic {key}: {e}"));
            assert_eq!(&dec, relic, "relic round-trip mismatch: {key}");
        }
        for (key, monster) in &bg.monsters {
            let enc = encode_enemy_pattern(&monster.pattern)
                .unwrap_or_else(|e| panic!("encode pattern {key}: {e}"));
            let dec =
                decode_enemy_pattern(&enc).unwrap_or_else(|e| panic!("decode pattern {key}: {e}"));
            assert_eq!(dec, monster.pattern, "pattern round-trip mismatch: {key}");
        }
    }

    #[test]
    fn round_trips_runtime_rules_and_rejects_bad_schema_versions() {
        let runtime_rules = vec![
            RuntimeRule::Poison(Poison {}),
            RuntimeRule::CardHistory(CardHistory {
                owner: Target::Id("p".to_owned()),
                card: CardRef::Copy("c1".to_owned()),
            }),
            RuntimeRule::FinishScry(FinishScry {
                owner: Target::Id("p".to_owned()),
                cards: vec![CardRef::Copy("c1".to_owned())],
            }),
            RuntimeRule::FinishCard(FinishCard {
                owner: Target::Id("p".to_owned()),
                card: CardRef::Copy("c1".to_owned()),
                kind: "attack".to_owned(),
                destination: "discard".to_owned(),
                force_destination: false,
            }),
            RuntimeRule::CardReplay(CardReplay {
                owner: Target::Id("p".to_owned()),
                card: CardRef::Copy("c1".to_owned()),
                target: Some(Target::Id("e1".to_owned())),
                body: Box::new(RuntimeRule::empty_sequence()),
                x_energy: 2,
                retained_last_turn: 1,
                manual_play: 1,
            }),
            RuntimeRule::CardCopy(CardCopy {
                op: "finish_card_copy".to_owned(),
                owner: Target::Id("p".to_owned()),
                source: None,
                target: None,
                copy: Some(CardRef::Copy("@instance/1".to_owned())),
                kind: Some("skill".to_owned()),
                x_energy: None,
                retained_last_turn: None,
                eligibility: None,
                history: None,
            }),
        ];

        for rule in runtime_rules {
            let enc = encode_rule(&rule).unwrap();
            let dec = decode_rule(&enc).unwrap();
            assert_eq!(dec, rule);
        }

        let bad = r#"{"schema_version":2,"kind":"rule","payload":{"op":"sequence","effects":[]}}"#;
        assert!(decode_rule(bad).is_err());
    }

    #[test]
    fn golden_codec_v1_completes_all_16_run_kinds_bit_for_bit() {
        let golden: Value =
            serde_json::from_str(include_str!("../tests/fixtures/codec_v1.json")).unwrap();

        let item_act_canonical = serde_json::to_string(&golden["run_item_action"]).unwrap();
        let item_act = decode_run_item_action(&item_act_canonical).unwrap();
        assert_eq!(
            encode_run_item_action(&item_act).unwrap(),
            item_act_canonical
        );

        let run_act_canonical = serde_json::to_string(&golden["run_action"]).unwrap();
        let run_act = decode_run_action(&run_act_canonical).unwrap();
        assert_eq!(encode_run_action(&run_act).unwrap(), run_act_canonical);

        let items_canonical = serde_json::to_string(&golden["run_items"]).unwrap();
        let items = decode_run_items(&items_canonical).unwrap();
        assert_eq!(encode_run_items(&items).unwrap(), items_canonical);

        let run_canonical = serde_json::to_string(&golden["run"]).unwrap();
        let run = decode_run(&run_canonical).unwrap();
        assert_eq!(encode_run(&run).unwrap(), run_canonical);
    }

    #[test]
    fn run_codec_defaults_and_retired_field_rejections_and_populated_roundtrips() {
        let golden: Value =
            serde_json::from_str(include_str!("../tests/fixtures/codec_v1.json")).unwrap();

        // Retired fields in run_items
        for (field, bad_val) in [
            ("reward_modifiers", json!(["upgraded"])),
            ("reward_character", json!("ironclad")),
        ] {
            let mut doc = golden["run_items"].clone();
            doc["payload"][field] = bad_val;
            let raw = serde_json::to_string(&doc).unwrap();
            assert!(decode_run_items(&raw).is_err());
        }

        // Retired fields in run
        for (field, bad_val) in [
            ("daily", json!(["hoarder"])),
            ("daily_event", json!(true)),
            ("daily_transform", json!(true)),
            (
                "daily_outcomes",
                json!({ "specialized_card": "BGStrike_R", "sealed_rarities": null }),
            ),
            ("quick_start", json!("city")),
            ("draft", json!({ "picks": 1 })),
            ("specialized", json!(["BGStrike_R"])),
            ("uncertain_future", json!(true)),
        ] {
            let mut doc = golden["run"].clone();
            doc["payload"][field] = bad_val;
            let raw = serde_json::to_string(&doc).unwrap();
            assert!(decode_run(&raw).is_err());
        }

        // Ignored legacy field neow_complete is tolerated on decode
        let mut doc = golden["run"].clone();
        doc["payload"]["neow_complete"] = json!(true);
        let dec = decode_run(&serde_json::to_string(&doc).unwrap()).unwrap();
        assert_eq!(
            encode_run(&dec).unwrap(),
            serde_json::to_string(&golden["run"]).unwrap()
        );

        // Populated live run with Neow + Relic + Combat round-trips and keeps working once catalog is attached
        let bg = std::sync::Arc::new(
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .unwrap(),
        );
        let run = Run::board_game_seeded(
            bg.clone(),
            Character::Silent,
            crate::run::BoardGameOptions {
                seed: 31,
                act_four_unlocked: true,
                colorless_unlocked: true,
                ..Default::default()
            },
        )
        .unwrap();
        let encoded = encode_run(&run).unwrap();
        let decoded = decode_run(&encoded).unwrap();
        assert_eq!(decoded, run);
        let resumed = decoded.attach_catalog(bg.clone());
        assert!(!resumed.legal_actions().unwrap().is_empty());

        // Active Combat checkpoint round-trip
        let combat_run = Run::board_game_seeded(
            bg.clone(),
            Character::Ironclad,
            crate::run::BoardGameOptions {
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
        let combat_run = combat_run.step(&RunAction::BeginCombat).unwrap();
        let dec_combat_run = decode_run(&encode_run(&combat_run).unwrap()).unwrap();
        assert_eq!(dec_combat_run, combat_run);
        assert_eq!(dec_combat_run.phase, RunPhase::Combat);
        let resumed_combat = dec_combat_run.attach_catalog(bg);
        let first_combat_action = resumed_combat
            .legal_actions()
            .unwrap()
            .into_iter()
            .next()
            .unwrap();
        assert!(resumed_combat.step(&first_combat_action).is_ok());

        // Omitted optional defaults in run_items & run_rewards & run_map rooms
        let mut min_items = golden["run_items"].clone();
        let p = min_items["payload"].as_object_mut().unwrap();
        p.remove("active_encounter");
        p.remove("encounter_sequence");
        p.remove("encounter_gold");
        p.remove("encounter_items");
        assert!(decode_run_items(&serde_json::to_string(&min_items).unwrap()).is_ok());

        let mut min_run = golden["run"].clone();
        min_run["payload"]["rewards"]
            .as_object_mut()
            .unwrap()
            .remove("bonus_potions");
        min_run["payload"]["maps"]["exordium"]["rooms"][0]
            .as_object_mut()
            .unwrap()
            .remove("token_back");
        assert!(decode_run(&serde_json::to_string(&min_run).unwrap()).is_ok());

        // Round-trip all RunAction variants including nested Shop, Event, Reward, Item, Combat
        let sample_actions = vec![
            RunAction::EnterRoom("r1_1".to_owned()),
            RunAction::IgnorePath("BGWingBoots".to_owned(), "r2_1".to_owned()),
            RunAction::Event(EventAction {
                key: "pay_relic".to_owned(),
                payment: Some(EventPayment::Relic("BoardGame:BurningBlood".to_owned())),
            }),
            RunAction::Shop(ShopAction::BuyShopItem(2)),
            RunAction::Shop(ShopAction::ShopRemove("c1".to_owned())),
            RunAction::Reward(RewardAction::ClaimGoldReward),
            RunAction::Reward(RewardAction::ClaimReward(
                RewardKind::Normal,
                RewardClaim::Item(RunItemAction::ClaimRunReward(1)),
            )),
            RunAction::Reward(RewardAction::ClaimReward(
                RewardKind::Potion,
                RewardClaim::Take,
            )),
            RunAction::Item(RunItemAction::Shared(CombatAction::EndTurn)),
            RunAction::Combat(CombatAction::EndTurn),
            RunAction::BeginCombat,
            RunAction::OpenCombatItem,
            RunAction::CombatItem(RunItemAction::BuyItem),
            RunAction::ResumeCombatItem,
            RunAction::FinishCombat,
            RunAction::Recall,
            RunAction::ClaimSapphire,
        ];
        for action in sample_actions {
            let s = encode_run_action(&action).unwrap();
            let d = decode_run_action(&s).unwrap();
            assert_eq!(d, action);
        }
    }

    #[test]
    fn decode_combat_rejects_missing_living_enemy_track() {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = std::sync::Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));
        let mut run = crate::run::Run::board_game_seeded(
            cat,
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 11,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        for _ in 0..10 {
            if run.phase == crate::run::RunPhase::Combat {
                break;
            }
            let actions = run.legal_actions().expect("legal_actions");
            let chosen = actions
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom(_)))
                .unwrap_or(&actions[0])
                .clone();
            run = run.step(&chosen).expect("step");
        }
        let combat = run.combat.expect("combat");
        let mut doc: Value = serde_json::from_str(&encode_combat(&combat).unwrap()).unwrap();
        doc["payload"]["enemy_tracks"]
            .as_object_mut()
            .expect("enemy_tracks object")
            .clear();
        let res = decode_combat(&serde_json::to_string(&doc).unwrap());
        assert!(
            res.is_err(),
            "decode_combat must reject checkpoint missing living enemy tracks"
        );
    }
}
