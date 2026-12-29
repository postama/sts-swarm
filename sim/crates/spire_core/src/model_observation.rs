//! Public player-visible observations, canonical action references, and pre-normalized
//! static catalog tables matching `Spire.ModelObservation` (`sim/lib/spire/model_observation.ex`).
//!
//! Collections marked `ordering: "unordered"` carry no positional meaning; bags retain
//! duplicate mechanics via `{ "key": ..., "count": ... }` multiplicities sorted by canonical JSON.
//! Hidden draw-pile order and RNG state are never exposed.

use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::sync::{Arc, Mutex, OnceLock};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::CardRef;
use crate::card_play::CardSupplyOps;
use crate::catalog::{BoardGameCatalog, Card, EnemyMove, EnemyPattern, Potion, Power, Relic};
use crate::enemies::{m2b_host, EnemyIntentOps, EnemyMoveOps, EnemyPatternOps, EnemyRegrowthOps};
use crate::features::{
    canonical_term, prewalk_enemy_move, prewalk_value, ElixirTerm, PrewalkedEnemyMove,
    PrewalkedTokens,
};
use crate::mechanics::{
    card_mechanics as raw_card_mechanics, die_control_mechanics as raw_die_control_mechanics,
    encounter_reward_mechanics as raw_encounter_reward_mechanics,
    enemy_move_mechanics as raw_enemy_move_mechanics,
    enemy_pattern_mechanics as raw_enemy_pattern_mechanics, literal_q,
    potion_mechanics as raw_potion_mechanics, power_mechanics as raw_power_mechanics,
    relic_mechanics as raw_relic_mechanics, run_item_handoff_mechanics, runtime_rule_mechanics,
    trigger_mechanics as raw_trigger_mechanics,
};
use crate::merchant::ShopAction;
use crate::powers::ActivePowerOps;
use crate::run::{Run, RunAction};
use crate::run_event::EventPayment;
use crate::run_items::{OwnedRelic, RunItemAction};
use crate::run_rewards::{RewardAction, RewardClaim, RewardKind};
use crate::state::State;
use crate::subsystems::{OrbsOps, PoisonOps};
use crate::types::{
    Action, Actor, ActorRole, CardHistoryEntry, ChoiceCandidate, ChooseEnemyTarget, Combat,
    CombatAction, EnemySelectionKind, OrbType, Stance, Status,
};

const SHIV_CAPACITY: i64 = 5;

// ---------------------------------------------------------------------------
// Canonical JSON & Observation Key
// ---------------------------------------------------------------------------

/// Deterministic canonical JSON observation key suitable for MCTS transposition tables.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[cfg(test)]
pub struct ObservationKey(pub String);

#[cfg(test)]
impl ObservationKey {
    pub fn from_value(value: &Value) -> Self {
        Self(canonical_json(value))
    }
}

/// Returns a canonical `ObservationKey` for any observation `Value`.
#[cfg(test)]
pub fn observation_key(value: &Value) -> ObservationKey {
    ObservationKey::from_value(value)
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub(crate) struct HeldCardModifiers {
    retained: bool,
    retain_granted: bool,
    end_protected: bool,
    free: bool,
    discount: i64,
}

impl HeldCardModifiers {
    pub(crate) fn new(combat: &Combat, zones: &crate::state::Zones, copy: &str) -> Self {
        Self {
            retained: zones.retained.iter().any(|c| c == copy),
            retain_granted: zones.retain_grants.iter().any(|c| c == copy),
            end_protected: combat.end_protected.iter().any(|c| c == copy),
            free: zones.free_grants.iter().any(|c| c == copy),
            discount: zones.cost_discounts.get(copy).copied().unwrap_or(0),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct PublicZoneKey {
    draw_count: usize,
    draw_blocked: bool,
    discard_top: Option<String>,
    hand: Vec<(String, HeldCardModifiers)>,
    discard: Vec<String>,
    exhaust: Vec<String>,
    supply: Vec<String>,
    playing: Vec<String>,
    powers: Vec<String>,
    scry: Vec<String>,
    attached: Vec<String>,
    known_top: Vec<String>,
    known_draw: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
struct CardPlayKey {
    copy: String,
    owner: String,
    definition: u32,
    x_energy: i64,
    entered: bool,
    fixed_zero: bool,
}

/// Compact typed MCTS transposition key built directly from `&Combat` + `&StaticObservationCache`
/// without constructing or serializing a `serde_json::Value` tree.
///
/// Retains public state needed for both legal action mapping and continuation.
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub struct CombatObsKey {
    phase: crate::types::CombatPhase,
    turn: usize,
    player: String,
    hand_size: usize,
    energy_per_turn: i64,
    wrath_end_pending: bool,
    acting_enemy: Option<String>,
    enemy_order: Vec<String>,
    pending_intents: Vec<String>,
    remaining_enemies: Vec<String>,
    actors: Vec<(String, Actor)>,
    enemy_layout: crate::types::EnemyLayout,
    enemy_tracks: Vec<(String, crate::types::EnemyTrack, Option<&'static str>, u32)>,
    zones: Vec<(String, PublicZoneKey)>,
    visible_cards: Vec<(String, u32)>,
    stances: Vec<(String, Stance)>,
    shivs: Vec<(String, i64)>,
    poison: Vec<(String, i64)>,
    die: (Option<i64>, Option<i64>, bool, Option<usize>),
    powers: Vec<(String, Vec<(u32, i64, Option<Option<i64>>, &'static str)>)>,
    potions: Vec<(String, usize, Vec<u32>)>,
    potion_deck_count: usize,
    potion_offers: Vec<(String, Vec<u32>)>,
    turn_stats: Vec<(String, crate::types::TurnStats)>,
    combat_stats: Vec<(String, crate::types::CombatStats)>,
    escaped: Vec<String>,
    death_arrivals: Vec<String>,
    summons: Vec<(String, String)>,
    regrowing: Vec<String>,
    card_history: Vec<(String, Option<String>, bool, i64, u32)>,
    card_plays: Vec<CardPlayKey>,
    card_copies: Vec<(String, String, Option<String>, Option<usize>)>,
    play_stack: Vec<(String, Option<String>, String, Vec<(String, i64)>)>,
    hp_loss_guards: Vec<(String, Vec<(String, i64)>)>,
    legal_actions: Vec<CombatActionRef>,
    ethereal_reactions: Vec<usize>,
    triggers_sig: String,
    // Rare dynamic fields (None when empty/absent in the common case).
    pending_choice_json: Option<String>,
    reactions_pending_json: Option<String>,
    reaction_continuations_json: Option<String>,
    card_attachments_json: Option<String>,
    die_controls_json: Option<String>,
    state_enemy_intents_json: Option<String>,
    run_item_request_json: Option<String>,
    encounter_reward_json: Option<String>,
}

/// Memo table for serialized reaction-trigger signatures keyed by `(Arc pointer, one_shots,
/// turn_uses, combat_uses)`. Each entry retains a clone of `Shared<BTreeMap<String, Trigger>>`
/// so the map's `Arc` strong count stays `>= 2` (forcing copy-on-write to a new address on
/// mutation and preventing address reuse across rollouts for the search's lifetime).
pub(crate) type TriggerMemo = HashMap<
    (usize, Vec<String>, Vec<(String, i64)>, Vec<(String, i64)>),
    (
        crate::types::Shared<BTreeMap<String, crate::ast::Trigger>>,
        String,
    ),
>;

/// Builds a typed `CombatObsKey` directly from `combat` without building `serde_json::Value`.
///
/// `trigger_memo` caches serialized trigger-bag signatures keyed by the `Arc` pointer of
/// `state.reactions.triggers` (when `card_history` is empty and no hidden-card trigger exists)
/// to avoid re-serializing static power/relic triggers on every MCTS step.
pub(crate) fn combat_obs_key(
    combat: &Combat,
    cache: &StaticObservationCache,
    trigger_memo: &mut TriggerMemo,
) -> Result<(CombatObsKey, Vec<CombatActionRef>), String> {
    let actions = combat_action_refs_with_legal(combat, &combat.legal_actions()?, cache)?;
    let key = combat_obs_key_with_actions(combat, actions.clone(), cache, trigger_memo)?;
    Ok((key, actions))
}

/// Projects an existing legal list to the sorted public action space used by search.
pub(crate) fn combat_action_pairs_from_legal(
    legal: &[CombatAction],
) -> Result<Vec<(CombatActionRef, CombatAction)>, String> {
    legal
        .iter()
        .map(|action| Ok((combat_action_ref(action, None)?, action.clone())))
        .collect()
}

pub(crate) fn combat_action_refs_with_legal(
    combat: &Combat,
    legal: &[CombatAction],
    cache: &StaticObservationCache,
) -> Result<Vec<CombatActionRef>, String> {
    let slots = if legal.iter().any(uses_combat_slot) {
        Some(build_combat_slots(combat, legal, cache)?.0)
    } else {
        None
    };
    let mut actions = legal
        .iter()
        .map(|action| combat_action_ref(action, slots.as_ref()))
        .collect::<Result<Vec<_>, _>>()?;
    actions.sort();
    actions.dedup();
    Ok(actions)
}

pub(crate) fn combat_obs_key_with_actions(
    combat: &Combat,
    legal_actions: Vec<CombatActionRef>,
    cache: &StaticObservationCache,
    trigger_memo: &mut TriggerMemo,
) -> Result<CombatObsKey, String> {
    let state = &combat.state;
    let hslots = if state.card_history.is_empty() {
        HashMap::new()
    } else {
        history_slots(&state.card_history)
    };

    let die_entries = if state.die_controls.is_empty() {
        Vec::new()
    } else {
        die_control_entries(state)
    };
    let die_pending_slot = state.die.pending.as_deref().and_then(|id| {
        die_entries
            .iter()
            .position(|(entry_id, _)| entry_id.as_str() == id)
    });

    // Zones + visible card copies
    let mut visible_all: BTreeSet<&str> = BTreeSet::new();
    let mut zones_vec = Vec::with_capacity(state.zones.len());
    for (id, piles) in &state.zones {
        for pile in [
            &piles.hand,
            &piles.discard,
            &piles.exhaust,
            &piles.supply,
            &piles.playing,
            &piles.powers,
            &piles.scry,
            &piles.attached,
            &piles.known_top,
            &piles.known_draw,
        ] {
            for copy in pile {
                visible_all.insert(copy.as_str());
            }
        }
        let mut hand: Vec<_> = piles
            .hand
            .iter()
            .map(|copy| (copy.clone(), HeldCardModifiers::new(combat, piles, copy)))
            .collect();
        hand.sort_by(|a, b| a.0.cmp(&b.0));
        let sorted_vec = |src: &[String]| -> Vec<String> {
            let mut v = src.to_vec();
            v.sort();
            v
        };
        zones_vec.push((
            id.clone(),
            PublicZoneKey {
                draw_count: piles.draw.len(),
                draw_blocked: piles.draw_blocked,
                discard_top: piles.discard.last().cloned(),
                hand,
                discard: sorted_vec(&piles.discard),
                exhaust: sorted_vec(&piles.exhaust),
                supply: sorted_vec(&piles.supply),
                playing: piles.playing.clone(),
                powers: sorted_vec(&piles.powers),
                scry: piles.scry.clone(),
                attached: sorted_vec(&piles.attached),
                known_top: piles.known_top.clone(),
                known_draw: piles.known_draw_tail().cloned().collect(),
            },
        ));
    }

    // Resolve public membership, including the known membership of the hidden draw tail.
    let mut visible_cards = Vec::with_capacity(visible_all.len());
    for &copy in &visible_all {
        let card = combat.catalog.card_in_state(state, copy)?;
        let id = cache.cached_card(card)?.id;
        visible_cards.push((copy.to_owned(), id));
    }

    // Enemy tracks + idle_status + pattern ID
    let host = m2b_host();
    let mut enemy_tracks = Vec::with_capacity(combat.enemy_tracks.len());
    for (id, track) in &combat.enemy_tracks {
        let pattern = &combat.enemy_rules[id];
        let pat_id = cache.cached_enemy_pattern(pattern)?.id;
        let status = match track.selection {
            None => None,
            Some(_) => {
                let mv = EnemyPatternOps::move_for(pattern, track)?;
                EnemyMoveOps::idle_status(
                    mv,
                    state,
                    &EnemyIntentOps::bindings(id, &combat.player),
                    &host,
                )?
            }
        };
        enemy_tracks.push((id.clone(), track.clone(), status, pat_id));
    }

    // Powers bag per owner
    let mut powers = Vec::with_capacity(state.powers.len());
    for (owner, owner_powers) in &state.powers {
        let mut items = Vec::with_capacity(owner_powers.len());
        for (key, entry) in owner_powers {
            let pid = cache.cached_power(&entry.definition)?.id;
            let active_rem = if entry.definition.active.is_some() {
                Some(ActivePowerOps::remaining(state, owner, key))
            } else {
                None
            };
            items.push((pid, entry.stacks, active_rem, source_kind(key)));
        }
        items.sort_unstable();
        powers.push((owner.clone(), items));
    }

    // Potions & offers
    let mut potions = Vec::with_capacity(state.potions.len());
    for (owner, inv) in &state.potions {
        let mut ids = Vec::with_capacity(inv.items.len());
        for p in &inv.items {
            ids.push(cache.cached_potion(p)?.id);
        }
        potions.push((owner.clone(), inv.limit, ids));
    }
    let mut potion_offers = Vec::with_capacity(state.potion_offers.len());
    for (owner, offers) in &state.potion_offers {
        let mut ids = Vec::with_capacity(offers.len());
        for p in offers {
            ids.push(cache.cached_potion(p)?.id);
        }
        potion_offers.push((owner.clone(), ids));
    }

    // Stats
    let mut turn_stats = Vec::with_capacity(state.actors.len());
    let mut combat_stats = Vec::with_capacity(state.actors.len());
    for id in state.actors.keys() {
        turn_stats.push((
            id.clone(),
            state.turn_stats.get(id).cloned().unwrap_or_default(),
        ));
        combat_stats.push((
            id.clone(),
            state.combat_stats.get(id).cloned().unwrap_or_default(),
        ));
    }

    // Card history
    let mut card_history = Vec::with_capacity(state.card_history.len());
    for entry in &state.card_history {
        let cid = cache.cached_card(&entry.card)?.id;
        card_history.push((
            entry.owner.clone(),
            entry.source.clone(),
            entry.fixed_zero,
            entry.x_energy,
            cid,
        ));
    }

    let mut card_plays = Vec::with_capacity(state.card_play_snapshots.len());
    for (copy, play) in &state.card_play_snapshots {
        card_plays.push(CardPlayKey {
            copy: copy.clone(),
            owner: play.owner.clone(),
            definition: cache.cached_card(&play.card)?.id,
            x_energy: play.x_energy,
            entered: play.entered,
            fixed_zero: play.fixed_zero,
        });
    }

    // Visible card copies
    let mut card_copies = Vec::new();
    for (copy, entry) in &state.card_copies {
        if !visible_all.contains(copy.as_str()) {
            continue;
        }
        let hslot = entry.history.and_then(|hid| hslots.get(&hid).copied());
        card_copies.push((
            copy.clone(),
            entry.owner.clone(),
            entry.source.clone(),
            hslot,
        ));
    }

    // Play stack & HP loss guards
    let play_stack = state
        .play_stack
        .iter()
        .map(|e| {
            (
                e.owner.clone(),
                e.copy.clone(),
                e.kind.clone(),
                e.retaliations
                    .iter()
                    .map(|(k, &v)| (k.clone(), v))
                    .collect(),
            )
        })
        .collect();
    let hp_loss_guards = state
        .hp_loss_guards
        .iter()
        .map(|(owner, entries)| {
            (
                owner.clone(),
                entries
                    .iter()
                    .map(|e| (e.card.clone(), e.remaining))
                    .collect(),
            )
        })
        .collect();

    // Escaped, death_arrivals, summons, regrowing
    let mut escaped = state.escaped.clone();
    escaped.sort();
    let death_arrivals: Vec<String> = state.death_arrivals.keys().cloned().collect();
    let summons: Vec<(String, String)> = state
        .summons
        .iter()
        .map(|(id, e)| (id.clone(), e.owner.clone()))
        .collect();
    let mut regrowing: Vec<String> = EnemyRegrowthOps::eligible(state)?
        .into_iter()
        .map(|(id, _)| id)
        .collect();
    regrowing.sort();

    // Reaction triggers signature (memoized by Arc pointer when no hidden card trigger & no card history)
    let has_card_trigger = state
        .reactions
        .triggers
        .values()
        .any(|t| matches!(t.card, Some(CardRef::Copy(_))));
    let triggers_sig = if !has_card_trigger && state.card_history.is_empty() {
        let ptr = Arc::as_ptr(state.reactions.triggers.as_arc()) as usize;
        let memo_key = (
            ptr,
            state.reactions.one_shots.clone(),
            state
                .reactions
                .turn_uses
                .iter()
                .map(|(k, &v)| (k.clone(), v))
                .collect(),
            state
                .reactions
                .combat_uses
                .iter()
                .map(|(k, &v)| (k.clone(), v))
                .collect(),
        );
        if let Some((_, sig)) = trigger_memo.get(&memo_key) {
            sig.clone()
        } else {
            let sig = serialize_visible_triggers(state, &hslots)?;
            trigger_memo.insert(memo_key, (state.reactions.triggers.clone(), sig.clone()));
            sig
        }
    } else {
        serialize_visible_triggers(state, &hslots)?
    };

    // Rare dynamic fields
    let pending_choice_json = match &state.pending_choice {
        None => None,
        Some(ch) => {
            let raw_spec = runtime_rule_mechanics(&ch.spec)?;
            let op = raw_spec.get("op").and_then(Value::as_str);
            // Multi-card choices apply effects in candidate order or use it
            // to break cost ties, even though public action refs are unordered.
            let is_ordered = matches!(op, Some("scry" | "choose_option"))
                || (op == Some("choose_cards") && ch.maximum > 1);
            let spec = mechanics_with_history(raw_spec, Some(&hslots));
            let cont: Vec<Value> = ch
                .continuation
                .iter()
                .map(|r| {
                    Ok(mechanics_with_history(
                        runtime_rule_mechanics(r)?,
                        Some(&hslots),
                    ))
                })
                .collect::<Result<Vec<_>, String>>()?;
            let cands: Vec<Value> = ch.candidates.iter().map(|c| json!(c)).collect();
            let candidates = if is_ordered {
                ordered_values(cands)
            } else {
                unordered_values(cands)
            };
            let completion = if let Some(c) = &ch.completion {
                Some((&c.owner, &c.copy, cache.cached_card(&c.card)?.id))
            } else {
                None
            };
            Some(canonical_json(&json!({
                "spec": spec,
                "minimum": literal_q("count", ch.minimum as i64),
                "maximum": literal_q("count", ch.maximum as i64),
                "candidates": candidates,
                "continuation": ordered_values(cont),
                "completion": completion,
                "ethereal": ch.ethereal,
            })))
        }
    };

    let reactions_pending_json = if state.reactions.pending.is_empty() {
        None
    } else {
        let proj = project_reactions(state, &hslots)?;
        Some(canonical_json(proj.get("pending").unwrap_or(&Value::Null)))
    };

    let reaction_continuations_json = if state.reaction_continuations.is_empty() {
        None
    } else {
        let items: Vec<Value> = state
            .reaction_continuations
            .iter()
            .map(|c| {
                let body = mechanics_with_history(runtime_rule_mechanics(&c.body)?, Some(&hslots));
                Ok(json!({ "body": body, "combat": c.combat }))
            })
            .collect::<Result<Vec<_>, String>>()?;
        Some(canonical_json(&ordered_values(items)))
    };

    let card_attachments_json = if state.card_attachments.is_empty() {
        None
    } else {
        let mut m = Map::new();
        for (card, entry) in &state.card_attachments {
            m.insert(
                card.clone(),
                json!({
                    "owner": entry.owner,
                    "target": entry.target,
                    "phase": entry.phase,
                    "power": *cache.power_mechanics(&entry.power)?,
                    "damage": literal_q("damage", entry.damage),
                }),
            );
        }
        Some(canonical_json(&Value::Object(m)))
    };

    let die_controls_json = if die_entries.is_empty() {
        None
    } else {
        let mut m = Map::new();
        for (slot, (_id, raw_rule)) in die_entries.iter().enumerate() {
            let norm = mechanics_with_history(raw_rule.clone(), Some(&hslots));
            m.insert(slot.to_string(), norm);
        }
        Some(canonical_json(&Value::Object(m)))
    };

    let state_enemy_intents_json = if state.enemy_intents.is_empty() {
        None
    } else {
        let mut m = Map::new();
        for (id, rule) in &state.enemy_intents {
            m.insert(
                id.clone(),
                mechanics_with_history(runtime_rule_mechanics(rule)?, Some(&hslots)),
            );
        }
        Some(canonical_json(&Value::Object(m)))
    };

    let run_item_request_json = state
        .run_item_request
        .as_ref()
        .map(|req| canonical_json(&mechanics(run_item_handoff_mechanics(req))));

    let encounter_reward_json = combat
        .encounter_reward
        .as_ref()
        .map(|r| canonical_json(&raw_encounter_reward_mechanics(r)));

    let mut ethereal_reactions = Vec::with_capacity(combat.ethereal_reactions.len());
    if !combat.ethereal_reactions.is_empty() {
        let order = reaction_ids(state)?;
        for id in &combat.ethereal_reactions {
            let slot = order
                .iter()
                .position(|candidate| candidate == id)
                .ok_or_else(|| format!("missing ethereal reaction slot for {id}"))?;
            ethereal_reactions.push(slot);
        }
        ethereal_reactions.sort_unstable();
    }

    Ok(CombatObsKey {
        phase: combat.phase,
        turn: combat.turn,
        player: combat.player.clone(),
        hand_size: combat.hand_size,
        energy_per_turn: combat.energy_per_turn,
        wrath_end_pending: combat.wrath_end_pending,
        acting_enemy: combat.acting_enemy.clone(),
        enemy_order: combat.enemy_order.clone(),
        pending_intents: combat.pending_intents.clone(),
        remaining_enemies: combat.remaining_enemies.clone(),
        actors: state
            .actors
            .iter()
            .map(|(k, v)| {
                let mut actor = v.clone();
                if actor.orbs.len() > 1 {
                    actor.orbs.sort();
                }
                (k.clone(), actor)
            })
            .collect(),
        enemy_layout: state.enemy_layout.clone(),
        enemy_tracks,
        zones: zones_vec,
        visible_cards,
        stances: state.stances.iter().map(|(k, &v)| (k.clone(), v)).collect(),
        shivs: state.shivs.iter().map(|(k, &v)| (k.clone(), v)).collect(),
        poison: state.poison.iter().map(|(k, &v)| (k.clone(), v)).collect(),
        die: (
            state.die.initial,
            state.die.face,
            state.die.locked,
            die_pending_slot,
        ),
        powers,
        potions,
        potion_deck_count: state.potion_deck.as_ref().map_or(0, |d| d.len()),
        potion_offers,
        turn_stats,
        combat_stats,
        escaped,
        death_arrivals,
        summons,
        regrowing,
        card_history,
        card_plays,
        card_copies,
        play_stack,
        hp_loss_guards,
        legal_actions,
        ethereal_reactions,
        triggers_sig,
        pending_choice_json,
        reactions_pending_json,
        reaction_continuations_json,
        card_attachments_json,
        die_controls_json,
        state_enemy_intents_json,
        run_item_request_json,
        encounter_reward_json,
    })
}

fn serialize_visible_triggers(
    state: &State,
    hslots: &HashMap<i64, usize>,
) -> Result<String, String> {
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
    let mut triggers = Vec::new();
    for (id, trigger) in &state.reactions.triggers {
        if trigger.card.as_ref().is_some_and(
            |c| matches!(c, CardRef::Copy(copy) if hidden_cards.contains(copy.as_str())),
        ) {
            continue;
        }
        let rule = mechanics_with_history(raw_trigger_mechanics(trigger)?, Some(hslots));
        triggers.push(json!({
            "rule": rule,
            "one_shot": state.reactions.one_shots.contains(id),
            "turn_uses_remaining": remaining_uses(trigger.max_per_turn, &state.reactions.turn_uses, id),
            "combat_uses_remaining": remaining_uses(trigger.max_per_combat, &state.reactions.combat_uses, id),
        }));
    }
    Ok(canonical_json(&bag_values(triggers)))
}

/// Serializes `value` as canonical key-sorted JSON.
/// (`serde_json::Map` is backed by `BTreeMap`, so keys are already sorted.)
pub fn canonical_json(value: &Value) -> String {
    serde_json::to_string(value).unwrap_or_default()
}

/// Compares two JSON values in Erlang/Elixir term order:
/// `number < atom (false < nil < true) < map (size, then sorted keys, then values) < list < string`.
pub fn cmp_elixir_value(a: &Value, b: &Value) -> Ordering {
    let rank = |v: &Value| -> u8 {
        match v {
            Value::Number(_) => 0,
            Value::Bool(_) | Value::Null => 1,
            Value::Object(m) if m.len() == 1 && m.contains_key("$tuple") => 2,
            Value::Object(_) => 3,
            Value::Array(_) => 4,
            Value::String(_) => 5,
        }
    };
    let ra = rank(a);
    let rb = rank(b);
    if ra != rb {
        return ra.cmp(&rb);
    }
    match (a, b) {
        (Value::Number(na), Value::Number(nb)) => {
            if let (Some(ia), Some(ib)) = (na.as_i64(), nb.as_i64()) {
                ia.cmp(&ib)
            } else {
                let fa = na.as_f64().unwrap_or(0.0);
                let fb = nb.as_f64().unwrap_or(0.0);
                fa.total_cmp(&fb)
            }
        }
        (Value::Bool(_) | Value::Null, Value::Bool(_) | Value::Null) => {
            let atom_str = |v: &Value| match v {
                Value::Bool(false) => "false",
                Value::Null => "nil",
                Value::Bool(true) => "true",
                _ => unreachable!(),
            };
            atom_str(a).cmp(atom_str(b))
        }
        (Value::Object(ma), Value::Object(mb))
            if ma.len() == 1
                && mb.len() == 1
                && ma.contains_key("$tuple")
                && mb.contains_key("$tuple") =>
        {
            let ta = ma["$tuple"].as_array().map(Vec::as_slice).unwrap_or(&[]);
            let tb = mb["$tuple"].as_array().map(Vec::as_slice).unwrap_or(&[]);
            ta.len().cmp(&tb.len()).then_with(|| {
                for (ea, eb) in ta.iter().zip(tb.iter()) {
                    let ord = cmp_elixir_value(ea, eb);
                    if ord != Ordering::Equal {
                        return ord;
                    }
                }
                Ordering::Equal
            })
        }
        (Value::Object(ma), Value::Object(mb)) => ma.len().cmp(&mb.len()).then_with(|| {
            let mut ka: Vec<&String> = ma.keys().collect();
            let mut kb: Vec<&String> = mb.keys().collect();
            ka.sort();
            kb.sort();
            for (k1, k2) in ka.iter().zip(kb.iter()) {
                let ord = k1.cmp(k2);
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            for k in &ka {
                let ord = cmp_elixir_value(&ma[*k], &mb[*k]);
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            Ordering::Equal
        }),
        (Value::Array(la), Value::Array(lb)) => {
            for (ea, eb) in la.iter().zip(lb.iter()) {
                let ord = cmp_elixir_value(ea, eb);
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            la.len().cmp(&lb.len())
        }
        (Value::String(sa), Value::String(sb)) => sa.cmp(sb),
        _ => Ordering::Equal,
    }
}

// ---------------------------------------------------------------------------
// Pre-normalized Static Observation Cache
// ---------------------------------------------------------------------------

#[derive(Debug, Clone)]
pub(crate) struct CachedCard {
    pub id: u32,
    pub normalized: Arc<Value>,
    pub tokens: PrewalkedTokens,
}

#[derive(Debug, Clone)]
pub(crate) struct CachedPower {
    pub id: u32,
    pub normalized: Arc<Value>,
    pub tokens: PrewalkedTokens,
    pub canonical_term: Arc<ElixirTerm>,
}

#[derive(Debug, Clone)]
pub(crate) struct CachedPotion {
    pub id: u32,
    pub normalized: Arc<Value>,
    pub potion_tokens: PrewalkedTokens,
    pub offer_tokens: PrewalkedTokens,
}

#[derive(Debug, Clone)]
pub(crate) struct CachedEnemyPattern {
    pub id: u32,
    pub source: EnemyPattern,
    pub normalized: Arc<Value>,
    pub pattern_tokens: PrewalkedTokens,
    pub script_moves: Vec<Arc<Value>>,
    pub die_moves: Vec<Arc<Value>>,
    pub script_move_tokens: Vec<PrewalkedEnemyMove>,
    pub die_move_tokens: Vec<PrewalkedEnemyMove>,
}

const SEMANTIC_KIND_CARD: u8 = 1;
const SEMANTIC_KIND_POWER: u8 = 2;
const SEMANTIC_KIND_POTION: u8 = 3;
const SEMANTIC_KIND_PATTERN: u8 = 4;

const DYNAMIC_CACHE_LIMIT: usize = 1024;

/// Deterministic 128-bit FNV-1a digest over `(kind, canonical_json)` so the interner never
/// retains arbitrarily large canonical JSON strings in process-global memory.
fn semantic_digest_128(kind: u8, s: &str) -> u128 {
    const OFFSET: u128 = 0x6c62_272e_07bb_0142_62b8_2175_6295_c58d;
    const PRIME: u128 = 0x0000_0000_0100_0000_0000_0000_0000_013b;
    let mut h = OFFSET ^ u128::from(kind);
    h = h.wrapping_mul(PRIME);
    for &b in s.as_bytes() {
        h ^= u128::from(b);
        h = h.wrapping_mul(PRIME);
    }
    h
}

#[derive(Default)]
struct SemanticInterner {
    next_id: u32,
    static_ids: HashMap<(u8, u128), u32>,
    dynamic_ids: HashMap<(u8, u128), u32>,
}

/// Process-wide semantic interner mapping `(entity_kind, digest(canonical_json(normalized)))`
/// to a stable `u32` ID.
/// - Catalog-backed entries (`permanent = true`) stay pinned for the process lifetime.
/// - Uncached dynamic entries (`permanent = false`) are bounded to `DYNAMIC_CACHE_LIMIT`
///   entries (17-byte keys, zero retained canonical JSON strings).
fn intern_semantic_id(kind: u8, normalized: &Value, permanent: bool) -> u32 {
    static INTERNER: OnceLock<Mutex<SemanticInterner>> = OnceLock::new();
    let mutex = INTERNER.get_or_init(|| Mutex::new(SemanticInterner::default()));
    let key = (kind, semantic_digest_128(kind, &canonical_json(normalized)));
    let mut guard = mutex.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(&id) = guard.static_ids.get(&key) {
        return id;
    }
    if let Some(&id) = guard.dynamic_ids.get(&key) {
        if permanent {
            guard.dynamic_ids.remove(&key);
            guard.static_ids.insert(key, id);
        }
        return id;
    }
    guard.next_id = guard
        .next_id
        .checked_add(1)
        .expect("semantic interner ID overflow");
    let id = guard.next_id;
    if permanent {
        guard.static_ids.insert(key, id);
    } else {
        if guard.dynamic_ids.len() >= DYNAMIC_CACHE_LIMIT {
            guard.dynamic_ids.clear();
        }
        guard.dynamic_ids.insert(key, id);
    }
    id
}

/// Thread-local bucketed cache bounded by total retained entries (not just outer map keys).
struct BoundedBucketCache<K, V> {
    map: HashMap<K, Vec<V>>,
    total_entries: usize,
}

impl<K, V> Default for BoundedBucketCache<K, V> {
    fn default() -> Self {
        Self {
            map: HashMap::new(),
            total_entries: 0,
        }
    }
}

impl<K: Eq + std::hash::Hash, V> BoundedBucketCache<K, V> {
    fn get(&self, key: &K) -> Option<&Vec<V>> {
        self.map.get(key)
    }

    fn insert(&mut self, key: K, value: V) {
        if self.total_entries >= DYNAMIC_CACHE_LIMIT {
            self.map.clear();
            self.total_entries = 0;
        }
        self.map.entry(key).or_default().push(value);
        self.total_entries += 1;
    }
}

/// Pre-normalized static catalog cache for immutable board-game mechanics.
///
/// Build once from `&BoardGameCatalog` (or install globally via `StaticObservationCache::init_global`)
/// to avoid re-normalizing and re-walking static cards, relics, potions, powers, and enemy moves
/// on every `observe_combat` / `observe_run` / MCTS expansion call.
#[derive(Debug, Default)]
pub struct StaticObservationCache {
    cards: HashMap<String, Vec<(Card, Arc<CachedCard>)>>,
    powers: HashMap<String, Vec<(Power, Arc<CachedPower>)>>,
    potions: HashMap<String, Vec<(Potion, Arc<CachedPotion>)>>,
    relics: HashMap<String, Vec<(Relic, Arc<Value>)>>,
    relics_by_key: HashMap<String, Arc<Value>>,
    enemy_patterns: HashMap<(usize, usize, Option<i64>), Vec<Arc<CachedEnemyPattern>>>,
}

static GLOBAL_CACHE: OnceLock<StaticObservationCache> = OnceLock::new();

impl StaticObservationCache {
    /// Creates an empty cache (falls back to on-the-fly normalization on misses).
    pub(crate) fn new() -> Self {
        Self::default()
    }

    /// Pre-normalizes observed mechanics and pre-walks enemy patterns in `BoardGameCatalog`.
    pub(crate) fn from_board_game_catalog(catalog: &BoardGameCatalog) -> Result<Self, String> {
        let mut cache = Self::new();

        for card in catalog.cards.values() {
            cache.insert_card(card)?;
            if let Some(up) = &card.upgrade {
                cache.insert_card(up)?;
            }
        }
        // Also pre-cache the shared_status variant of BGBurn used in burning-elite / supply combat.
        if let Some(burn) = catalog.cards.get("BGBurn") {
            if let Ok(shared_burn) = CardSupplyOps::shared_status(burn) {
                cache.insert_card(&shared_burn)?;
            }
        }

        for power in catalog.powers.values() {
            cache.insert_power(power)?;
        }

        for potion in catalog.potions.values() {
            cache.insert_potion(potion)?;
        }

        for (key, relic) in &catalog.relics {
            let norm = cache.insert_relic(relic)?;
            cache.relics_by_key.insert(key.clone(), norm);
        }

        for monster in catalog.monsters.values() {
            cache.insert_enemy_pattern(&monster.pattern)?;
        }

        Ok(cache)
    }

    /// Pre-normalizes every card definition in a runtime `Catalog`.
    /// Initializes the process-wide `OnceLock` cache from `catalog` (idempotent).
    pub fn init_global(catalog: &BoardGameCatalog) -> Result<&'static Self, String> {
        Self::get_or_init_global(catalog)
    }

    /// Returns the process-wide cache, initializing it from `catalog` on first call.
    pub(crate) fn get_or_init_global(catalog: &BoardGameCatalog) -> Result<&'static Self, String> {
        if let Some(existing) = GLOBAL_CACHE.get() {
            return Ok(existing);
        }
        let built = Self::from_board_game_catalog(catalog)?;
        let _ = GLOBAL_CACHE.set(built);
        Ok(GLOBAL_CACHE.get().expect("global cache initialized"))
    }

    /// Returns the process-wide cache if initialized.
    pub(crate) fn global() -> Option<&'static Self> {
        GLOBAL_CACHE.get()
    }

    fn build_cached_card(card: &Card, permanent: bool) -> Result<Arc<CachedCard>, String> {
        let normalized = Arc::new(mechanics(raw_card_mechanics(card)?));
        let id = intern_semantic_id(SEMANTIC_KIND_CARD, &normalized, permanent);
        let tokens = prewalk_value(&normalized, "card", &["entity"], 1);
        Ok(Arc::new(CachedCard {
            id,
            normalized,
            tokens,
        }))
    }

    fn build_cached_power(power: &Power, permanent: bool) -> Result<Arc<CachedPower>, String> {
        let normalized = Arc::new(mechanics(raw_power_mechanics(power)?));
        let id = intern_semantic_id(SEMANTIC_KIND_POWER, &normalized, permanent);
        let tokens = prewalk_value(&normalized, "definition", &["entity", "installed"], 2);
        let term = Arc::new(canonical_term(&normalized));
        Ok(Arc::new(CachedPower {
            id,
            normalized,
            tokens,
            canonical_term: term,
        }))
    }

    fn build_cached_potion(potion: &Potion, permanent: bool) -> Result<Arc<CachedPotion>, String> {
        let normalized = Arc::new(mechanics(raw_potion_mechanics(potion)?));
        let id = intern_semantic_id(SEMANTIC_KIND_POTION, &normalized, permanent);
        let potion_tokens = prewalk_value(&normalized, "potion", &["entity"], 1);
        let offer_tokens = prewalk_value(&normalized, "potion_offer", &["entity"], 1);
        Ok(Arc::new(CachedPotion {
            id,
            normalized,
            potion_tokens,
            offer_tokens,
        }))
    }

    fn build_cached_enemy_pattern(
        pattern: &EnemyPattern,
        permanent: bool,
    ) -> Result<Arc<CachedEnemyPattern>, String> {
        let normalized = Arc::new(mechanics(raw_enemy_pattern_mechanics(pattern)?));
        let id = intern_semantic_id(SEMANTIC_KIND_PATTERN, &normalized, permanent);
        let pattern_tokens = prewalk_value(&normalized, "pattern", &["entity"], 1);
        let mut script_moves = Vec::with_capacity(pattern.script.len());
        let mut script_move_tokens = Vec::with_capacity(pattern.script.len());
        for m in &pattern.script {
            let mv = Arc::new(mechanics(raw_enemy_move_mechanics(m)?));
            script_move_tokens.push(prewalk_enemy_move(&mv));
            script_moves.push(mv);
        }
        let mut die_moves = Vec::with_capacity(pattern.die_moves.len());
        let mut die_move_tokens = Vec::with_capacity(pattern.die_moves.len());
        for m in &pattern.die_moves {
            let mv = Arc::new(mechanics(raw_enemy_move_mechanics(m)?));
            die_move_tokens.push(prewalk_enemy_move(&mv));
            die_moves.push(mv);
        }
        Ok(Arc::new(CachedEnemyPattern {
            id,
            source: pattern.clone(),
            normalized,
            pattern_tokens,
            script_moves,
            die_moves,
            script_move_tokens,
            die_move_tokens,
        }))
    }

    fn insert_card(&mut self, card: &Card) -> Result<Arc<CachedCard>, String> {
        if let Some(bucket) = self.cards.get(&card.key) {
            if let Some((_, existing)) = bucket.iter().find(|(c, _)| c == card) {
                return Ok(Arc::clone(existing));
            }
        }
        let entry = Self::build_cached_card(card, true)?;
        self.cards
            .entry(card.key.clone())
            .or_default()
            .push((card.clone(), Arc::clone(&entry)));
        Ok(entry)
    }

    fn insert_power(&mut self, power: &Power) -> Result<Arc<CachedPower>, String> {
        if let Some(bucket) = self.powers.get(&power.key) {
            if let Some((_, existing)) = bucket.iter().find(|(p, _)| p == power) {
                return Ok(Arc::clone(existing));
            }
        }
        let entry = Self::build_cached_power(power, true)?;
        self.powers
            .entry(power.key.clone())
            .or_default()
            .push((power.clone(), Arc::clone(&entry)));
        Ok(entry)
    }

    fn insert_potion(&mut self, potion: &Potion) -> Result<Arc<CachedPotion>, String> {
        if let Some(bucket) = self.potions.get(&potion.key) {
            if let Some((_, existing)) = bucket.iter().find(|(p, _)| p == potion) {
                return Ok(Arc::clone(existing));
            }
        }
        let entry = Self::build_cached_potion(potion, true)?;
        self.potions
            .entry(potion.key.clone())
            .or_default()
            .push((potion.clone(), Arc::clone(&entry)));
        Ok(entry)
    }

    fn insert_relic(&mut self, relic: &Relic) -> Result<Arc<Value>, String> {
        let bucket = self.relics.entry(relic.key.clone()).or_default();
        if let Some((_, existing)) = bucket.iter().find(|(r, _)| r == relic) {
            return Ok(Arc::clone(existing));
        }
        let normalized = Arc::new(mechanics(raw_relic_mechanics(relic)?));
        bucket.push((relic.clone(), Arc::clone(&normalized)));
        Ok(normalized)
    }

    fn insert_enemy_pattern(&mut self, pattern: &EnemyPattern) -> Result<(), String> {
        let key = (
            pattern.script.len(),
            pattern.die_moves.len(),
            pattern.loop_start,
        );
        if let Some(bucket) = self.enemy_patterns.get(&key) {
            if bucket.iter().any(|e| &e.source == pattern) {
                return Ok(());
            }
        }
        let entry = Self::build_cached_enemy_pattern(pattern, true)?;
        self.enemy_patterns.entry(key).or_default().push(entry);
        Ok(())
    }

    /// Looks up a pre-normalized & pre-walked card entry.
    pub(crate) fn cached_card(&self, card: &Card) -> Result<Arc<CachedCard>, String> {
        if let Some(bucket) = self.cards.get(&card.key) {
            if let Some((_, entry)) = bucket.iter().find(|(c, _)| c == card) {
                return Ok(Arc::clone(entry));
            }
        }
        thread_local! {
            static DYNAMIC_CARD_CACHE: std::cell::RefCell<BoundedBucketCache<String, (Card, Arc<CachedCard>)>> =
                std::cell::RefCell::new(BoundedBucketCache::default());
        }
        DYNAMIC_CARD_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            if let Some(bucket) = cache.get(&card.key) {
                if let Some((_, entry)) = bucket.iter().find(|(c, _)| c == card) {
                    return Ok(Arc::clone(entry));
                }
            }
            let entry = Self::build_cached_card(card, false)?;
            cache.insert(card.key.clone(), (card.clone(), Arc::clone(&entry)));
            Ok(entry)
        })
    }

    /// Looks up a pre-normalized card, falling back to memoized normalization on miss.
    pub(crate) fn card_mechanics(&self, card: &Card) -> Result<Arc<Value>, String> {
        Ok(Arc::clone(&self.cached_card(card)?.normalized))
    }

    /// Looks up a pre-normalized & pre-walked power entry.
    pub(crate) fn cached_power(&self, power: &Power) -> Result<Arc<CachedPower>, String> {
        if let Some(bucket) = self.powers.get(&power.key) {
            if let Some((_, entry)) = bucket.iter().find(|(p, _)| p == power) {
                return Ok(Arc::clone(entry));
            }
        }
        thread_local! {
            static DYNAMIC_POWER_CACHE: std::cell::RefCell<BoundedBucketCache<String, (Power, Arc<CachedPower>)>> =
                std::cell::RefCell::new(BoundedBucketCache::default());
        }
        DYNAMIC_POWER_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            if let Some(bucket) = cache.get(&power.key) {
                if let Some((_, entry)) = bucket.iter().find(|(p, _)| p == power) {
                    return Ok(Arc::clone(entry));
                }
            }
            let entry = Self::build_cached_power(power, false)?;
            cache.insert(power.key.clone(), (power.clone(), Arc::clone(&entry)));
            Ok(entry)
        })
    }

    /// Looks up a pre-normalized power, falling back to a thread-local memoized
    /// normalization on miss (e.g. relic/monster combat powers not in `catalog.powers`).
    pub(crate) fn power_mechanics(&self, power: &Power) -> Result<Arc<Value>, String> {
        Ok(Arc::clone(&self.cached_power(power)?.normalized))
    }

    /// Looks up a pre-normalized & pre-walked potion entry.
    pub(crate) fn cached_potion(&self, potion: &Potion) -> Result<Arc<CachedPotion>, String> {
        if let Some(bucket) = self.potions.get(&potion.key) {
            if let Some((_, entry)) = bucket.iter().find(|(p, _)| p == potion) {
                return Ok(Arc::clone(entry));
            }
        }
        thread_local! {
            static DYNAMIC_POTION_CACHE: std::cell::RefCell<BoundedBucketCache<String, (Potion, Arc<CachedPotion>)>> =
                std::cell::RefCell::new(BoundedBucketCache::default());
        }
        DYNAMIC_POTION_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            if let Some(bucket) = cache.get(&potion.key) {
                if let Some((_, entry)) = bucket.iter().find(|(p, _)| p == potion) {
                    return Ok(Arc::clone(entry));
                }
            }
            let entry = Self::build_cached_potion(potion, false)?;
            cache.insert(potion.key.clone(), (potion.clone(), Arc::clone(&entry)));
            Ok(entry)
        })
    }

    /// Looks up a pre-normalized potion, falling back to on-the-fly normalization on miss.
    pub(crate) fn potion_mechanics(&self, potion: &Potion) -> Result<Arc<Value>, String> {
        Ok(Arc::clone(&self.cached_potion(potion)?.normalized))
    }

    /// Looks up a pre-normalized relic, falling back to on-the-fly normalization on miss.
    pub(crate) fn relic_mechanics(&self, relic: &Relic) -> Result<Arc<Value>, String> {
        if let Some(bucket) = self.relics.get(&relic.key) {
            if let Some((_, val)) = bucket.iter().find(|(r, _)| r == relic) {
                return Ok(Arc::clone(val));
            }
        }
        Ok(Arc::new(mechanics(raw_relic_mechanics(relic)?)))
    }

    /// Looks up a pre-normalized relic by catalog key (for `Relics.all()[key]` fallback).
    pub(crate) fn relic_by_key(&self, key: &str) -> Option<Arc<Value>> {
        self.relics_by_key.get(key).map(Arc::clone)
    }

    /// Looks up a pre-normalized enemy definition.
    /// Looks up a pre-normalized & pre-walked enemy pattern entry.
    pub(crate) fn cached_enemy_pattern(
        &self,
        pattern: &EnemyPattern,
    ) -> Result<Arc<CachedEnemyPattern>, String> {
        let key = (
            pattern.script.len(),
            pattern.die_moves.len(),
            pattern.loop_start,
        );
        if let Some(bucket) = self.enemy_patterns.get(&key) {
            if let Some(entry) = bucket.iter().find(|e| &e.source == pattern) {
                return Ok(Arc::clone(entry));
            }
        }
        thread_local! {
            static DYNAMIC_PATTERN_CACHE: std::cell::RefCell<
                BoundedBucketCache<(usize, usize, Option<i64>), Arc<CachedEnemyPattern>>,
            > = std::cell::RefCell::new(BoundedBucketCache::default());
        }
        DYNAMIC_PATTERN_CACHE.with(|cell| {
            let mut cache = cell.borrow_mut();
            if let Some(bucket) = cache.get(&key) {
                if let Some(entry) = bucket.iter().find(|e| &e.source == pattern) {
                    return Ok(Arc::clone(entry));
                }
            }
            let entry = Self::build_cached_enemy_pattern(pattern, false)?;
            cache.insert(key, Arc::clone(&entry));
            Ok(entry)
        })
    }

    /// Looks up a pre-normalized enemy pattern.
    pub(crate) fn enemy_pattern_mechanics(
        &self,
        pattern: &EnemyPattern,
    ) -> Result<Arc<Value>, String> {
        Ok(Arc::clone(&self.cached_enemy_pattern(pattern)?.normalized))
    }

    /// Looks up a pre-normalized move within a pattern, falling back to on-the-fly normalization.
    pub(crate) fn enemy_move_mechanics(
        &self,
        pattern: &EnemyPattern,
        kind: EnemySelectionKind,
        index: usize,
        mv: &EnemyMove,
    ) -> Result<Arc<Value>, String> {
        let key = (
            pattern.script.len(),
            pattern.die_moves.len(),
            pattern.loop_start,
        );
        if let Some(bucket) = self.enemy_patterns.get(&key) {
            if let Some(entry) = bucket.iter().find(|e| &e.source == pattern) {
                let list = match kind {
                    EnemySelectionKind::Script => &entry.script_moves,
                    EnemySelectionKind::Die => &entry.die_moves,
                };
                if let Some(val) = list.get(index) {
                    return Ok(Arc::clone(val));
                }
            }
        }
        Ok(Arc::new(mechanics(raw_enemy_move_mechanics(mv)?)))
    }
}

// ---------------------------------------------------------------------------
// Public Action References (Elixir Term Ordering + Canonical JSON)
// ---------------------------------------------------------------------------

/// Compare two `Option<i64>` values in Erlang/Elixir term order:
/// integers (`number`) sort BEFORE `nil` (`atom`), so `Some(n) < None`!
fn cmp_elixir_opt_i64(a: Option<i64>, b: Option<i64>) -> Ordering {
    match (a, b) {
        (Some(x), Some(y)) => x.cmp(&y),
        (Some(_), None) => Ordering::Less,
        (None, Some(_)) => Ordering::Greater,
        (None, None) => Ordering::Equal,
    }
}

/// Compare two `Option<String>` values in Erlang/Elixir term order:
/// `nil` (`atom`) sorts BEFORE `String` (`bitstring`), so `None < Some(s)`.
fn cmp_elixir_opt_str(a: Option<&str>, b: Option<&str>) -> Ordering {
    match (a, b) {
        (None, None) => Ordering::Equal,
        (None, Some(_)) => Ordering::Less,
        (Some(_), None) => Ordering::Greater,
        (Some(x), Some(y)) => x.cmp(y),
    }
}

fn cmp_elixir_action(a: &Action, b: &Action) -> Ordering {
    // Elixir %Spire.Action{} struct map key order: :__struct__, :copy, :target, :x_energy.
    a.copy
        .cmp(&b.copy)
        .then_with(|| cmp_elixir_opt_str(a.target.as_deref(), b.target.as_deref()))
        .then_with(|| cmp_elixir_opt_i64(a.x_energy, b.x_energy))
}

fn cmp_elixir_choose_enemy(a: &ChooseEnemyTarget, b: &ChooseEnemyTarget) -> Ordering {
    // In Erlang, list < bitstring, so Optional(Vec<String>) < Single(String).
    match (a, b) {
        (ChooseEnemyTarget::Optional(la), ChooseEnemyTarget::Optional(lb)) => la.cmp(lb),
        (ChooseEnemyTarget::Optional(_), ChooseEnemyTarget::Single(_)) => Ordering::Less,
        (ChooseEnemyTarget::Single(_), ChooseEnemyTarget::Optional(_)) => Ordering::Greater,
        (ChooseEnemyTarget::Single(sa), ChooseEnemyTarget::Single(sb)) => sa.cmp(sb),
    }
}

/// Public combat action reference produced by `ModelObservation`.
///
/// `Ord` matches exact Erlang/Elixir term ordering so `actions` lists align 1:1
/// with `SpireML.Tactical.Position.observe/1` and `Spire.ModelObservation.combat_action_pairs/1`.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum CombatActionRef {
    EndTurn,
    LockDie,
    UseMiracle,
    ActivatePower(usize),
    ChooseCards(Vec<String>),
    ChooseEnemy(ChooseEnemyTarget),
    ChooseOption(usize),
    ChoosePlayer(String),
    ChooseScryDiscards(Vec<String>),
    ChooseShivOverflow(Vec<String>),
    ClaimPotionOffer(usize),
    Discard(String),
    DiscardPotion(usize),
    FaceRow(usize),
    Play(Action),
    Reaction(usize),
    SkipPotionOffer(usize),
    UsePotion(usize),
    UseRelic(usize),
    UseShiv(String),
    DieControl { slot: usize, value: Option<i64> },
}

impl CombatActionRef {
    fn sort_rank(&self) -> (u8, &'static str) {
        match self {
            Self::EndTurn => (0, "end_turn"),
            Self::LockDie => (0, "lock_die"),
            Self::UseMiracle => (0, "use_miracle"),
            Self::ActivatePower(_) => (1, "activate_power"),
            Self::ChooseCards(_) => (1, "choose_cards"),
            Self::ChooseEnemy(_) => (1, "choose_enemy"),
            Self::ChooseOption(_) => (1, "choose_option"),
            Self::ChoosePlayer(_) => (1, "choose_player"),
            Self::ChooseScryDiscards(_) => (1, "choose_scry_discards"),
            Self::ChooseShivOverflow(_) => (1, "choose_shiv_overflow"),
            Self::ClaimPotionOffer(_) => (1, "claim_potion_offer"),
            Self::Discard(_) => (1, "discard"),
            Self::DiscardPotion(_) => (1, "discard_potion"),
            Self::FaceRow(_) => (1, "face_row"),
            Self::Play(_) => (1, "play"),
            Self::Reaction(_) => (1, "reaction"),
            Self::SkipPotionOffer(_) => (1, "skip_potion_offer"),
            Self::UsePotion(_) => (1, "use_potion"),
            Self::UseRelic(_) => (1, "use_relic"),
            Self::UseShiv(_) => (1, "use_shiv"),
            Self::DieControl { .. } => (2, "die_control"),
        }
    }

    /// Action kind tag matching `SpireTactical.Features.action_kind/1`.
    pub const fn kind(&self) -> &'static str {
        match self {
            Self::EndTurn => "end_turn",
            Self::LockDie => "lock_die",
            Self::UseMiracle => "use_miracle",
            Self::ActivatePower(_) => "activate_power",
            Self::ChooseCards(_) => "choose_cards",
            Self::ChooseEnemy(_) => "choose_enemy",
            Self::ChooseOption(_) => "choose_option",
            Self::ChoosePlayer(_) => "choose_player",
            Self::ChooseScryDiscards(_) => "choose_scry_discards",
            Self::ChooseShivOverflow(_) => "choose_shiv_overflow",
            Self::ClaimPotionOffer(_) => "claim_potion_offer",
            Self::Discard(_) => "discard",
            Self::DiscardPotion(_) => "discard_potion",
            Self::FaceRow(_) => "face_row",
            Self::Play(_) => "play",
            Self::Reaction(_) => "reaction",
            Self::SkipPotionOffer(_) => "skip_potion_offer",
            Self::UsePotion(_) => "use_potion",
            Self::UseRelic(_) => "use_relic",
            Self::UseShiv(_) => "use_shiv",
            Self::DieControl { .. } => "die_control",
        }
    }

    /// Converts to canonical Elixir-term JSON representation.
    pub fn to_value(&self) -> Value {
        match self {
            Self::EndTurn => json!("end_turn"),
            Self::LockDie => json!("lock_die"),
            Self::UseMiracle => json!("use_miracle"),
            Self::ActivatePower(s) => tuple_val(&[json!("activate_power"), json!(s)]),
            Self::ChooseCards(cs) => tuple_val(&[json!("choose_cards"), json!(cs)]),
            Self::ChooseEnemy(t) => tuple_val(&[json!("choose_enemy"), json!(t)]),
            Self::ChooseOption(i) => tuple_val(&[json!("choose_option"), json!(i)]),
            Self::ChoosePlayer(p) => tuple_val(&[json!("choose_player"), json!(p)]),
            Self::ChooseScryDiscards(cs) => tuple_val(&[json!("choose_scry_discards"), json!(cs)]),
            Self::ChooseShivOverflow(cs) => tuple_val(&[json!("choose_shiv_overflow"), json!(cs)]),
            Self::ClaimPotionOffer(s) => tuple_val(&[json!("claim_potion_offer"), json!(s)]),
            Self::Discard(c) => tuple_val(&[json!("discard"), json!(c)]),
            Self::DiscardPotion(s) => tuple_val(&[json!("discard_potion"), json!(s)]),
            Self::FaceRow(r) => tuple_val(&[json!("face_row"), json!(r)]),
            Self::Play(a) => tuple_val(&[
                json!("play"),
                json!({
                    "copy": a.copy,
                    "target": a.target,
                    "x_energy": a.x_energy,
                }),
            ]),
            Self::Reaction(s) => tuple_val(&[json!("reaction"), json!(s)]),
            Self::SkipPotionOffer(s) => tuple_val(&[json!("skip_potion_offer"), json!(s)]),
            Self::UsePotion(s) => tuple_val(&[json!("use_potion"), json!(s)]),
            Self::UseRelic(s) => tuple_val(&[json!("use_relic"), json!(s)]),
            Self::UseShiv(t) => tuple_val(&[json!("use_shiv"), json!(t)]),
            Self::DieControl { slot, value } => {
                tuple_val(&[json!("die_control"), json!(slot), json!(value)])
            }
        }
    }

    /// Parses a canonical Elixir-term JSON value back into a `CombatActionRef`.
    pub fn from_value(val: &Value) -> Result<Self, String> {
        if let Some(atom) = val.as_str() {
            return match atom {
                "end_turn" => Ok(Self::EndTurn),
                "lock_die" => Ok(Self::LockDie),
                "use_miracle" => Ok(Self::UseMiracle),
                other => Err(format!("unknown combat action ref atom: {other}")),
            };
        }
        let elems = extract_tuple(val)?;
        let tag = elems
            .first()
            .and_then(Value::as_str)
            .ok_or_else(|| "combat action ref tuple missing tag".to_owned())?;
        match (tag, elems.len()) {
            ("activate_power", 2) => Ok(Self::ActivatePower(parse_usize(&elems[1])?)),
            ("choose_cards", 2) => Ok(Self::ChooseCards(parse_str_vec(&elems[1])?)),
            ("choose_enemy", 2) => {
                let target: ChooseEnemyTarget = serde_json::from_value(elems[1].clone())
                    .map_err(|e| format!("invalid choose_enemy target: {e}"))?;
                Ok(Self::ChooseEnemy(target))
            }
            ("choose_option", 2) => Ok(Self::ChooseOption(parse_usize(&elems[1])?)),
            ("choose_player", 2) => Ok(Self::ChoosePlayer(parse_str(&elems[1])?)),
            ("choose_scry_discards", 2) => Ok(Self::ChooseScryDiscards(parse_str_vec(&elems[1])?)),
            ("choose_shiv_overflow", 2) => Ok(Self::ChooseShivOverflow(parse_str_vec(&elems[1])?)),
            ("claim_potion_offer", 2) => Ok(Self::ClaimPotionOffer(parse_usize(&elems[1])?)),
            ("discard", 2) => Ok(Self::Discard(parse_str(&elems[1])?)),
            ("discard_potion", 2) => Ok(Self::DiscardPotion(parse_usize(&elems[1])?)),
            ("face_row", 2) => Ok(Self::FaceRow(parse_usize(&elems[1])?)),
            ("play", 2) => {
                let action: Action = serde_json::from_value(elems[1].clone())
                    .map_err(|e| format!("invalid play action: {e}"))?;
                Ok(Self::Play(action))
            }
            ("reaction", 2) => Ok(Self::Reaction(parse_usize(&elems[1])?)),
            ("skip_potion_offer", 2) => Ok(Self::SkipPotionOffer(parse_usize(&elems[1])?)),
            ("use_potion", 2) => Ok(Self::UsePotion(parse_usize(&elems[1])?)),
            ("use_relic", 2) => Ok(Self::UseRelic(parse_usize(&elems[1])?)),
            ("use_shiv", 2) => Ok(Self::UseShiv(parse_str(&elems[1])?)),
            ("die_control", 3) => {
                Ok(Self::DieControl {
                    slot: parse_usize(&elems[1])?,
                    value: if elems[2].is_null() {
                        None
                    } else {
                        Some(elems[2].as_i64().ok_or_else(|| {
                            "die_control value must be integer or null".to_owned()
                        })?)
                    },
                })
            }
            _ => Err(format!(
                "unknown combat action ref tuple: {tag}/{}",
                elems.len()
            )),
        }
    }
}

impl Ord for CombatActionRef {
    fn cmp(&self, other: &Self) -> Ordering {
        self.sort_rank()
            .cmp(&other.sort_rank())
            .then_with(|| match (self, other) {
                (Self::ActivatePower(a), Self::ActivatePower(b))
                | (Self::ChooseOption(a), Self::ChooseOption(b))
                | (Self::ClaimPotionOffer(a), Self::ClaimPotionOffer(b))
                | (Self::DiscardPotion(a), Self::DiscardPotion(b))
                | (Self::FaceRow(a), Self::FaceRow(b))
                | (Self::Reaction(a), Self::Reaction(b))
                | (Self::SkipPotionOffer(a), Self::SkipPotionOffer(b))
                | (Self::UsePotion(a), Self::UsePotion(b))
                | (Self::UseRelic(a), Self::UseRelic(b)) => a.cmp(b),
                (Self::ChooseCards(a), Self::ChooseCards(b))
                | (Self::ChooseScryDiscards(a), Self::ChooseScryDiscards(b))
                | (Self::ChooseShivOverflow(a), Self::ChooseShivOverflow(b)) => a.cmp(b),
                (Self::ChooseEnemy(a), Self::ChooseEnemy(b)) => cmp_elixir_choose_enemy(a, b),
                (Self::ChoosePlayer(a), Self::ChoosePlayer(b))
                | (Self::Discard(a), Self::Discard(b))
                | (Self::UseShiv(a), Self::UseShiv(b)) => a.cmp(b),
                (Self::Play(a), Self::Play(b)) => cmp_elixir_action(a, b),
                (
                    Self::DieControl {
                        slot: sa,
                        value: va,
                    },
                    Self::DieControl {
                        slot: sb,
                        value: vb,
                    },
                ) => sa.cmp(sb).then_with(|| cmp_elixir_opt_i64(*va, *vb)),
                _ => Ordering::Equal,
            })
    }
}

impl PartialOrd for CombatActionRef {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

/// Public event payment reference (`{:relic, slot} | {:potion, idx} | {:card, copy}`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EventPaymentRef {
    Relic(usize),
    Potion(usize),
    Card(String),
}

impl EventPaymentRef {
    pub fn to_value(&self) -> Value {
        match self {
            Self::Relic(slot) => tuple_val(&[json!("relic"), json!(slot)]),
            Self::Potion(idx) => tuple_val(&[json!("potion"), json!(idx)]),
            Self::Card(copy) => tuple_val(&[json!("card"), json!(copy)]),
        }
    }
}

/// Public run-item action reference.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum RunItemActionRef {
    Item(RunItemAction),
    DieControl { slot: usize, value: Option<i64> },
    ChooseRunCards(Vec<String>),
}

impl RunItemActionRef {
    pub fn to_value(&self) -> Value {
        match self {
            Self::DieControl { slot, value } => {
                tuple_val(&[json!("die_control"), json!(slot), json!(value)])
            }
            Self::ChooseRunCards(copies) => tuple_val(&[json!("choose_run_cards"), json!(copies)]),
            Self::Item(action) => run_item_action_to_elixir_value(action),
        }
    }
}

/// Public run action reference produced by `ModelObservation.observe(%Run{})`.
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum RunActionRef {
    ActivateRelic(usize),
    Recall,
    ClaimSapphire,
    Neow(usize),
    Event {
        slot: usize,
        payment: Option<EventPaymentRef>,
    },
    Shop(ShopAction),
    Item(RunItemActionRef),
    Reward(RewardActionRef),
    EnterRoom(String),
    IgnorePath(usize, String),
    FinishRoom,
    EndRun,
    AdvanceRegion,
    Rest,
    Smith(String),
    BeginCombat,
    Combat(CombatActionRef),
    OpenCombatItem,
    CombatItemCombat(CombatActionRef),
    CombatItemRun(RunItemActionRef),
    ResumeCombatItem,
    FinishCombat,
}

/// Public reward action reference (only `Upgrade` `ChooseRunCards` sorts copies).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum RewardActionRef {
    RevealReward(RewardKind),
    SkipReward(RewardKind),
    ClaimGoldReward,
    ClaimRewardTake(RewardKind),
    ClaimRewardItem(RewardKind, RunItemActionRef),
    DiscardForReward(usize),
    ClaimBonusPotion(usize),
    SkipBonusPotion(usize),
}

impl RewardActionRef {
    pub fn to_value(&self) -> Value {
        match self {
            Self::RevealReward(k) => tuple_val(&[json!("reveal_reward"), json!(k.as_str())]),
            Self::SkipReward(k) => tuple_val(&[json!("skip_reward"), json!(k.as_str())]),
            Self::ClaimGoldReward => tuple_val(&[json!("claim_reward"), json!("gold")]),
            Self::ClaimRewardTake(k) => {
                tuple_val(&[json!("claim_reward"), json!(k.as_str()), json!("take")])
            }
            Self::ClaimRewardItem(k, item) => {
                tuple_val(&[json!("claim_reward"), json!(k.as_str()), item.to_value()])
            }
            Self::DiscardForReward(i) => tuple_val(&[json!("discard_for_reward"), json!(i)]),
            Self::ClaimBonusPotion(i) => tuple_val(&[json!("claim_bonus_potion"), json!(i)]),
            Self::SkipBonusPotion(i) => tuple_val(&[json!("skip_bonus_potion"), json!(i)]),
        }
    }
}

impl RunActionRef {
    pub fn to_value(&self) -> Value {
        match self {
            Self::ActivateRelic(slot) => tuple_val(&[json!("activate_relic"), json!(slot)]),
            Self::Recall => json!("recall"),
            Self::ClaimSapphire => json!("claim_sapphire"),
            Self::Neow(slot) => tuple_val(&[json!("neow"), json!(slot)]),
            Self::Event {
                slot,
                payment: None,
            } => tuple_val(&[json!("event"), json!(slot)]),
            Self::Event {
                slot,
                payment: Some(p),
            } => tuple_val(&[json!("event"), json!(slot), p.to_value()]),
            Self::Shop(s) => tuple_val(&[json!("shop"), shop_action_to_elixir_value(s)]),
            Self::Item(i) => tuple_val(&[json!("item"), i.to_value()]),
            Self::Reward(r) => r.to_value(),
            Self::EnterRoom(room) => tuple_val(&[json!("enter_room"), json!(room)]),
            Self::IgnorePath(slot, room) => {
                tuple_val(&[json!("ignore_path"), json!(slot), json!(room)])
            }
            Self::FinishRoom => json!("finish_room"),
            Self::EndRun => json!("end_run"),
            Self::AdvanceRegion => json!("advance_region"),
            Self::Rest => json!("rest"),
            Self::Smith(copy) => tuple_val(&[json!("smith"), json!(copy)]),
            Self::BeginCombat => json!("begin_combat"),
            Self::Combat(ca) => tuple_val(&[json!("combat"), ca.to_value()]),
            Self::OpenCombatItem => json!("open_combat_item"),
            Self::CombatItemCombat(ca) => tuple_val(&[json!("combat_item"), ca.to_value()]),
            Self::CombatItemRun(ia) => tuple_val(&[json!("combat_item"), ia.to_value()]),
            Self::ResumeCombatItem => json!("resume_combat_item"),
            Self::FinishCombat => json!("finish_combat"),
        }
    }
}

fn shop_action_term(s: &ShopAction) -> ElixirTerm {
    match s {
        ShopAction::CloseShop => ElixirTerm::atom("close_shop"),
        ShopAction::ReturnShopStock => ElixirTerm::atom("return_shop_stock"),
        ShopAction::ReturnShopItem(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("return_shop_item"),
            ElixirTerm::Int(*i as i64),
        ),
        ShopAction::BuyShopItem(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("buy_shop_item"),
            ElixirTerm::Int(*i as i64),
        ),
        ShopAction::DiscardShopPotion(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("discard_shop_potion"),
            ElixirTerm::Int(*i as i64),
        ),
        ShopAction::ShopRemove(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("shop_remove"), ElixirTerm::Str(c.clone()))
        }
    }
}

fn combat_action_term(ca: &CombatAction) -> ElixirTerm {
    match ca {
        CombatAction::EndTurn => ElixirTerm::atom("end_turn"),
        CombatAction::LockDie => ElixirTerm::atom("lock_die"),
        CombatAction::UseMiracle => ElixirTerm::atom("use_miracle"),
        CombatAction::FaceRow(r) => {
            ElixirTerm::tuple2(ElixirTerm::atom("face_row"), ElixirTerm::Int(*r as i64))
        }
        CombatAction::DieControl { id, choice } => ElixirTerm::tuple3(
            ElixirTerm::atom("die_control"),
            ElixirTerm::Str(id.clone()),
            match choice {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ),
        CombatAction::Reaction(id) => {
            ElixirTerm::tuple2(ElixirTerm::atom("reaction"), ElixirTerm::Int(*id as i64))
        }
        CombatAction::DiscardPotion(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("discard_potion"),
            ElixirTerm::Int(*i as i64),
        ),
        CombatAction::SkipPotionOffer(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("skip_potion_offer"),
            ElixirTerm::Int(*i as i64),
        ),
        CombatAction::ClaimPotionOffer(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("claim_potion_offer"),
            ElixirTerm::Int(*i as i64),
        ),
        CombatAction::UsePotion(i) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_potion"), ElixirTerm::Int(*i as i64))
        }
        CombatAction::Discard(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("discard"), ElixirTerm::Str(c.clone()))
        }
        CombatAction::ChooseCards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_cards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatAction::ChooseScryDiscards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_scry_discards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatAction::ChooseShivOverflow(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_shiv_overflow"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatAction::UseShiv(t) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_shiv"), ElixirTerm::Str(t.clone()))
        }
        CombatAction::UseRelic(k) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_relic"), ElixirTerm::Str(k.clone()))
        }
        CombatAction::ActivatePower(k) => ElixirTerm::tuple2(
            ElixirTerm::atom("activate_power"),
            ElixirTerm::Str(k.clone()),
        ),
        CombatAction::ChooseOption(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_option"),
            ElixirTerm::Int(*i as i64),
        ),
        CombatAction::ChoosePlayer(p) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_player"),
            ElixirTerm::Str(p.clone()),
        ),
        CombatAction::ChooseEnemy(t) => {
            let tt = match t {
                ChooseEnemyTarget::Single(id) => ElixirTerm::Str(id.clone()),
                ChooseEnemyTarget::Optional(ids) => {
                    ElixirTerm::List(ids.iter().cloned().map(ElixirTerm::Str).collect())
                }
            };
            ElixirTerm::tuple2(ElixirTerm::atom("choose_enemy"), tt)
        }
        CombatAction::Play(a) => ElixirTerm::tuple2(
            ElixirTerm::atom("play"),
            ElixirTerm::Tuple(vec![
                ElixirTerm::Str(a.copy.clone()),
                match &a.target {
                    Some(t) => ElixirTerm::Str(t.clone()),
                    None => ElixirTerm::atom("nil"),
                },
                match a.x_energy {
                    Some(x) => ElixirTerm::Int(x),
                    None => ElixirTerm::atom("nil"),
                },
            ]),
        ),
    }
}

fn run_item_action_term(action: &RunItemAction) -> ElixirTerm {
    match action {
        RunItemAction::ClaimGold => ElixirTerm::atom("claim_gold"),
        RunItemAction::SkipEncounterGold => ElixirTerm::atom("skip_encounter_gold"),
        RunItemAction::SkipRunReward => ElixirTerm::atom("skip_run_reward"),
        RunItemAction::BuyItem => ElixirTerm::atom("buy_item"),
        RunItemAction::SkipItemPurchase => ElixirTerm::atom("skip_item_purchase"),
        RunItemAction::LockEventDie => ElixirTerm::atom("lock_event_die"),
        RunItemAction::JumpRoom(r) => {
            ElixirTerm::tuple2(ElixirTerm::atom("jump_room"), ElixirTerm::Str(r.clone()))
        }
        RunItemAction::ClaimRunReward(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("claim_run_reward"),
            ElixirTerm::Int(*i as i64),
        ),
        RunItemAction::ChooseRunCards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_run_cards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        RunItemAction::SelectItemDeck(d) => ElixirTerm::tuple2(
            ElixirTerm::atom("select_item_deck"),
            ElixirTerm::atom(d.as_str()),
        ),
        RunItemAction::RevealEncounterReward(k) => ElixirTerm::tuple2(
            ElixirTerm::atom("reveal_encounter_reward"),
            ElixirTerm::atom(k.as_str()),
        ),
        RunItemAction::SkipEncounterReward(k) => ElixirTerm::tuple2(
            ElixirTerm::atom("skip_encounter_reward"),
            ElixirTerm::atom(k.as_str()),
        ),
        RunItemAction::Shared(ca) => combat_action_term(ca),
    }
}

pub(crate) fn run_action_elixir_term(action: &RunAction) -> ElixirTerm {
    match action {
        RunAction::Recall => ElixirTerm::atom("recall"),
        RunAction::ClaimSapphire => ElixirTerm::atom("claim_sapphire"),
        RunAction::FinishRoom => ElixirTerm::atom("finish_room"),
        RunAction::EndRun => ElixirTerm::atom("end_run"),
        RunAction::AdvanceRegion => ElixirTerm::atom("advance_region"),
        RunAction::Rest => ElixirTerm::atom("rest"),
        RunAction::BeginCombat => ElixirTerm::atom("begin_combat"),
        RunAction::OpenCombatItem => ElixirTerm::atom("open_combat_item"),
        RunAction::ResumeCombatItem => ElixirTerm::atom("resume_combat_item"),
        RunAction::FinishCombat => ElixirTerm::atom("finish_combat"),
        RunAction::ActivateRelic(key) => ElixirTerm::tuple2(
            ElixirTerm::atom("activate_relic"),
            ElixirTerm::Str(key.clone()),
        ),
        RunAction::Neow(key) => {
            ElixirTerm::tuple2(ElixirTerm::atom("neow"), ElixirTerm::Str(key.clone()))
        }
        RunAction::Event(ev) => match &ev.payment {
            None => ElixirTerm::tuple2(ElixirTerm::atom("event"), ElixirTerm::Str(ev.key.clone())),
            Some(p) => {
                let pt = match p {
                    EventPayment::Relic(rk) => {
                        ElixirTerm::tuple2(ElixirTerm::atom("relic"), ElixirTerm::Str(rk.clone()))
                    }
                    EventPayment::Potion(i) => {
                        ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(*i as i64))
                    }
                    EventPayment::Card(c) => {
                        ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone()))
                    }
                };
                ElixirTerm::tuple3(
                    ElixirTerm::atom("event"),
                    ElixirTerm::Str(ev.key.clone()),
                    pt,
                )
            }
        },
        RunAction::Shop(s) => ElixirTerm::tuple2(ElixirTerm::atom("shop"), shop_action_term(s)),
        RunAction::Item(ia) => {
            ElixirTerm::tuple2(ElixirTerm::atom("item"), run_item_action_term(ia))
        }
        RunAction::Reward(rw) => match rw {
            RewardAction::RevealReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("reveal_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardAction::SkipReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardAction::ClaimGoldReward => {
                ElixirTerm::tuple2(ElixirTerm::atom("claim_reward"), ElixirTerm::atom("gold"))
            }
            RewardAction::ClaimReward(k, RewardClaim::Take) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                ElixirTerm::atom("take"),
            ),
            RewardAction::ClaimReward(k, RewardClaim::Item(ia)) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                run_item_action_term(ia),
            ),
            RewardAction::DiscardForReward(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("discard_for_reward"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardAction::ClaimBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("claim_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardAction::SkipBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
        },
        RunAction::EnterRoom(room) => ElixirTerm::tuple2(
            ElixirTerm::atom("enter_room"),
            ElixirTerm::Str(room.clone()),
        ),
        RunAction::IgnorePath(key, room) => ElixirTerm::tuple3(
            ElixirTerm::atom("ignore_path"),
            ElixirTerm::Str(key.clone()),
            ElixirTerm::Str(room.clone()),
        ),
        RunAction::Smith(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("smith"), ElixirTerm::Str(c.clone()))
        }
        RunAction::Combat(ca) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat"), combat_action_term(ca))
        }
        RunAction::CombatItem(ia) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat_item"), run_item_action_term(ia))
        }
    }
}

fn run_ref_combat_term(ca: &CombatActionRef) -> ElixirTerm {
    match ca {
        CombatActionRef::EndTurn => ElixirTerm::atom("end_turn"),
        CombatActionRef::LockDie => ElixirTerm::atom("lock_die"),
        CombatActionRef::UseMiracle => ElixirTerm::atom("use_miracle"),
        CombatActionRef::ActivatePower(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("activate_power"),
            ElixirTerm::Int(*s as i64),
        ),
        CombatActionRef::ChooseCards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_cards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatActionRef::ChooseEnemy(t) => {
            let tt = match t {
                ChooseEnemyTarget::Single(id) => ElixirTerm::Str(id.clone()),
                ChooseEnemyTarget::Optional(ids) => {
                    ElixirTerm::List(ids.iter().cloned().map(ElixirTerm::Str).collect())
                }
            };
            ElixirTerm::tuple2(ElixirTerm::atom("choose_enemy"), tt)
        }
        CombatActionRef::ChooseOption(i) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_option"),
            ElixirTerm::Int(*i as i64),
        ),
        CombatActionRef::ChoosePlayer(p) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_player"),
            ElixirTerm::Str(p.clone()),
        ),
        CombatActionRef::ChooseScryDiscards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_scry_discards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatActionRef::ChooseShivOverflow(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_shiv_overflow"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        CombatActionRef::ClaimPotionOffer(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("claim_potion_offer"),
            ElixirTerm::Int(*s as i64),
        ),
        CombatActionRef::Discard(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("discard"), ElixirTerm::Str(c.clone()))
        }
        CombatActionRef::DiscardPotion(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("discard_potion"),
            ElixirTerm::Int(*s as i64),
        ),
        CombatActionRef::FaceRow(r) => {
            ElixirTerm::tuple2(ElixirTerm::atom("face_row"), ElixirTerm::Int(*r as i64))
        }
        CombatActionRef::Play(a) => ElixirTerm::tuple2(
            ElixirTerm::atom("play"),
            ElixirTerm::Tuple(vec![
                ElixirTerm::Str(a.copy.clone()),
                match &a.target {
                    Some(t) => ElixirTerm::Str(t.clone()),
                    None => ElixirTerm::atom("nil"),
                },
                match a.x_energy {
                    Some(x) => ElixirTerm::Int(x),
                    None => ElixirTerm::atom("nil"),
                },
            ]),
        ),
        CombatActionRef::Reaction(s) => {
            ElixirTerm::tuple2(ElixirTerm::atom("reaction"), ElixirTerm::Int(*s as i64))
        }
        CombatActionRef::SkipPotionOffer(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("skip_potion_offer"),
            ElixirTerm::Int(*s as i64),
        ),
        CombatActionRef::UsePotion(s) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_potion"), ElixirTerm::Int(*s as i64))
        }
        CombatActionRef::UseRelic(s) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_relic"), ElixirTerm::Int(*s as i64))
        }
        CombatActionRef::UseShiv(t) => {
            ElixirTerm::tuple2(ElixirTerm::atom("use_shiv"), ElixirTerm::Str(t.clone()))
        }
        CombatActionRef::DieControl { slot, value } => ElixirTerm::tuple3(
            ElixirTerm::atom("die_control"),
            ElixirTerm::Int(*slot as i64),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ),
    }
}

fn run_ref_item_term(ia: &RunItemActionRef) -> ElixirTerm {
    match ia {
        RunItemActionRef::DieControl { slot, value } => ElixirTerm::tuple3(
            ElixirTerm::atom("die_control"),
            ElixirTerm::Int(*slot as i64),
            match value {
                Some(v) => ElixirTerm::Int(*v),
                None => ElixirTerm::atom("nil"),
            },
        ),
        RunItemActionRef::ChooseRunCards(cs) => ElixirTerm::tuple2(
            ElixirTerm::atom("choose_run_cards"),
            ElixirTerm::List(cs.iter().cloned().map(ElixirTerm::Str).collect()),
        ),
        RunItemActionRef::Item(action) => run_item_action_term(action),
    }
}

pub(crate) fn run_action_ref_term(r: &RunActionRef) -> ElixirTerm {
    match r {
        RunActionRef::Recall => ElixirTerm::atom("recall"),
        RunActionRef::ClaimSapphire => ElixirTerm::atom("claim_sapphire"),
        RunActionRef::FinishRoom => ElixirTerm::atom("finish_room"),
        RunActionRef::EndRun => ElixirTerm::atom("end_run"),
        RunActionRef::AdvanceRegion => ElixirTerm::atom("advance_region"),
        RunActionRef::Rest => ElixirTerm::atom("rest"),
        RunActionRef::BeginCombat => ElixirTerm::atom("begin_combat"),
        RunActionRef::OpenCombatItem => ElixirTerm::atom("open_combat_item"),
        RunActionRef::ResumeCombatItem => ElixirTerm::atom("resume_combat_item"),
        RunActionRef::FinishCombat => ElixirTerm::atom("finish_combat"),
        RunActionRef::ActivateRelic(s) => ElixirTerm::tuple2(
            ElixirTerm::atom("activate_relic"),
            ElixirTerm::Int(*s as i64),
        ),
        RunActionRef::Neow(s) => {
            ElixirTerm::tuple2(ElixirTerm::atom("neow"), ElixirTerm::Int(*s as i64))
        }
        RunActionRef::Event {
            slot,
            payment: None,
        } => ElixirTerm::tuple2(ElixirTerm::atom("event"), ElixirTerm::Int(*slot as i64)),
        RunActionRef::Event {
            slot,
            payment: Some(p),
        } => {
            let pt = match p {
                EventPaymentRef::Relic(i) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("relic"), ElixirTerm::Int(*i as i64))
                }
                EventPaymentRef::Potion(i) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("potion"), ElixirTerm::Int(*i as i64))
                }
                EventPaymentRef::Card(c) => {
                    ElixirTerm::tuple2(ElixirTerm::atom("card"), ElixirTerm::Str(c.clone()))
                }
            };
            ElixirTerm::tuple3(ElixirTerm::atom("event"), ElixirTerm::Int(*slot as i64), pt)
        }
        RunActionRef::Shop(s) => ElixirTerm::tuple2(ElixirTerm::atom("shop"), shop_action_term(s)),
        RunActionRef::Item(ia) => {
            ElixirTerm::tuple2(ElixirTerm::atom("item"), run_ref_item_term(ia))
        }
        RunActionRef::Reward(rw) => match rw {
            RewardActionRef::RevealReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("reveal_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardActionRef::SkipReward(k) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_reward"),
                ElixirTerm::atom(k.as_str()),
            ),
            RewardActionRef::ClaimGoldReward => {
                ElixirTerm::tuple2(ElixirTerm::atom("claim_reward"), ElixirTerm::atom("gold"))
            }
            RewardActionRef::ClaimRewardTake(k) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                ElixirTerm::atom("take"),
            ),
            RewardActionRef::ClaimRewardItem(k, ia) => ElixirTerm::tuple3(
                ElixirTerm::atom("claim_reward"),
                ElixirTerm::atom(k.as_str()),
                run_ref_item_term(ia),
            ),
            RewardActionRef::DiscardForReward(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("discard_for_reward"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardActionRef::ClaimBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("claim_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
            RewardActionRef::SkipBonusPotion(i) => ElixirTerm::tuple2(
                ElixirTerm::atom("skip_bonus_potion"),
                ElixirTerm::Int(*i as i64),
            ),
        },
        RunActionRef::EnterRoom(room) => ElixirTerm::tuple2(
            ElixirTerm::atom("enter_room"),
            ElixirTerm::Str(room.clone()),
        ),
        RunActionRef::IgnorePath(s, room) => ElixirTerm::tuple3(
            ElixirTerm::atom("ignore_path"),
            ElixirTerm::Int(*s as i64),
            ElixirTerm::Str(room.clone()),
        ),
        RunActionRef::Smith(c) => {
            ElixirTerm::tuple2(ElixirTerm::atom("smith"), ElixirTerm::Str(c.clone()))
        }
        RunActionRef::Combat(ca) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat"), run_ref_combat_term(ca))
        }
        RunActionRef::CombatItemCombat(ca) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat_item"), run_ref_combat_term(ca))
        }
        RunActionRef::CombatItemRun(ia) => {
            ElixirTerm::tuple2(ElixirTerm::atom("combat_item"), run_ref_item_term(ia))
        }
    }
}

fn shop_action_to_elixir_value(action: &ShopAction) -> Value {
    match action {
        ShopAction::CloseShop => json!("close_shop"),
        ShopAction::ReturnShopStock => json!("return_shop_stock"),
        ShopAction::ReturnShopItem(i) => tuple_val(&[json!("return_shop_item"), json!(i)]),
        ShopAction::BuyShopItem(i) => tuple_val(&[json!("buy_shop_item"), json!(i)]),
        ShopAction::DiscardShopPotion(i) => tuple_val(&[json!("discard_shop_potion"), json!(i)]),
        ShopAction::ShopRemove(c) => tuple_val(&[json!("shop_remove"), json!(c)]),
    }
}

fn run_item_action_to_elixir_value(action: &RunItemAction) -> Value {
    match action {
        RunItemAction::ClaimGold => json!("claim_gold"),
        RunItemAction::SkipEncounterGold => json!("skip_encounter_gold"),
        RunItemAction::SkipRunReward => json!("skip_run_reward"),
        RunItemAction::BuyItem => json!("buy_item"),
        RunItemAction::SkipItemPurchase => json!("skip_item_purchase"),
        RunItemAction::LockEventDie => json!("lock_event_die"),
        RunItemAction::JumpRoom(r) => tuple_val(&[json!("jump_room"), json!(r)]),
        RunItemAction::ClaimRunReward(i) => tuple_val(&[json!("claim_run_reward"), json!(i)]),
        RunItemAction::ChooseRunCards(cs) => tuple_val(&[json!("choose_run_cards"), json!(cs)]),
        RunItemAction::SelectItemDeck(d) => {
            tuple_val(&[json!("select_item_deck"), json!(d.as_str())])
        }
        RunItemAction::RevealEncounterReward(k) => {
            tuple_val(&[json!("reveal_encounter_reward"), json!(k.as_str())])
        }
        RunItemAction::SkipEncounterReward(k) => {
            tuple_val(&[json!("skip_encounter_reward"), json!(k.as_str())])
        }
        RunItemAction::Shared(ca) => combat_action_raw_to_elixir_value(ca),
    }
}

fn combat_action_raw_to_elixir_value(action: &CombatAction) -> Value {
    match action {
        CombatAction::EndTurn => json!("end_turn"),
        CombatAction::LockDie => json!("lock_die"),
        CombatAction::UseMiracle => json!("use_miracle"),
        CombatAction::FaceRow(r) => tuple_val(&[json!("face_row"), json!(r)]),
        CombatAction::DieControl { id, choice } => {
            tuple_val(&[json!("die_control"), json!(id), json!(choice)])
        }
        CombatAction::Reaction(id) => tuple_val(&[json!("reaction"), json!(id)]),
        CombatAction::DiscardPotion(i) => tuple_val(&[json!("discard_potion"), json!(i)]),
        CombatAction::SkipPotionOffer(i) => tuple_val(&[json!("skip_potion_offer"), json!(i)]),
        CombatAction::ClaimPotionOffer(i) => tuple_val(&[json!("claim_potion_offer"), json!(i)]),
        CombatAction::UsePotion(i) => tuple_val(&[json!("use_potion"), json!(i)]),
        CombatAction::Discard(c) => tuple_val(&[json!("discard"), json!(c)]),
        CombatAction::ChooseCards(cs) => tuple_val(&[json!("choose_cards"), json!(cs)]),
        CombatAction::ChooseScryDiscards(cs) => {
            tuple_val(&[json!("choose_scry_discards"), json!(cs)])
        }
        CombatAction::ChooseShivOverflow(cs) => {
            tuple_val(&[json!("choose_shiv_overflow"), json!(cs)])
        }
        CombatAction::UseShiv(t) => tuple_val(&[json!("use_shiv"), json!(t)]),
        CombatAction::UseRelic(k) => tuple_val(&[json!("use_relic"), json!(k)]),
        CombatAction::ActivatePower(k) => tuple_val(&[json!("activate_power"), json!(k)]),
        CombatAction::ChooseOption(i) => tuple_val(&[json!("choose_option"), json!(i)]),
        CombatAction::ChoosePlayer(p) => tuple_val(&[json!("choose_player"), json!(p)]),
        CombatAction::ChooseEnemy(t) => tuple_val(&[json!("choose_enemy"), json!(t)]),
        CombatAction::Play(a) => tuple_val(&[
            json!("play"),
            json!({
                "copy": a.copy,
                "target": a.target,
                "x_energy": a.x_energy,
            }),
        ]),
    }
}

fn tuple_val(items: &[Value]) -> Value {
    Value::Array(items.to_vec())
}

fn extract_tuple(val: &Value) -> Result<&[Value], String> {
    val.as_array()
        .map(Vec::as_slice)
        .ok_or_else(|| "expected tuple JSON array".to_owned())
}

fn parse_usize(val: &Value) -> Result<usize, String> {
    val.as_u64()
        .and_then(|n| usize::try_from(n).ok())
        .ok_or_else(|| "expected non-negative integer".to_owned())
}

fn parse_str(val: &Value) -> Result<String, String> {
    val.as_str()
        .map(str::to_owned)
        .ok_or_else(|| "expected JSON string".to_owned())
}

fn parse_str_vec(val: &Value) -> Result<Vec<String>, String> {
    let arr = val
        .as_array()
        .ok_or_else(|| "expected JSON array of strings".to_owned())?;
    arr.iter().map(parse_str).collect()
}

// ---------------------------------------------------------------------------
// Top-level Public Observation APIs
// ---------------------------------------------------------------------------

/// Projects a `Combat` using a pre-normalized `StaticObservationCache`.
pub fn observe_combat_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let legal = combat.legal_actions()?;
    project_combat_with_legal(combat, &legal, cache)
}

pub(crate) fn observe_combat_with_legal(
    combat: &Combat,
    legal: &[CombatAction],
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    project_combat_with_legal(combat, legal, cache)
}

#[cfg(test)]
fn default_cache() -> &'static StaticObservationCache {
    static EMPTY: OnceLock<StaticObservationCache> = OnceLock::new();
    StaticObservationCache::global()
        .unwrap_or_else(|| EMPTY.get_or_init(StaticObservationCache::new))
}

/// Projects a `Run` to public model observation JSON (`Spire.ModelObservation.observe(%Run{})`).
#[cfg(test)]
pub fn observe_run(run: &Run) -> Result<Value, String> {
    if let Some(bg) = &run.catalog {
        let cache = StaticObservationCache::get_or_init_global(bg)?;
        return project_run(run, cache);
    }
    project_run(run, default_cache())
}

/// Projects a `Run` using a pre-normalized `StaticObservationCache`.
pub fn observe_run_with_cache(run: &Run, cache: &StaticObservationCache) -> Result<Value, String> {
    project_run(run, cache)
}

pub(crate) fn source_kind_for(key: &str) -> &'static str {
    source_kind(key)
}

/// Computes the exact `action_source` JSON value for a `CombatActionRef` directly from `combat`
/// without projecting the full combat observation.
pub(crate) fn direct_action_source(
    combat: &Combat,
    reference: &CombatActionRef,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let state = &combat.state;
    match reference {
        CombatActionRef::Reaction(slot) => {
            let hslots = history_slots(&state.card_history);
            Ok(sorted_projected_reactions(state, &hslots)?
                .into_iter()
                .nth(*slot)
                .map(|(_, projected)| projected)
                .unwrap_or(Value::Null))
        }
        CombatActionRef::DieControl { slot, .. } => {
            let entries = die_control_entries(state);
            let Some((_, raw_rule)) = entries.get(*slot) else {
                return Ok(Value::Null);
            };
            let hslots = history_slots(&state.card_history);
            Ok(mechanics_with_history(raw_rule.clone(), Some(&hslots)))
        }
        CombatActionRef::UseRelic(slot) | CombatActionRef::ActivatePower(slot) => {
            let legal = combat.legal_actions()?;
            let entries = activation_entries(combat, &legal, cache)?;
            Ok(entries
                .get(*slot)
                .map(|(_, norm)| norm.clone())
                .unwrap_or(Value::Null))
        }
        CombatActionRef::ChooseOption(choice) => {
            let Some(ch) = &state.pending_choice else {
                return Ok(Value::Null);
            };
            let hslots = history_slots(&state.card_history);
            let spec = mechanics_with_history(runtime_rule_mechanics(&ch.spec)?, Some(&hslots));
            let options = spec.get("options");
            let val = match options {
                Some(Value::Array(arr)) => arr.get(*choice).cloned().unwrap_or(Value::Null),
                Some(Value::Object(map)) => {
                    if let Some(Value::Array(items)) = map.get("items") {
                        items
                            .iter()
                            .find(|item| {
                                item.get("key").and_then(Value::as_u64) == Some(*choice as u64)
                            })
                            .cloned()
                            .unwrap_or(Value::Null)
                    } else {
                        map.get(&choice.to_string()).cloned().unwrap_or(Value::Null)
                    }
                }
                _ => Value::Null,
            };
            Ok(val)
        }
        _ => Ok(Value::Null),
    }
}

// ---------------------------------------------------------------------------
// Action Projection
// ---------------------------------------------------------------------------

fn uses_combat_slot(action: &CombatAction) -> bool {
    matches!(
        action,
        CombatAction::Reaction(_)
            | CombatAction::UseRelic(_)
            | CombatAction::ActivatePower(_)
            | CombatAction::DieControl { .. }
    )
}

struct CombatSlots {
    reactions: HashMap<u64, usize>,
    activations: HashMap<CombatAction, usize>,
    die_controls: HashMap<String, usize>,
}

fn build_combat_slots(
    combat: &Combat,
    actions: &[CombatAction],
    cache: &StaticObservationCache,
) -> Result<(CombatSlots, Vec<(CombatAction, Value)>), String> {
    let activations = activation_entries(combat, actions, cache)?;
    let reaction_order = reaction_ids(&combat.state)?;
    let die_entries = die_control_entries(&combat.state);

    let reactions = reaction_order
        .into_iter()
        .enumerate()
        .map(|(slot, id)| (id, slot))
        .collect();
    let activation_slots = activations
        .iter()
        .enumerate()
        .map(|(slot, (act, _))| (act.clone(), slot))
        .collect();
    let die_controls = die_entries
        .into_iter()
        .enumerate()
        .map(|(slot, (id, _))| (id, slot))
        .collect();

    Ok((
        CombatSlots {
            reactions,
            activations: activation_slots,
            die_controls,
        },
        activations,
    ))
}

fn combat_action_ref(
    action: &CombatAction,
    slots: Option<&CombatSlots>,
) -> Result<CombatActionRef, String> {
    Ok(match action {
        CombatAction::EndTurn => CombatActionRef::EndTurn,
        CombatAction::LockDie => CombatActionRef::LockDie,
        CombatAction::UseMiracle => CombatActionRef::UseMiracle,
        CombatAction::FaceRow(r) => CombatActionRef::FaceRow(*r),
        CombatAction::Reaction(id) => {
            let slot = slots
                .and_then(|s| s.reactions.get(id).copied())
                .ok_or_else(|| format!("missing reaction slot for id {id}"))?;
            CombatActionRef::Reaction(slot)
        }
        CombatAction::UseRelic(_) => {
            let slot = slots
                .and_then(|s| s.activations.get(action).copied())
                .ok_or_else(|| "missing activation slot for use_relic".to_owned())?;
            CombatActionRef::UseRelic(slot)
        }
        CombatAction::ActivatePower(_) => {
            let slot = slots
                .and_then(|s| s.activations.get(action).copied())
                .ok_or_else(|| "missing activation slot for activate_power".to_owned())?;
            CombatActionRef::ActivatePower(slot)
        }
        CombatAction::DieControl { id, choice } => {
            let slot = slots
                .and_then(|s| s.die_controls.get(id).copied())
                .ok_or_else(|| format!("missing die_control slot for {id}"))?;
            CombatActionRef::DieControl {
                slot,
                value: *choice,
            }
        }
        CombatAction::DiscardPotion(i) => CombatActionRef::DiscardPotion(*i),
        CombatAction::SkipPotionOffer(i) => CombatActionRef::SkipPotionOffer(*i),
        CombatAction::ClaimPotionOffer(i) => CombatActionRef::ClaimPotionOffer(*i),
        CombatAction::UsePotion(i) => CombatActionRef::UsePotion(*i),
        CombatAction::Discard(c) => CombatActionRef::Discard(c.clone()),
        CombatAction::ChooseCards(cs) => {
            let mut sorted = cs.clone();
            sorted.sort();
            CombatActionRef::ChooseCards(sorted)
        }
        CombatAction::ChooseScryDiscards(cs) => CombatActionRef::ChooseScryDiscards(cs.clone()),
        CombatAction::ChooseShivOverflow(cs) => CombatActionRef::ChooseShivOverflow(cs.clone()),
        CombatAction::UseShiv(t) => CombatActionRef::UseShiv(t.clone()),
        CombatAction::ChooseOption(i) => CombatActionRef::ChooseOption(*i),
        CombatAction::ChoosePlayer(p) => CombatActionRef::ChoosePlayer(p.clone()),
        CombatAction::ChooseEnemy(t) => CombatActionRef::ChooseEnemy(t.clone()),
        CombatAction::Play(a) => CombatActionRef::Play(a.clone()),
    })
}

/// Cache-accelerated variant of `combat_action_pairs`.
pub fn combat_action_pairs_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<Vec<(CombatActionRef, CombatAction)>, String> {
    let actions = combat.legal_actions()?;
    let slots = if actions.iter().any(uses_combat_slot) {
        Some(build_combat_slots(combat, &actions, cache)?.0)
    } else {
        None
    };

    let mut pairs = Vec::with_capacity(actions.len());
    for act in actions {
        let r = combat_action_ref(&act, slots.as_ref())?;
        pairs.push((r, act));
    }
    pairs.sort_by(|(ra, aa), (rb, ab)| ra.cmp(rb).then_with(|| aa.cmp(ab)));
    Ok(pairs)
}

/// Translates a public `CombatActionRef` from the current frame back to an engine `CombatAction`
/// (`Spire.ModelObservation.engine_action(%Combat{}, ref)`).
/// Cache-accelerated variant of `engine_combat_action`.
pub fn engine_combat_action_with_cache(
    combat: &Combat,
    action_ref: &CombatActionRef,
    cache: &StaticObservationCache,
) -> Result<CombatAction, String> {
    Ok(match action_ref {
        CombatActionRef::EndTurn => CombatAction::EndTurn,
        CombatActionRef::LockDie => CombatAction::LockDie,
        CombatActionRef::UseMiracle => CombatAction::UseMiracle,
        CombatActionRef::FaceRow(r) => CombatAction::FaceRow(*r),
        CombatActionRef::Reaction(slot) => {
            let ids = reaction_ids(&combat.state)?;
            let id = *ids
                .get(*slot)
                .ok_or_else(|| format!("reaction slot {slot} out of bounds"))?;
            CombatAction::Reaction(id)
        }
        CombatActionRef::UseRelic(slot) => {
            let actions = combat.legal_actions()?;
            let entries = activation_entries(combat, &actions, cache)?;
            let (act, _) = entries
                .get(*slot)
                .ok_or_else(|| format!("activation slot {slot} out of bounds"))?;
            if !matches!(act, CombatAction::UseRelic(_)) {
                return Err(format!("activation slot {slot} is not use_relic"));
            }
            act.clone()
        }
        CombatActionRef::ActivatePower(slot) => {
            let actions = combat.legal_actions()?;
            let entries = activation_entries(combat, &actions, cache)?;
            let (act, _) = entries
                .get(*slot)
                .ok_or_else(|| format!("activation slot {slot} out of bounds"))?;
            if !matches!(act, CombatAction::ActivatePower(_)) {
                return Err(format!("activation slot {slot} is not activate_power"));
            }
            act.clone()
        }
        CombatActionRef::DieControl { slot, value } => {
            let entries = die_control_entries(&combat.state);
            let (id, _) = entries
                .get(*slot)
                .ok_or_else(|| format!("die_control slot {slot} out of bounds"))?;
            CombatAction::DieControl {
                id: id.clone(),
                choice: *value,
            }
        }
        CombatActionRef::ChooseCards(copies) => {
            let candidates: Vec<String> = combat
                .state
                .pending_choice
                .as_ref()
                .ok_or_else(|| "choose_cards requires pending_choice".to_owned())?
                .candidates
                .iter()
                .filter_map(|c| match c {
                    ChoiceCandidate::Id(id) => Some(id.clone()),
                    ChoiceCandidate::Index(_) => None,
                })
                .collect();
            CombatAction::ChooseCards(selection_order(&candidates, copies))
        }
        CombatActionRef::DiscardPotion(i) => CombatAction::DiscardPotion(*i),
        CombatActionRef::SkipPotionOffer(i) => CombatAction::SkipPotionOffer(*i),
        CombatActionRef::ClaimPotionOffer(i) => CombatAction::ClaimPotionOffer(*i),
        CombatActionRef::UsePotion(i) => CombatAction::UsePotion(*i),
        CombatActionRef::Discard(c) => CombatAction::Discard(c.clone()),
        CombatActionRef::ChooseScryDiscards(cs) => CombatAction::ChooseScryDiscards(cs.clone()),
        CombatActionRef::ChooseShivOverflow(cs) => CombatAction::ChooseShivOverflow(cs.clone()),
        CombatActionRef::UseShiv(t) => CombatAction::UseShiv(t.clone()),
        CombatActionRef::ChooseOption(i) => CombatAction::ChooseOption(*i),
        CombatActionRef::ChoosePlayer(p) => CombatAction::ChoosePlayer(p.clone()),
        CombatActionRef::ChooseEnemy(t) => CombatAction::ChooseEnemy(t.clone()),
        CombatActionRef::Play(a) => CombatAction::Play(a.clone()),
    })
}

fn selection_order(candidates: &[String], copies: &[String]) -> Vec<String> {
    let indices: HashMap<&str, usize> = candidates
        .iter()
        .enumerate()
        .map(|(i, c)| (c.as_str(), i))
        .collect();
    let fallback = candidates.len();
    let mut out = copies.to_vec();
    out.sort_by_key(|c| indices.get(c.as_str()).copied().unwrap_or(fallback));
    out
}

fn combat_item_action_is_combat(state: &State, action: &RunItemAction) -> bool {
    match action {
        RunItemAction::Shared(
            CombatAction::Reaction(_)
            | CombatAction::ChooseCards(_)
            | CombatAction::ChooseScryDiscards(_)
            | CombatAction::ChooseOption(_)
            | CombatAction::ChooseEnemy(_)
            | CombatAction::ChoosePlayer(_)
            | CombatAction::ChooseShivOverflow(_),
        ) => true,
        RunItemAction::Shared(CombatAction::DieControl { .. }) => {
            state.pending_choice.is_some() || !state.reactions.pending.is_empty()
        }
        _ => false,
    }
}

fn run_item_to_combat_action(action: &RunItemAction) -> Result<CombatAction, String> {
    match action {
        RunItemAction::Shared(ca) => Ok(ca.clone()),
        other => Err(format!("run item action {other:?} is not a combat action")),
    }
}

struct RunSlots {
    combat: Option<CombatSlots>,
    event: HashMap<String, usize>,
    neow: HashMap<String, usize>,
    relics: HashMap<String, usize>,
    item_die_controls: HashMap<String, usize>,
}

fn build_run_slots(run: &Run, cache: &StaticObservationCache) -> Result<RunSlots, String> {
    let combat = match &run.combat {
        Some(c) => {
            let actions = c.legal_actions()?;
            Some(build_combat_slots(c, &actions, cache)?.0)
        }
        None => None,
    };

    let event = match &run.event {
        Some(ev) => {
            let obs = ev.observe(&run.items, run.character)?;
            option_slots(&obs)
        }
        None => HashMap::new(),
    };
    let neow = match &run.opening {
        Some(op) => {
            let obs = op.observe(&run.items, run.character)?;
            option_slots(&obs)
        }
        None => HashMap::new(),
    };
    let relics = run
        .items
        .order
        .iter()
        .enumerate()
        .map(|(i, k)| (k.clone(), i))
        .collect();
    let item_die_controls = die_control_entries(&run.items.state)
        .into_iter()
        .enumerate()
        .map(|(i, (id, _))| (id, i))
        .collect();

    Ok(RunSlots {
        combat,
        event,
        neow,
        relics,
        item_die_controls,
    })
}

fn project_run_item_action_ref(
    action: &RunItemAction,
    slots: &RunSlots,
) -> Result<RunItemActionRef, String> {
    Ok(match action {
        RunItemAction::Shared(CombatAction::DieControl { id, choice }) => {
            let slot = *slots
                .item_die_controls
                .get(id)
                .ok_or_else(|| format!("missing item die_control slot for {id}"))?;
            RunItemActionRef::DieControl {
                slot,
                value: *choice,
            }
        }
        RunItemAction::ChooseRunCards(copies) => {
            let mut sorted = copies.clone();
            sorted.sort();
            RunItemActionRef::ChooseRunCards(sorted)
        }
        other => RunItemActionRef::Item(other.clone()),
    })
}

fn project_run_action_ref(
    run: &Run,
    action: &RunAction,
    slots: &RunSlots,
) -> Result<RunActionRef, String> {
    Ok(match action {
        RunAction::ActivateRelic(key) => {
            let slot = *slots
                .relics
                .get(key)
                .ok_or_else(|| format!("missing relic slot for {key}"))?;
            RunActionRef::ActivateRelic(slot)
        }
        RunAction::Recall => RunActionRef::Recall,
        RunAction::ClaimSapphire => RunActionRef::ClaimSapphire,
        RunAction::Neow(key) => {
            let slot = *slots
                .neow
                .get(key)
                .ok_or_else(|| format!("missing neow option slot for {key}"))?;
            RunActionRef::Neow(slot)
        }
        RunAction::Event(ev) => {
            let slot = *slots
                .event
                .get(&ev.key)
                .ok_or_else(|| format!("missing event option slot for {}", ev.key))?;
            let payment = match &ev.payment {
                None => None,
                Some(EventPayment::Relic(rk)) => {
                    let rslot = *slots
                        .relics
                        .get(rk)
                        .ok_or_else(|| format!("missing relic slot for payment {rk}"))?;
                    Some(EventPaymentRef::Relic(rslot))
                }
                Some(EventPayment::Potion(idx)) => Some(EventPaymentRef::Potion(*idx)),
                Some(EventPayment::Card(copy)) => Some(EventPaymentRef::Card(copy.clone())),
            };
            RunActionRef::Event { slot, payment }
        }
        RunAction::Shop(s) => RunActionRef::Shop(s.clone()),
        RunAction::Item(ia) => RunActionRef::Item(project_run_item_action_ref(ia, slots)?),
        RunAction::Reward(ra) => RunActionRef::Reward(match ra {
            RewardAction::RevealReward(k) => RewardActionRef::RevealReward(*k),
            RewardAction::SkipReward(k) => RewardActionRef::SkipReward(*k),
            RewardAction::ClaimGoldReward => RewardActionRef::ClaimGoldReward,
            RewardAction::ClaimReward(k, RewardClaim::Take) => RewardActionRef::ClaimRewardTake(*k),
            RewardAction::ClaimReward(
                RewardKind::Upgrade,
                RewardClaim::Item(RunItemAction::ChooseRunCards(copies)),
            ) => {
                let mut sorted = copies.clone();
                sorted.sort();
                RewardActionRef::ClaimRewardItem(
                    RewardKind::Upgrade,
                    RunItemActionRef::ChooseRunCards(sorted),
                )
            }
            RewardAction::ClaimReward(k, RewardClaim::Item(ia)) => {
                RewardActionRef::ClaimRewardItem(*k, RunItemActionRef::Item(ia.clone()))
            }
            RewardAction::DiscardForReward(i) => RewardActionRef::DiscardForReward(*i),
            RewardAction::ClaimBonusPotion(i) => RewardActionRef::ClaimBonusPotion(*i),
            RewardAction::SkipBonusPotion(i) => RewardActionRef::SkipBonusPotion(*i),
        }),
        RunAction::EnterRoom(r) => RunActionRef::EnterRoom(r.clone()),
        RunAction::IgnorePath(key, room) => {
            let slot = *slots
                .relics
                .get(key)
                .ok_or_else(|| format!("missing relic slot for ignore_path {key}"))?;
            RunActionRef::IgnorePath(slot, room.clone())
        }
        RunAction::FinishRoom => RunActionRef::FinishRoom,
        RunAction::EndRun => RunActionRef::EndRun,
        RunAction::AdvanceRegion => RunActionRef::AdvanceRegion,
        RunAction::Rest => RunActionRef::Rest,
        RunAction::Smith(c) => RunActionRef::Smith(c.clone()),
        RunAction::BeginCombat => RunActionRef::BeginCombat,
        RunAction::Combat(ca) => {
            RunActionRef::Combat(combat_action_ref(ca, slots.combat.as_ref())?)
        }
        RunAction::OpenCombatItem => RunActionRef::OpenCombatItem,
        RunAction::CombatItem(ia) => {
            let combat = run
                .combat
                .as_ref()
                .ok_or_else(|| "combat_item requires active combat".to_owned())?;
            if combat_item_action_is_combat(&combat.state, ia) {
                let ca = run_item_to_combat_action(ia)?;
                RunActionRef::CombatItemCombat(combat_action_ref(&ca, slots.combat.as_ref())?)
            } else {
                RunActionRef::CombatItemRun(project_run_item_action_ref(ia, slots)?)
            }
        }
        RunAction::ResumeCombatItem => RunActionRef::ResumeCombatItem,
        RunAction::FinishCombat => RunActionRef::FinishCombat,
    })
}

#[derive(Debug, Clone)]
pub(crate) struct StrategicActionPair {
    pub public_ref: RunActionRef,
    pub engine_action: RunAction,
}

/// Projects and deduplicates selected engine actions into sorted public pairs.
pub(crate) fn run_action_pairs_with_cache(
    run: &Run,
    actions: Vec<RunAction>,
    cache: &StaticObservationCache,
) -> Result<Vec<StrategicActionPair>, String> {
    let slots = build_run_slots(run, cache)?;
    let mut pairs = Vec::with_capacity(actions.len());
    for action in actions {
        let reference = project_run_action_ref(run, &action, &slots)?;
        pairs.push(StrategicActionPair {
            public_ref: reference,
            engine_action: action,
        });
    }
    pairs.sort_by_cached_key(|pair| {
        (
            run_action_ref_term(&pair.public_ref),
            run_action_elixir_term(&pair.engine_action),
        )
    });
    pairs.dedup_by(|a, b| a.public_ref == b.public_ref);
    Ok(pairs)
}

// ---------------------------------------------------------------------------
// Internal Slot & Ordering Helpers (Exact Elixir Parity)
// ---------------------------------------------------------------------------

pub(crate) fn history_slots(history: &[CardHistoryEntry]) -> HashMap<i64, usize> {
    history
        .iter()
        .enumerate()
        .map(|(slot, entry)| (entry.id, slot))
        .collect()
}

fn remaining_uses(limit: Option<i64>, uses: &BTreeMap<String, i64>, id: &str) -> Value {
    match limit {
        None => Value::Null,
        Some(max) => {
            let used = uses.get(id).copied().unwrap_or(0);
            literal_q("count", (max - used).max(0))
        }
    }
}

pub(crate) fn project_pending_reaction(
    reaction: &crate::types::PendingReaction,
    slots: &HashMap<i64, usize>,
) -> Result<Value, String> {
    let raw = json!({
        "body": runtime_rule_mechanics(&reaction.body)?,
        "condition": crate::mechanics::condition_mechanics(&reaction.condition),
    });
    Ok(mechanics_with_history(raw, Some(slots)))
}

fn sorted_projected_reactions<'a>(
    state: &'a State,
    hslots: &HashMap<i64, usize>,
) -> Result<Vec<(&'a crate::types::PendingReaction, Value)>, String> {
    let mut keyed = state
        .reactions
        .pending
        .iter()
        .map(|reaction| Ok((reaction, project_pending_reaction(reaction, hslots)?)))
        .collect::<Result<Vec<_>, String>>()?;
    keyed.sort_by(|(ra, va), (rb, vb)| {
        ra.batch
            .cmp(&rb.batch)
            .then_with(|| cmp_elixir_value(va, vb))
            .then_with(|| ra.id.cmp(&rb.id))
    });
    Ok(keyed)
}

fn reaction_ids(state: &State) -> Result<Vec<u64>, String> {
    let hslots = history_slots(&state.card_history);
    Ok(sorted_projected_reactions(state, &hslots)?
        .into_iter()
        .map(|(reaction, _)| reaction.id)
        .collect())
}

fn observed_power_raw(state: &State, owner: &str, key: &str) -> Result<Value, String> {
    let entry = state
        .powers
        .get(owner)
        .and_then(|m| m.get(key))
        .ok_or_else(|| format!("missing power {key} on {owner}"))?;
    let mut map = Map::new();
    map.insert(
        "definition".to_owned(),
        raw_power_mechanics(&entry.definition)?,
    );
    map.insert("stacks".to_owned(), json!(entry.stacks));
    if entry.definition.active.is_some() {
        map.insert(
            "active_uses_remaining".to_owned(),
            json!(ActivePowerOps::remaining(state, owner, key)),
        );
    }
    Ok(Value::Object(map))
}

fn observed_power_normalized(
    state: &State,
    owner: &str,
    key: &str,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let entry = state
        .powers
        .get(owner)
        .and_then(|m| m.get(key))
        .ok_or_else(|| format!("missing power {key} on {owner}"))?;
    let mut map = Map::new();
    map.insert(
        "definition".to_owned(),
        (*cache.power_mechanics(&entry.definition)?).clone(),
    );
    map.insert("stacks".to_owned(), json!(entry.stacks));
    if entry.definition.active.is_some() {
        map.insert(
            "active_uses_remaining".to_owned(),
            json!(ActivePowerOps::remaining(state, owner, key)),
        );
    }
    Ok(Value::Object(map))
}

fn activation_entries(
    combat: &Combat,
    actions: &[CombatAction],
    cache: &StaticObservationCache,
) -> Result<Vec<(CombatAction, Value)>, String> {
    let mut keyed: Vec<(&'static str, Value, String, CombatAction, Value)> = Vec::new();
    for action in actions {
        let (kind, key) = match action {
            CombatAction::UseRelic(k) => ("use_relic", k),
            CombatAction::ActivatePower(k) => ("activate_power", k),
            _ => continue,
        };
        let raw_power = observed_power_raw(&combat.state, &combat.player, key)?;
        let norm_power = observed_power_normalized(&combat.state, &combat.player, key, cache)?;
        keyed.push((kind, raw_power, key.clone(), action.clone(), norm_power));
    }
    keyed.sort_by(|(ka, pa, keya, _, _), (kb, pb, keyb, _, _)| {
        ka.cmp(kb)
            .then_with(|| cmp_elixir_value(pa, pb))
            .then_with(|| keya.cmp(keyb))
    });
    Ok(keyed
        .into_iter()
        .map(|(_, _, _, action, norm)| (action, norm))
        .collect())
}

fn die_control_entries(state: &State) -> Vec<(String, Value)> {
    let mut keyed: Vec<(Value, bool, String)> = state
        .die_controls
        .iter()
        .map(|(id, ctrl)| {
            let mut val = raw_die_control_mechanics(ctrl);
            if let Value::Object(ref mut m) = val {
                m.insert(
                    "uses_remaining".to_owned(),
                    remaining_uses(Some(ctrl.max_uses), &state.die_control_uses, id),
                );
            }
            let is_pending = state.die.pending.as_deref() == Some(id.as_str());
            (val, is_pending, id.clone())
        })
        .collect();
    keyed.sort_by(|(ra, pa, ida), (rb, pb, idb)| {
        cmp_elixir_value(ra, rb)
            .then_with(|| pa.cmp(pb))
            .then_with(|| ida.cmp(idb))
    });
    keyed.into_iter().map(|(rule, _, id)| (id, rule)).collect()
}

fn source_kind(key: &str) -> &'static str {
    if key.starts_with("@relic/") {
        "relic"
    } else if key.starts_with("@potion/") {
        "potion"
    } else {
        "power"
    }
}

fn actor_resource_caps(actor: &Actor) -> Value {
    let is_player = actor.role == ActorRole::Player;
    json!({
        "strength": Status::STRENGTH_CAP,
        "weak": Status::WEAK_CAP,
        "vulnerable": Status::VULNERABLE_CAP,
        "hp": actor.max_hp,
        "block": if is_player { json!(Actor::PLAYER_BLOCK_CAP) } else { Value::Null },
        "energy": Actor::ENERGY_CAP,
        "gold": if is_player { json!(Actor::GOLD_CAP) } else { Value::Null },
        "miracles": if is_player { json!(Actor::MIRACLE_CAP) } else { Value::Null },
        "orbs": if is_player { json!(actor.orb_slots) } else { Value::Null },
    })
}

// ---------------------------------------------------------------------------
// State / Combat / Run Projection
// ---------------------------------------------------------------------------

fn project_state(
    state: &State,
    end_protected: &[String],
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let hslots = history_slots(&state.card_history);
    let die_entries = die_control_entries(state);
    let die_slots: HashMap<&str, usize> = die_entries
        .iter()
        .enumerate()
        .map(|(slot, (id, _))| (id.as_str(), slot))
        .collect();

    let mut visible: BTreeSet<&str> = BTreeSet::new();
    for zones in state.zones.values() {
        for pile in [
            &zones.hand,
            &zones.discard,
            &zones.exhaust,
            &zones.supply,
            &zones.playing,
            &zones.powers,
            &zones.scry,
            &zones.attached,
            &zones.known_top,
            &zones.known_draw,
        ] {
            for copy in pile {
                visible.insert(copy.as_str());
            }
        }
    }

    // Actors + resource caps
    let mut actors = Map::new();
    let mut actor_caps = Map::new();
    for (id, actor) in &state.actors {
        actor_caps.insert(id.clone(), actor_resource_caps(actor));
        let mut aval = serde_json::to_value(actor).map_err(|e| format!("actor serialize: {e}"))?;
        if let Value::Object(ref mut m) = aval {
            let orbs: Vec<Value> = actor.orbs.iter().map(|o| json!(o)).collect();
            let traits: Vec<Value> = actor.enemy_traits.iter().map(|t| json!(t)).collect();
            m.insert("orbs".to_owned(), bag_values(orbs));
            m.insert("enemy_traits".to_owned(), unordered_values(traits));
        }
        actors.insert(id.clone(), aval);
    }

    let resource_caps = json!({
        "actors": Value::Object(actor_caps),
        "shivs_per_player": SHIV_CAPACITY,
        "shared_poison": PoisonOps::CAPACITY,
    });

    // Enemy layout
    let bosses: Vec<Value> = state.enemy_layout.bosses.iter().map(|b| json!(b)).collect();
    let enemy_layout = json!({
        "rows": state.enemy_layout.rows,
        "bosses": unordered_values(bosses),
        "player_rows": state.enemy_layout.player_rows,
    });

    // Summons
    let mut summons = Map::new();
    for (id, entry) in &state.summons {
        summons.insert(id.clone(), json!({ "owner": entry.owner }));
    }

    // Escaped, regrowing, death_arrivals
    let escaped = unordered_values(state.escaped.iter().map(|s| json!(s)).collect());
    let death_arrivals = unordered_values(state.death_arrivals.keys().map(|s| json!(s)).collect());
    let regrowing_ids: Vec<Value> = EnemyRegrowthOps::eligible(state)?
        .into_iter()
        .map(|(id, _)| json!(id))
        .collect();
    let regrowing = unordered_values(regrowing_ids);

    // Zones
    let end_prot_set: BTreeSet<&str> = end_protected.iter().map(String::as_str).collect();
    let mut zones_map = Map::new();
    for (id, piles) in &state.zones {
        let mut hand_items = Map::new();
        for copy in &piles.hand {
            let discount = piles
                .cost_discounts
                .get(copy)
                .map(|amt| literal_q("energy", *amt))
                .unwrap_or_else(|| literal_q("energy", 0));
            hand_items.insert(
                copy.clone(),
                json!({
                    "retained": piles.retained.contains(copy),
                    "retain_granted": piles.retain_grants.contains(copy),
                    "end_protected": end_prot_set.contains(copy.as_str()),
                    "free_cost": piles.free_grants.contains(copy),
                    "cost_discount": discount,
                }),
            );
        }
        zones_map.insert(
            id.clone(),
            json!({
                "draw_count": piles.draw.len(),
                "hand": { "ordering": "unordered", "items": Value::Object(hand_items) },
                "discard_top": piles.discard.last(),
                "discard": unordered_values(piles.discard.iter().map(|c| json!(c)).collect()),
                "exhaust": unordered_values(piles.exhaust.iter().map(|c| json!(c)).collect()),
                "supply": unordered_values(piles.supply.iter().map(|c| json!(c)).collect()),
                "playing": ordered_values(piles.playing.iter().map(|c| json!(c)).collect()),
                "powers": unordered_values(piles.powers.iter().map(|c| json!(c)).collect()),
                "scry": ordered_values(piles.scry.iter().map(|c| json!(c)).collect()),
                "attached": unordered_values(piles.attached.iter().map(|c| json!(c)).collect()),
                "draw_blocked": piles.draw_blocked,
                "known_top": ordered_values(piles.known_top.iter().map(|c| json!(c)).collect()),
                "known_draw": unordered_values(piles.known_draw_tail().map(|c| json!(c)).collect()),
            }),
        );
    }

    // Card copies (only visible copies, rebasing :history -> :history_slot if non-null)
    let mut card_copies = Map::new();
    for (copy, entry) in &state.card_copies {
        if !visible.contains(copy.as_str()) {
            continue;
        }
        let mut m = Map::new();
        m.insert("owner".to_owned(), json!(entry.owner));
        m.insert("source".to_owned(), json!(entry.source));
        if let Some(hid) = entry.history {
            m.insert("history_slot".to_owned(), json!(hslots.get(&hid).copied()));
        }
        card_copies.insert(copy.clone(), Value::Object(m));
    }

    // Card attachments (drop :id, normalize :power via cache)
    let mut card_attachments = Map::new();
    for (card, entry) in &state.card_attachments {
        card_attachments.insert(
            card.clone(),
            json!({
                "owner": entry.owner,
                "target": entry.target,
                "phase": entry.phase,
                "power": *cache.power_mechanics(&entry.power)?,
                "damage": literal_q("damage", entry.damage),
            }),
        );
    }

    // Card history (ordered, drop :id, add :slot, card via cache)
    let history_items: Vec<Value> = state
        .card_history
        .iter()
        .enumerate()
        .map(|(slot, entry)| {
            Ok(json!({
                "slot": slot,
                "owner": entry.owner,
                "source": entry.source,
                "fixed_zero": entry.fixed_zero,
                "x_energy": literal_q("energy", entry.x_energy),
                "card": *cache.card_mechanics(&entry.card)?,
            }))
        })
        .collect::<Result<Vec<_>, String>>()?;
    let card_history = ordered_values(history_items);

    // Powers (bag per owner, add :source_kind, definition via cache)
    let mut powers_map = Map::new();
    for (owner, owner_powers) in &state.powers {
        let mut items = Vec::with_capacity(owner_powers.len());
        for (key, entry) in owner_powers {
            let mut m = Map::new();
            m.insert(
                "definition".to_owned(),
                (*cache.power_mechanics(&entry.definition)?).clone(),
            );
            m.insert("stacks".to_owned(), json!(entry.stacks));
            if entry.definition.active.is_some() {
                m.insert(
                    "active_uses_remaining".to_owned(),
                    json!(ActivePowerOps::remaining(state, owner, key)),
                );
            }
            m.insert("source_kind".to_owned(), json!(source_kind(key)));
            items.push(Value::Object(m));
        }
        powers_map.insert(owner.clone(), bag_values(items));
    }

    // Die & die_controls
    let mut die_ctrl_items = Map::new();
    for (id, raw_rule) in &die_entries {
        let slot = die_slots[id.as_str()];
        let norm = mechanics_with_history(raw_rule.clone(), Some(&hslots));
        die_ctrl_items.insert(slot.to_string(), norm);
    }
    let die_controls = json!({
        "ordering": "unordered",
        "items": Value::Object(die_ctrl_items),
    });
    let die_pending_slot = state
        .die
        .pending
        .as_deref()
        .and_then(|id| die_slots.get(id).copied());
    let die = json!({
        "initial": state.die.initial,
        "face": state.die.face,
        "locked": state.die.locked,
        "pending": die_pending_slot,
    });

    // Reactions
    let reactions = project_reactions(state, &hslots)?;

    // HP loss guards
    let mut hp_loss_guards = Map::new();
    for (owner, entries) in &state.hp_loss_guards {
        let items: Vec<Value> = entries
            .iter()
            .map(|e| {
                json!({
                    "card": e.card,
                    "remaining": literal_q("count", e.remaining),
                })
            })
            .collect();
        hp_loss_guards.insert(owner.clone(), ordered_values(items));
    }

    // Pending choice
    let pending_choice = match &state.pending_choice {
        None => Value::Null,
        Some(ch) => {
            let raw_spec = runtime_rule_mechanics(&ch.spec)?;
            let is_ordered = matches!(
                raw_spec.get("op").and_then(Value::as_str),
                Some("scry" | "choose_option")
            );
            let spec = mechanics_with_history(raw_spec, Some(&hslots));
            let cont: Vec<Value> = ch
                .continuation
                .iter()
                .map(|r| {
                    Ok(mechanics_with_history(
                        runtime_rule_mechanics(r)?,
                        Some(&hslots),
                    ))
                })
                .collect::<Result<Vec<_>, String>>()?;
            let cands: Vec<Value> = ch.candidates.iter().map(|c| json!(c)).collect();
            let candidates = if is_ordered {
                ordered_values(cands)
            } else {
                unordered_values(cands)
            };
            json!({
                "spec": spec,
                "minimum": literal_q("count", ch.minimum as i64),
                "maximum": literal_q("count", ch.maximum as i64),
                "candidates": candidates,
                "continuation": ordered_values(cont),
                "completion": ch.completion.as_ref().map(|c| json!({
                    "owner": c.owner,
                    "copy": c.copy,
                })),
                "ethereal": ch.ethereal,
            })
        }
    };

    // Play stack & reaction continuations
    let play_stack = ordered_values(
        state
            .play_stack
            .iter()
            .map(|e| serde_json::to_value(e).map_err(|err| format!("play_stack: {err}")))
            .collect::<Result<Vec<_>, String>>()?,
    );
    let reaction_continuations = ordered_values(
        state
            .reaction_continuations
            .iter()
            .map(|c| {
                Ok(mechanics_with_history(
                    runtime_rule_mechanics(&c.body)?,
                    Some(&hslots),
                ))
            })
            .collect::<Result<Vec<_>, String>>()?,
    );

    // Enemy intents on state
    let mut enemy_intents = Map::new();
    for (id, rule) in &state.enemy_intents {
        enemy_intents.insert(
            id.clone(),
            mechanics_with_history(runtime_rule_mechanics(rule)?, Some(&hslots)),
        );
    }

    // Stances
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

    // Potions & potion offers (via cache)
    let mut potions = Map::new();
    for (owner, inv) in &state.potions {
        let items: Vec<Value> = inv
            .items
            .iter()
            .map(|p| Ok((*cache.potion_mechanics(p)?).clone()))
            .collect::<Result<Vec<_>, String>>()?;
        potions.insert(
            owner.clone(),
            json!({
                "limit": literal_q("count", inv.limit as i64),
                "items": ordered_values(items),
            }),
        );
    }
    let mut potion_offers = Map::new();
    for (owner, offers) in &state.potion_offers {
        let items: Vec<Value> = offers
            .iter()
            .map(|p| Ok((*cache.potion_mechanics(p)?).clone()))
            .collect::<Result<Vec<_>, String>>()?;
        potion_offers.insert(owner.clone(), ordered_values(items));
    }

    // Turn & combat stats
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
        Some(req) => mechanics(run_item_handoff_mechanics(req)),
    };

    let mut out = Map::new();
    out.insert("resource_caps".to_owned(), resource_caps);
    out.insert("actors".to_owned(), Value::Object(actors));
    out.insert("enemy_layout".to_owned(), enemy_layout);
    out.insert("escaped".to_owned(), escaped);
    out.insert("summons".to_owned(), Value::Object(summons));
    out.insert("death_arrivals".to_owned(), death_arrivals);
    out.insert("regrowing".to_owned(), regrowing);
    out.insert("card_copies".to_owned(), Value::Object(card_copies));
    out.insert("card_history".to_owned(), card_history);
    out.insert("play_stack".to_owned(), play_stack);
    out.insert(
        "card_attachments".to_owned(),
        Value::Object(card_attachments),
    );
    out.insert("hp_loss_guards".to_owned(), Value::Object(hp_loss_guards));
    out.insert("enemy_intents".to_owned(), Value::Object(enemy_intents));
    out.insert("stances".to_owned(), Value::Object(stances));
    out.insert("shivs".to_owned(), json!(state.shivs));
    out.insert("orb_rules".to_owned(), observe_orb_rules(state));
    out.insert("miracle_rules".to_owned(), miracle_rules());
    out.insert("poison".to_owned(), json!(state.poison));
    out.insert("poison_rules".to_owned(), poison_rules());
    out.insert("zones".to_owned(), Value::Object(zones_map));
    out.insert("reactions".to_owned(), reactions);
    out.insert("die".to_owned(), die);
    out.insert("die_controls".to_owned(), die_controls);
    out.insert("powers".to_owned(), Value::Object(powers_map));
    out.insert("potions".to_owned(), Value::Object(potions));
    out.insert("run_item_request".to_owned(), run_item_request);
    out.insert(
        "potion_deck_count".to_owned(),
        Value::from(state.potion_deck.as_ref().map_or(0, |d| d.len())),
    );
    out.insert("potion_offers".to_owned(), Value::Object(potion_offers));
    out.insert("pending_choice".to_owned(), pending_choice);
    out.insert("reaction_continuations".to_owned(), reaction_continuations);
    out.insert("turn_stats".to_owned(), Value::Object(turn_stats));
    out.insert("combat_stats".to_owned(), Value::Object(combat_stats));
    Ok(Value::Object(out))
}

fn project_reactions(state: &State, hslots: &HashMap<i64, usize>) -> Result<Value, String> {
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

    let mut hidden_ids = BTreeSet::new();
    for (id, trigger) in &state.reactions.triggers {
        if trigger.card.as_ref().is_some_and(
            |c| matches!(c, CardRef::Copy(copy) if hidden_cards.contains(copy.as_str())),
        ) {
            hidden_ids.insert(id.as_str());
        }
    }

    let mut triggers = Vec::new();
    for (id, trigger) in &state.reactions.triggers {
        if hidden_ids.contains(id.as_str()) {
            continue;
        }
        let rule = mechanics_with_history(raw_trigger_mechanics(trigger)?, Some(hslots));
        triggers.push(json!({
            "rule": rule,
            "one_shot": state.reactions.one_shots.contains(id),
            "turn_uses_remaining": remaining_uses(trigger.max_per_turn, &state.reactions.turn_uses, id),
            "combat_uses_remaining": remaining_uses(trigger.max_per_combat, &state.reactions.combat_uses, id),
        }));
    }

    let sorted = sorted_projected_reactions(state, hslots)?;
    let mut projected_by_id: HashMap<u64, (usize, Value)> = sorted
        .into_iter()
        .enumerate()
        .map(|(slot, (reaction, projected))| (reaction.id, (slot, projected)))
        .collect();

    let mut batches = Vec::new();
    let pending = &state.reactions.pending;
    let mut idx = 0;
    while idx < pending.len() {
        let batch_id = pending[idx].batch;
        let start = idx;
        while idx < pending.len() && pending[idx].batch == batch_id {
            idx += 1;
        }
        let mut batch_items = Vec::with_capacity(idx - start);
        for reaction in &pending[start..idx] {
            let (slot, mut projected) = projected_by_id
                .remove(&reaction.id)
                .expect("pending reaction was projected");
            if let Value::Object(ref mut fields) = projected {
                fields.insert("slot".to_owned(), json!(slot));
            }
            batch_items.push(projected);
        }
        batches.push(unordered_values(batch_items));
    }

    Ok(json!({
        "triggers": bag_values(triggers),
        "pending": ordered_values(batches),
    }))
}

fn project_combat(combat: &Combat, cache: &StaticObservationCache) -> Result<Value, String> {
    let legal = combat.legal_actions()?;
    project_combat_with_legal(combat, &legal, cache)
}

fn project_combat_with_legal(
    combat: &Combat,
    legal: &[CombatAction],
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let (slots, activations) = build_combat_slots(combat, &legal, cache)?;

    let mut activation_sources = Map::new();
    for (act, norm_power) in activations {
        let r = combat_action_ref(&act, Some(&slots))?;
        activation_sources.insert(canonical_json(&r.to_value()), norm_power);
    }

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
    // Deduplicate per-call normalization for custom/synthetic cards not in StaticObservationCache.
    let mut local_card_cache: HashMap<&str, Arc<Value>> = HashMap::new();
    for copy in visible {
        let card = combat.catalog.card_in_state(&combat.state, copy)?;
        let val = if let Some(cached) = local_card_cache.get(card.key.as_str()) {
            // Only reuse local_card_cache if it's from the immutable catalog (not a modified local copy).
            if combat.catalog.definitions.get(&card.key) == Some(card) {
                Arc::clone(cached)
            } else {
                cache.card_mechanics(card)?
            }
        } else {
            let v = cache.card_mechanics(card)?;
            if combat.catalog.definitions.get(&card.key) == Some(card) {
                local_card_cache.insert(card.key.as_str(), Arc::clone(&v));
            }
            v
        };
        cards.insert(copy.clone(), (*val).clone());
    }

    let mut enemy_rules = Map::new();
    for (id, pattern) in &combat.enemy_rules {
        enemy_rules.insert(
            id.clone(),
            (*cache.enemy_pattern_mechanics(pattern)?).clone(),
        );
    }

    let mut enemy_tracks = Map::new();
    let mut enemy_intents = Map::new();
    let host = m2b_host();
    for (id, track) in &combat.enemy_tracks {
        enemy_tracks.insert(
            id.clone(),
            serde_json::to_value(track).map_err(|e| format!("track serialize: {e}"))?,
        );
        let intent_val = match track.selection {
            None => Value::Null,
            Some(sel) => {
                let pattern = &combat.enemy_rules[id];
                let mv = EnemyPatternOps::move_for(pattern, track)?;
                let status = EnemyMoveOps::idle_status(
                    mv,
                    &combat.state,
                    &EnemyIntentOps::bindings(id, &combat.player),
                    &host,
                )?;
                let mut val =
                    (*cache.enemy_move_mechanics(pattern, sel.kind, sel.index, mv)?).clone();
                if let Value::Object(ref mut m) = val {
                    m.insert("idle_status".to_owned(), json!(status));
                }
                val
            }
        };
        enemy_intents.insert(id.clone(), intent_val);
    }

    let ethereal_reactions: Vec<Value> = combat
        .ethereal_reactions
        .iter()
        .map(|id| {
            slots
                .reactions
                .get(id)
                .map(|s| json!(s))
                .ok_or_else(|| format!("missing ethereal reaction slot for {id}"))
        })
        .collect::<Result<Vec<_>, String>>()?;

    let legal_refs: Vec<Value> = legal
        .iter()
        .map(|a| Ok(combat_action_ref(a, Some(&slots))?.to_value()))
        .collect::<Result<Vec<_>, String>>()?;

    let projected_state = project_state(&combat.state, &combat.end_protected, cache)?;

    let mut out = Map::new();
    out.insert("state".to_owned(), projected_state);
    out.insert("phase".to_owned(), json!(combat.phase));
    out.insert("turn".to_owned(), Value::from(combat.turn));
    out.insert("player".to_owned(), Value::String(combat.player.clone()));
    out.insert(
        "encounter_reward".to_owned(),
        match &combat.encounter_reward {
            Some(r) => raw_encounter_reward_mechanics(r),
            None => Value::Null,
        },
    );
    out.insert(
        "enemy_order".to_owned(),
        ordered_values(
            combat
                .enemy_order
                .iter()
                .map(|e| Value::String(e.clone()))
                .collect(),
        ),
    );
    out.insert("cards".to_owned(), Value::Object(cards));
    out.insert("enemy_rules".to_owned(), Value::Object(enemy_rules));
    out.insert("enemy_tracks".to_owned(), Value::Object(enemy_tracks));
    out.insert(
        "pending_intents".to_owned(),
        ordered_values(
            combat
                .pending_intents
                .iter()
                .map(|e| Value::String(e.clone()))
                .collect(),
        ),
    );
    out.insert(
        "ethereal_reactions".to_owned(),
        unordered_values(ethereal_reactions),
    );
    out.insert(
        "wrath_end_pending".to_owned(),
        Value::Bool(combat.wrath_end_pending),
    );
    out.insert("enemy_intents".to_owned(), Value::Object(enemy_intents));
    out.insert(
        "remaining_enemies".to_owned(),
        ordered_values(
            combat
                .remaining_enemies
                .iter()
                .map(|e| Value::String(e.clone()))
                .collect(),
        ),
    );
    out.insert(
        "acting_enemy".to_owned(),
        match &combat.acting_enemy {
            Some(e) => Value::String(e.clone()),
            None => Value::Null,
        },
    );
    out.insert("legal_actions".to_owned(), unordered_values(legal_refs));
    out.insert(
        "activation_sources".to_owned(),
        Value::Object(activation_sources),
    );
    out.insert("combat_rules".to_owned(), combat_rules());
    Ok(Value::Object(out))
}

fn project_run(run: &Run, cache: &StaticObservationCache) -> Result<Value, String> {
    let raw = run.observe_for_model()?;
    let mut obj = match raw {
        Value::Object(m) => m,
        _ => return Err("Run::observe_for_model did not return an object".to_owned()),
    };

    let slots = build_run_slots(run, cache)?;
    let bg = run.catalog.as_deref();

    // Project :items
    if let Some(Value::Object(items_obj)) = obj.get_mut("items") {
        items_obj.insert(
            "state".to_owned(),
            project_state(&run.items.state, &[], cache)?,
        );
        wrap_field(items_obj, "deck", unordered_from_val);
        if let Some(bottled) = items_obj.remove("bottled") {
            let proj = match bottled {
                Value::Object(assoc) => {
                    let entries: Vec<Value> = assoc
                        .into_iter()
                        .map(|(key, copy)| {
                            Ok(json!({
                                "relic": resolve_relic_mechanics(&key, &run.items.relics, bg, cache)?,
                                "copy": copy,
                            }))
                        })
                        .collect::<Result<Vec<_>, String>>()?;
                    bag_values(entries)
                }
                other => unordered_from_val(other),
            };
            items_obj.insert("bottled".to_owned(), proj);
        }
        wrap_field(items_obj, "relics", ordered_from_val);
        if let Some(Value::Object(enc_rew)) = items_obj.get_mut("encounter_rewards") {
            wrap_field(enc_rew, "unrevealed", unordered_from_val);
        }
        if let Some(pending) = items_obj.remove("pending") {
            items_obj.insert("pending".to_owned(), project_offer(pending));
        }
        let item_legal_actions: Vec<Value> = run
            .items
            .legal_actions()?
            .iter()
            .map(|a| Ok(project_run_item_action_ref(a, &slots)?.to_value()))
            .collect::<Result<Vec<_>, String>>()?;
        items_obj.insert(
            "legal_actions".to_owned(),
            unordered_values(item_legal_actions),
        );
    }

    // Project :combat
    let projected_combat = match &run.combat {
        Some(c) => project_combat(c, cache)?,
        None => Value::Null,
    };
    obj.insert("combat".to_owned(), projected_combat);

    // Project :map
    if let Some(Value::Object(map_obj)) = obj.get_mut("map") {
        wrap_field(map_obj, "rooms", unordered_from_val);
        wrap_field(map_obj, "paths", unordered_from_val);
    }

    // Project :boss
    if let Some(boss) = obj.remove("boss") {
        let proj = match boss {
            Value::Null => Value::Null,
            Value::Object(mut bm) => {
                bm.remove("key");
                wrap_field(&mut bm, "members", ordered_from_val);
                Value::Object(bm)
            }
            other => other,
        };
        obj.insert("boss".to_owned(), proj);
    }

    // Project :event & :opening
    for field in ["event", "opening"] {
        if let Some(ev) = obj.remove(field) {
            let proj = project_event(ev, &run.items.relics, bg, cache)?;
            obj.insert(field.to_owned(), proj);
        }
    }

    // Project :shop
    if let Some(shop) = obj.remove("shop") {
        let proj = match shop {
            Value::Null => Value::Null,
            Value::Object(mut sm) => {
                wrap_field(&mut sm, "stock", ordered_from_val);
                Value::Object(sm)
            }
            other => other,
        };
        obj.insert("shop".to_owned(), proj);
    }

    // Project :rewards
    if let Some(Value::Object(rew_obj)) = obj.get_mut("rewards") {
        wrap_field(rew_obj, "unrevealed", unordered_from_val);
        wrap_field(rew_obj, "bonus_potions", ordered_from_val);
        if let Some(Value::Object(revealed)) = rew_obj.remove("revealed") {
            let mut next_rev = Map::new();
            for (k, v) in revealed {
                next_rev.insert(k, project_offer(v));
            }
            rew_obj.insert("revealed".to_owned(), Value::Object(next_rev));
        }
    }

    // Project :act_keys
    wrap_field(&mut obj, "act_keys", unordered_from_val);

    // Project :legal_actions
    let run_legal: Vec<Value> = run
        .legal_actions()?
        .iter()
        .map(|a| Ok(project_run_action_ref(run, a, &slots)?.to_value()))
        .collect::<Result<Vec<_>, String>>()?;
    obj.insert("legal_actions".to_owned(), unordered_values(run_legal));

    // Normalize remaining raw mechanics (items.relics, items.cards, shop, rewards, boss, events).
    // Skip re-traversing already-projected combat and items.state!
    let combat_done = obj.remove("combat");
    let items_state_done = obj
        .get_mut("items")
        .and_then(Value::as_object_mut)
        .and_then(|m| m.remove("state"));

    let mut normalized = match mechanics(Value::Object(obj)) {
        Value::Object(m) => m,
        _ => unreachable!(),
    };

    if let Some(c) = combat_done {
        normalized.insert("combat".to_owned(), c);
    }
    if let Some(st) = items_state_done {
        if let Some(Value::Object(items_obj)) = normalized.get_mut("items") {
            items_obj.insert("state".to_owned(), st);
        }
    }

    Ok(Value::Object(normalized))
}

fn option_slots(event_obs: &Value) -> HashMap<String, usize> {
    let mut map = HashMap::new();
    if let Some(opts) = event_obs.get("options").and_then(Value::as_array) {
        for (idx, opt) in opts.iter().enumerate() {
            if let Some(key) = opt.get("key").and_then(Value::as_str) {
                map.insert(key.to_owned(), idx);
            }
        }
    }
    map
}

fn project_offer(offer: Value) -> Value {
    let Value::Object(mut m) = offer else {
        return offer;
    };
    for key in ["minimum", "maximum", "packs", "size"] {
        if let Some(v) = m.get(key).cloned() {
            if let Some(n) = v.as_i64() {
                m.insert(key.to_owned(), literal_q("count", n));
            }
        }
    }
    for key in ["cards", "sources"] {
        if m.contains_key(key) {
            wrap_field(&mut m, key, ordered_from_val);
        }
    }
    for key in ["candidates", "targets", "decks"] {
        if m.contains_key(key) {
            wrap_field(&mut m, key, unordered_from_val);
        }
    }
    Value::Object(m)
}

fn project_event(
    event: Value,
    owned_relics: &BTreeMap<String, OwnedRelic>,
    bg: Option<&BoardGameCatalog>,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let Value::Object(mut m) = event else {
        return Ok(event);
    };

    let mut stages: Vec<String> = Vec::new();
    if let Some(s) = m.get("stage").and_then(Value::as_str) {
        stages.push(s.to_owned());
    }
    if let Some(opts) = m.get("options").and_then(Value::as_array) {
        for opt in opts {
            if let Some(ns) = opt.get("next_stage").and_then(Value::as_str) {
                if !stages.iter().any(|s| s == ns) {
                    stages.push(ns.to_owned());
                }
            }
        }
    }
    let stage_slots: HashMap<String, usize> = stages
        .into_iter()
        .enumerate()
        .map(|(i, s)| (s, i))
        .collect();

    m.remove("key");
    let stage_slot = m
        .get("stage")
        .and_then(Value::as_str)
        .and_then(|s| stage_slots.get(s).copied());
    m.insert("stage".to_owned(), json!(stage_slot));

    let rev_relic = match m.remove("revealed_relic") {
        Some(Value::String(key)) => resolve_relic_mechanics(&key, owned_relics, bg, cache)?,
        Some(Value::Null) | None => Value::Null,
        Some(other) => other,
    };
    m.insert("revealed_relic".to_owned(), rev_relic);

    wrap_field(&mut m, "revealed_cards", ordered_from_val);

    let mut opt_map = Map::new();
    if let Some(Value::Array(opts)) = m.remove("options") {
        for (slot, opt) in opts.into_iter().enumerate() {
            let proj_opt = project_event_option(opt, &stage_slots, owned_relics, bg, cache)?;
            opt_map.insert(slot.to_string(), proj_opt);
        }
    }
    m.insert(
        "options".to_owned(),
        json!({ "ordering": "unordered", "items": Value::Object(opt_map) }),
    );

    Ok(Value::Object(m))
}

fn project_event_option(
    option: Value,
    stage_slots: &HashMap<String, usize>,
    owned_relics: &BTreeMap<String, OwnedRelic>,
    bg: Option<&BoardGameCatalog>,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    let Value::Object(mut m) = option else {
        return Ok(option);
    };
    m.remove("key");

    let stage_slot = m
        .get("stage")
        .and_then(Value::as_str)
        .and_then(|s| stage_slots.get(s).copied())
        .ok_or_else(|| "event option missing stage in stage_slots".to_owned())?;
    m.insert("stage".to_owned(), json!(stage_slot));

    let next_slot = m
        .get("next_stage")
        .and_then(Value::as_str)
        .and_then(|s| stage_slots.get(s).copied());
    m.insert("next_stage".to_owned(), json!(next_slot));

    if let Some(Value::Object(reqs)) = m.get_mut("requirements") {
        wrap_field(reqs, "die_faces", unordered_from_val);
    }

    let mut effects = Vec::new();
    if let Some(Value::Array(raw_effects)) = m.remove("effects") {
        for rule in raw_effects {
            if let Value::Object(mut rm) = rule {
                let relic_val = match rm.remove("relic") {
                    Some(Value::String(key)) => {
                        resolve_relic_mechanics(&key, owned_relics, bg, cache)?
                    }
                    Some(Value::Null) | None => Value::Null,
                    Some(other) => other,
                };
                rm.insert("relic".to_owned(), relic_val);
                wrap_field(&mut rm, "rarities", unordered_from_val);
                effects.push(Value::Object(rm));
            } else {
                effects.push(rule);
            }
        }
    }
    m.insert("effects".to_owned(), ordered_values(effects));

    Ok(Value::Object(m))
}

fn resolve_relic_mechanics(
    key: &str,
    owned_relics: &BTreeMap<String, OwnedRelic>,
    bg: Option<&BoardGameCatalog>,
    cache: &StaticObservationCache,
) -> Result<Value, String> {
    if let Some(owned) = owned_relics.get(key) {
        return Ok((*cache.relic_mechanics(&owned.relic)?).clone());
    }
    if let Some(cached) = cache.relic_by_key(key) {
        return Ok((*cached).clone());
    }
    if let Some(relic) = bg.and_then(|c| c.relic(key)) {
        return Ok((*cache.relic_mechanics(relic)?).clone());
    }
    Ok(json!({ "op": "unresolved_relic" }))
}

// ---------------------------------------------------------------------------
// Static Rule Blocks (Combat / Orb / Miracle / Poison Rules)
// ---------------------------------------------------------------------------

pub(crate) fn combat_rules_value() -> Value {
    combat_rules()
}

pub(crate) fn orb_effect_value(orb: OrbType) -> Value {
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
            "amount": {
                "op": "add",
                "unit": "damage",
                "left": literal_q("damage", 3),
                "right": {
                    "op": "as",
                    "unit": "damage",
                    "input": {
                        "op": "resource",
                        "unit": "count",
                        "actor": {"binding": "self"},
                        "resource": "power_count",
                    },
                },
            },
        }),
        OrbType::Frost => json!({
            "op": "gain_block",
            "target": {"binding": "self"},
            "amount": literal_q("block", 1),
        }),
        OrbType::Lightning => json!({
            "op": "damage",
            "target": {"binding": "chosen_enemy"},
            "source": {"binding": "self"},
            "amount": literal_q("damage", 2),
        }),
    };
    json!({
        "end_turn": passive,
        "evoke": evoke,
    })
}

fn combat_rules() -> Value {
    json!({
        "hits": {
            "additive_bonuses_before_status": true,
            "weak_penalty": literal_q("damage", 1),
            "vulnerable_multiplier": literal_q("count", 2),
            "together": "cancel",
            "token_consumption": "once_per_hit_group",
            "zero_hit_declaration_consumes_tokens": true,
        },
        "block_reset": {
            "player": "start_turn",
            "enemy": "enemy_reset",
        },
        "trigger_usage": "on_queue",
        "trigger_window_stats": "before_evaluation",
    })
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
                "amount": {
                    "op": "add",
                    "unit": "damage",
                    "left": literal_q("damage", 3),
                    "right": {
                        "op": "as",
                        "unit": "damage",
                        "input": {
                            "op": "resource",
                            "unit": "count",
                            "actor": {"binding": "self"},
                            "resource": "power_count",
                        },
                    },
                },
            }),
            OrbType::Frost => json!({
                "op": "gain_block",
                "target": {"binding": "self"},
                "amount": literal_q("block", 1),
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

fn miracle_rules() -> Value {
    json!({
        "capacity": literal_q("count", Actor::MIRACLE_CAP),
        "use": {
            "tokens_spent": literal_q("count", 1),
            "energy_gained": literal_q("energy", 1),
        },
        "ordinary_energy_cap": literal_q("energy", Actor::ENERGY_CAP),
        "direct_card_payment": "energy_first_then_miracles",
        "token_lifetime": "combat",
    })
}

fn poison_rules() -> Value {
    json!({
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
            "targets": "all_poisoned_enemies",
        },
    })
}

// ---------------------------------------------------------------------------
// `ModelObservation.mechanics/1` & `mechanics_with_history/2`
// ---------------------------------------------------------------------------

/// Normalizes rule parameters for models matching `Spire.ModelObservation.mechanics/1`.
pub fn mechanics(value: Value) -> Value {
    mechanics_with_history(value, None)
}

fn mechanics_with_history(value: Value, slots: Option<&HashMap<i64, usize>>) -> Value {
    match value {
        Value::Object(mut m) => {
            if slots.is_some()
                && m.get("op").and_then(Value::as_str) == Some("play_history_card_copy")
            {
                if let Some(raw_hid) = m.remove("history_id") {
                    let slot = raw_hid
                        .as_i64()
                        .and_then(|hid| slots.and_then(|slots| slots.get(&hid).copied()));
                    m.insert("history_slot".to_owned(), json!(slot));
                }
            }

            // 1. Unordered set: %{ordering: :unordered, items: [...]}
            if m.get("ordering").and_then(Value::as_str) == Some("unordered")
                && m.get("items").is_some_and(Value::is_array)
            {
                let items = match m.remove("items") {
                    Some(Value::Array(arr)) => arr
                        .into_iter()
                        .map(|value| mechanics_with_history(value, slots))
                        .collect(),
                    _ => Vec::new(),
                };
                return unordered_values(items);
            }

            // 2. Bag: %{ordering: :unordered, multiplicities: [...]}
            if m.get("ordering").and_then(Value::as_str) == Some("unordered")
                && m.get("multiplicities").is_some_and(Value::is_array)
            {
                let entries = match m.remove("multiplicities") {
                    Some(Value::Array(arr)) => arr,
                    _ => Vec::new(),
                };
                let mut counts: BTreeMap<String, (Value, usize)> = BTreeMap::new();
                for entry in entries {
                    if let Value::Object(mut em) = entry {
                        let key =
                            mechanics_with_history(em.remove("key").unwrap_or(Value::Null), slots);
                        let count = em.get("count").and_then(Value::as_u64).unwrap_or(1) as usize;
                        let canon = canonical_json(&key);
                        counts
                            .entry(canon)
                            .and_modify(|(_, c)| *c += count)
                            .or_insert((key, count));
                    }
                }
                let mult: Vec<Value> = counts
                    .into_values()
                    .map(|(k, c)| json!({ "key": k, "count": c }))
                    .collect();
                return json!({
                    "ordering": "unordered",
                    "multiplicities": mult,
                });
            }

            // 3. Trigger: %{event: _, max_per_turn: _, max_per_combat: _}
            if m.contains_key("event")
                && m.contains_key("max_per_turn")
                && m.contains_key("max_per_combat")
            {
                wrap_int_literal(&mut m, "max_per_turn", "count");
                wrap_int_literal(&mut m, "max_per_combat", "count");
                return normalize_map_values(m, slots);
            }

            // 4. DieControl: %{mode: _, delta: _, max_uses: _, condition: _}
            if m.contains_key("mode")
                && m.contains_key("delta")
                && m.contains_key("max_uses")
                && m.contains_key("condition")
            {
                wrap_int_literal(&mut m, "delta", "die_step");
                wrap_int_literal(&mut m, "max_uses", "count");
                return normalize_map_values(m, slots);
            }

            // 5. Card: %{intrinsic: triggers, on_scry_discard: scry, on_draw: draw, tags: tags}
            if m.get("intrinsic").is_some_and(Value::is_array)
                && m.contains_key("on_scry_discard")
                && m.contains_key("on_draw")
                && m.contains_key("tags")
            {
                let triggers = match m.remove("intrinsic") {
                    Some(Value::Array(arr)) => arr,
                    _ => Vec::new(),
                };
                let scry = m.remove("on_scry_discard").unwrap_or(Value::Null);
                let draw = m.remove("on_draw").unwrap_or(Value::Null);
                let tags = m.remove("tags").unwrap_or(Value::Array(Vec::new()));

                let mut combined = Vec::with_capacity(triggers.len() + 2);
                for t in triggers {
                    if let Value::Object(mut tm) = t {
                        tm.insert("timing".to_owned(), json!("queued"));
                        combined.push(Value::Object(tm));
                    } else {
                        combined.push(t);
                    }
                }
                if !scry.is_null() {
                    combined.push(json!({
                        "event": "scry_discard",
                        "timing": "inline",
                        "body": scry,
                    }));
                }
                if !draw.is_null() {
                    combined.push(json!({
                        "event": "card_drawn",
                        "timing": "inline",
                        "body": draw,
                    }));
                }
                m.insert("intrinsic".to_owned(), bag_values(combined));
                m.insert("tags".to_owned(), unordered_from_val(tags));
                return normalize_map_values(m, slots);
            }

            let op = m.get("op").and_then(Value::as_str).map(str::to_owned);

            // 6. card_play_budget
            if op.as_deref() == Some("card_play_budget")
                && m.get("exempt_tags").is_some_and(Value::is_array)
            {
                wrap_field(&mut m, "exempt_tags", unordered_from_val);
                m.insert("persists_at_zero".to_owned(), json!(true));
                return normalize_map_values(m, slots);
            }

            // 7. gt(played_card(retained_last_turn), literal(0)) -> played_card_retained
            if op.as_deref() == Some("gt") {
                if let Some(Value::Array(args)) = m.get("arguments") {
                    if args.len() == 2
                        && args[0].get("op").and_then(Value::as_str) == Some("played_card")
                        && args[0].get("resource").and_then(Value::as_str)
                            == Some("retained_last_turn")
                        && args[1].get("op").and_then(Value::as_str) == Some("literal")
                        && args[1].get("value").and_then(Value::as_i64) == Some(0)
                    {
                        return json!({ "op": "played_card_retained" });
                    }
                }
            }

            // 8. scale(as(inner)) -> as(scale(inner))
            if op.as_deref() == Some("scale")
                && m.contains_key("unit")
                && m.get("input")
                    .and_then(|v| v.get("op"))
                    .and_then(Value::as_str)
                    == Some("as")
            {
                let unit = m.get("unit").cloned().unwrap_or(Value::Null);
                if let Some(Value::Object(mut as_obj)) = m.remove("input") {
                    let inner_input = as_obj.remove("input").unwrap_or(Value::Null);
                    let inner_unit = inner_input.get("unit").cloned().unwrap_or(Value::Null);
                    m.insert("unit".to_owned(), inner_unit);
                    m.insert("input".to_owned(), inner_input);
                    return json!({
                        "op": "as",
                        "unit": unit,
                        "input": mechanics_with_history(Value::Object(m), slots),
                    });
                }
            }

            // 9. choose_cards with maximum == literal(1) -> timing: "sequential"
            if op.as_deref() == Some("choose_cards")
                && m.get("maximum")
                    .and_then(|v| v.get("op"))
                    .and_then(Value::as_str)
                    == Some("literal")
                && m.get("maximum")
                    .and_then(|v| v.get("value"))
                    .and_then(Value::as_i64)
                    == Some(1)
            {
                m.insert("timing".to_owned(), json!("sequential"));
                return normalize_map_values(m, slots);
            }

            // 10. subtract with integer floor
            if op.as_deref() == Some("subtract") && m.get("floor").is_some_and(Value::is_i64) {
                let unit = m
                    .get("unit")
                    .and_then(Value::as_str)
                    .unwrap_or("count")
                    .to_owned();
                wrap_int_literal(&mut m, "floor", &unit);
                return normalize_map_values(m, slots);
            }

            // 11. scale with integer factor
            if op.as_deref() == Some("scale") && m.get("factor").is_some_and(Value::is_i64) {
                wrap_int_literal(&mut m, "factor", "count");
                return normalize_map_values(m, slots);
            }

            // 12. EnemyMove: %{faces: [...], intent: _, branches: _} without face_probability
            if m.get("faces").is_some_and(Value::is_array)
                && m.contains_key("intent")
                && m.contains_key("branches")
                && !m.contains_key("face_probability")
            {
                let faces: Vec<i64> = m
                    .get("faces")
                    .and_then(Value::as_array)
                    .map(|arr| arr.iter().filter_map(Value::as_i64).collect())
                    .unwrap_or_default();
                let mask: Vec<Value> = (1..=6).map(|f| json!(faces.contains(&f))).collect();
                let favorable = faces.len();
                m.insert("faces".to_owned(), Value::Array(mask));
                m.insert(
                    "face_probability".to_owned(),
                    json!({ "favorable": favorable, "total": 6 }),
                );
                wrap_field(&mut m, "branches", ordered_from_val);
                return normalize_map_values(m, slots);
            }

            // 13. sequence
            if op.as_deref() == Some("sequence") && m.get("effects").is_some_and(Value::is_array) {
                wrap_field(&mut m, "effects", ordered_from_val);
                return normalize_map_values(m, slots);
            }

            // 14. Relic run_hooks
            if m.get("run_hooks").is_some_and(Value::is_array) {
                let hooks = match m.remove("run_hooks") {
                    Some(Value::Array(arr)) => arr
                        .into_iter()
                        .map(|h| {
                            if let Value::Object(mut hm) = h {
                                wrap_field(&mut hm, "effects", ordered_from_val);
                                Value::Object(hm)
                            } else {
                                h
                            }
                        })
                        .collect(),
                    _ => Vec::new(),
                };
                m.insert("run_hooks".to_owned(), ordered_values(hooks));
                return normalize_map_values(m, slots);
            }

            // 15. EnemyPattern: %{script: [...], die_moves: [...]}
            if m.get("script").is_some_and(Value::is_array) && m.contains_key("die_moves") {
                wrap_field(&mut m, "script", ordered_from_val);
                wrap_field(&mut m, "die_moves", ordered_from_val);
                return normalize_map_values(m, slots);
            }

            // 16. Power: %{blocked_gains: [...]}
            if m.get("blocked_gains").is_some_and(Value::is_array) {
                wrap_field(&mut m, "blocked_gains", unordered_from_val);
                for key in [
                    "triggers",
                    "turn_bonuses",
                    "reset_retention",
                    "card_bonuses",
                    "hit_bonuses",
                    "orb_modifiers",
                ] {
                    if m.contains_key(key) {
                        wrap_field(&mut m, key, bag_from_val);
                    }
                }
                for key in ["card_rules", "death_arrival"] {
                    if m.contains_key(key) {
                        wrap_field(&mut m, key, ordered_from_val);
                    }
                }
                return normalize_map_values(m, slots);
            }

            // 17. EnemyDefinition: %{starting_hp: _, pattern: _, traits: [...]}
            if m.contains_key("starting_hp")
                && m.contains_key("pattern")
                && m.get("traits").is_some_and(Value::is_array)
            {
                wrap_field(&mut m, "traits", unordered_from_val);
                return normalize_map_values(m, slots);
            }

            // 18. summon_enemy
            if op.as_deref() == Some("summon_enemy") && m.get("roster").is_some_and(Value::is_array)
            {
                let is_ordered = m.get("selection").and_then(Value::as_str) == Some("ordered");
                if is_ordered {
                    wrap_field(&mut m, "roster", ordered_from_val);
                } else {
                    wrap_field(&mut m, "roster", bag_from_val);
                }
                return normalize_map_values(m, slots);
            }

            // 19. EnemyRecovery: %{heal: _, next_index: _, clear: [...]}
            if m.contains_key("heal")
                && m.contains_key("next_index")
                && m.get("clear").is_some_and(Value::is_array)
            {
                wrap_field(&mut m, "clear", unordered_from_val);
                return normalize_map_values(m, slots);
            }

            // Default object recursion
            normalize_map_values(m, slots)
        }
        Value::Array(mut items) => {
            for item in &mut items {
                *item = mechanics_with_history(std::mem::take(item), slots);
            }
            Value::Array(items)
        }
        other => other,
    }
}

fn wrap_int_literal(m: &mut Map<String, Value>, key: &str, unit: &str) {
    if let Some(n) = m.get(key).and_then(Value::as_i64) {
        m.insert(key.to_owned(), literal_q(unit, n));
    }
}

fn wrap_field<F>(m: &mut Map<String, Value>, key: &str, f: F)
where
    F: FnOnce(Value) -> Value,
{
    if let Some(v) = m.remove(key) {
        m.insert(key.to_owned(), f(v));
    }
}

fn normalize_map_values(mut map: Map<String, Value>, slots: Option<&HashMap<i64, usize>>) -> Value {
    for value in map.values_mut() {
        *value = mechanics_with_history(std::mem::take(value), slots);
    }
    Value::Object(map)
}

fn ordered_values(items: Vec<Value>) -> Value {
    let mut m = Map::new();
    m.insert("ordering".to_owned(), Value::String("ordered".to_owned()));
    m.insert("items".to_owned(), Value::Array(items));
    Value::Object(m)
}

fn ordered_from_val(v: Value) -> Value {
    match v {
        Value::Array(items) => ordered_values(items),
        other => other,
    }
}

pub(crate) fn unordered_values(items: Vec<Value>) -> Value {
    let mut keyed: BTreeMap<String, Value> = BTreeMap::new();
    for item in items {
        let canon = canonical_json(&item);
        keyed.entry(canon).or_insert(item);
    }
    let mut m = Map::new();
    m.insert("ordering".to_owned(), Value::String("unordered".to_owned()));
    m.insert(
        "items".to_owned(),
        Value::Array(keyed.into_values().collect()),
    );
    Value::Object(m)
}

fn unordered_from_val(v: Value) -> Value {
    match v {
        Value::Array(items) => unordered_values(items),
        other => other,
    }
}

pub(crate) fn bag_values(items: Vec<Value>) -> Value {
    let mut counts: BTreeMap<String, (Value, usize)> = BTreeMap::new();
    for item in items {
        let canon = canonical_json(&item);
        counts
            .entry(canon)
            .and_modify(|(_, c)| *c += 1)
            .or_insert((item, 1));
    }
    let entries: Vec<Value> = counts
        .into_values()
        .map(|(k, c)| {
            let mut e = Map::new();
            e.insert("key".to_owned(), k);
            e.insert("count".to_owned(), Value::from(c));
            Value::Object(e)
        })
        .collect();
    let mut m = Map::new();
    m.insert("ordering".to_owned(), Value::String("unordered".to_owned()));
    m.insert("multiplicities".to_owned(), Value::Array(entries));
    Value::Object(m)
}

fn bag_from_val(v: Value) -> Value {
    match v {
        Value::Array(items) => bag_values(items),
        other => other,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
    use crate::run_decks::Character;

    #[test]
    fn history_rebasing_preserves_an_existing_slot_without_history_id() {
        let rebased = json!({
            "op": "play_history_card_copy",
            "history_slot": 3,
        });
        let slots = HashMap::from([(42, 0)]);
        assert_eq!(
            mechanics_with_history(rebased.clone(), Some(&slots)),
            rebased
        );

        let with_id = json!({ "op": "play_history_card_copy", "history_id": 42 });
        assert_eq!(
            mechanics_with_history(with_id, Some(&slots)),
            json!({ "op": "play_history_card_copy", "history_slot": 0 })
        );
        assert_eq!(
            mechanics_with_history(
                json!({ "op": "play_history_card_copy", "history_id": null }),
                Some(&slots)
            ),
            json!({ "op": "play_history_card_copy", "history_slot": null })
        );
    }

    #[test]
    fn queued_reaction_projection_matches_independent_catalog_and_nested_expectations() {
        use crate::ast::{CardSupply, PowerChange, Rule, Summon, Target};
        use crate::types::{PendingReaction, RuntimeRule};

        fn assert_no_raw_fields(value: &Value) {
            match value {
                Value::Object(map) => {
                    for key in ["history_id", "on_draw", "on_scry_discard", "$struct"] {
                        assert!(!map.contains_key(key), "raw field leaked: {key}");
                    }
                    for child in map.values() {
                        assert_no_raw_fields(child);
                    }
                }
                Value::Array(items) => items.iter().for_each(assert_no_raw_fields),
                _ => {}
            }
        }

        let catalog = load_test_catalog();
        let mut combat = start_ironclad_combat(Arc::clone(&catalog), 817);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let player = combat.player.clone();
        let enemy = combat.enemy_order[0].clone();
        combat
            .state
            .card_history
            .push(crate::types::CardHistoryEntry {
                id: 42,
                owner: player.clone(),
                source: Some("source-copy".to_owned()),
                card: catalog.cards.values().next().unwrap().clone(),
                x_energy: 0,
                fixed_zero: false,
            });
        let mut second_history = combat.state.card_history[0].clone();
        second_history.id = 43;
        combat.state.card_history.push(second_history);
        let roles = HashMap::from([
            (player.clone(), "player".to_owned()),
            (enemy.clone(), "enemy".to_owned()),
        ]);
        let mut id = 1;
        let mut check = |body: RuntimeRule| {
            let reaction = PendingReaction {
                id,
                batch: 0,
                trigger: "catalog-parity".to_owned(),
                body,
                condition: crate::ast::Condition::always(),
            };
            id += 1;
            let hslots = history_slots(&combat.state.card_history);
            let projected = project_pending_reaction(&reaction, &hslots).unwrap();
            assert_no_raw_fields(&projected);
            assert_eq!(
                mechanics_with_history(projected.clone(), Some(&hslots)),
                projected
            );
            let tokens = crate::features::walk_value(&projected, "reaction", 2, &roles);
            assert!(!tokens.is_empty());
            projected
        };

        for card in catalog.cards.values() {
            let projected = check(RuntimeRule::Ast(Rule::CardSupply(CardSupply {
                owner: Target::Id(player.clone()),
                template: Box::new(card.clone()),
                destination: "hand".to_owned(),
                count: crate::ast::Quantity::literal("count", 1),
            })));
            let expected = cache.card_mechanics(card).unwrap();
            assert_eq!(projected["body"]["template"], *expected);
            let expected_tokens = crate::features::walk_value(&expected, "template", 2, &roles);
            assert!(!expected_tokens.is_empty());
            assert_eq!(
                crate::features::walk_value(&projected["body"]["template"], "template", 2, &roles),
                expected_tokens
            );
        }
        for power in catalog.powers.values() {
            let projected = check(RuntimeRule::Ast(Rule::PowerChange(PowerChange {
                op: "apply_power".to_owned(),
                owner: Target::Id(player.clone()),
                power: Box::new(power.clone()),
                amount: crate::ast::Quantity::literal("count", 1),
            })));
            let expected = cache.power_mechanics(power).unwrap();
            assert_eq!(projected["body"]["power"], *expected);
            let expected_tokens = crate::features::walk_value(&expected, "power", 2, &roles);
            assert!(!expected_tokens.is_empty());
            assert_eq!(
                crate::features::walk_value(&projected["body"]["power"], "power", 2, &roles),
                expected_tokens
            );
        }
        for monster in catalog.monsters.values() {
            let projected = check(RuntimeRule::Ast(Rule::Summon(Summon {
                owner: Target::Id(enemy.clone()),
                roster: vec![monster.clone()],
                count: crate::ast::Quantity::literal("count", 1),
                limit: None,
                group: None,
                pool: None,
                placement: "right".to_owned(),
                hidden_roster: false,
                inherit_boss: false,
                on_arrival: None,
            })));
            let expected = cache.enemy_pattern_mechanics(&monster.pattern).unwrap();
            let roster_entry = &projected["body"]["roster"]["items"][0];
            assert_eq!(roster_entry["pattern"], *expected);
            let expected_tokens = crate::features::walk_value(&expected, "pattern", 2, &roles);
            assert!(!expected_tokens.is_empty());
            assert_eq!(
                crate::features::walk_value(&roster_entry["pattern"], "pattern", 2, &roles),
                expected_tokens
            );
        }

        let copy = |history| {
            RuntimeRule::CardCopy(crate::ast::CardCopy {
                op: "play_history_card_copy".to_owned(),
                owner: Target::Id(player.clone()),
                source: Some(crate::ast::CardRef::Copy("source-copy".to_owned())),
                target: None,
                copy: None,
                kind: None,
                x_energy: Some(crate::ast::Quantity::literal("energy", 0)),
                retained_last_turn: Some(crate::ast::Quantity::literal("count", 0)),
                eligibility: None,
                history,
            })
        };
        let history_trigger = |history| crate::ast::Trigger {
            struct_tag: Default::default(),
            event: "card_played".to_owned(),
            body: Box::new(Rule::Runtime(Box::new(copy(history)))),
            actor: Some(Target::Id(player.clone())),
            actor_role: Some("player".to_owned()),
            card: None,
            card_filter: None,
            max_per_turn: None,
            max_per_combat: None,
            condition: crate::ast::Condition::always(),
            resolution_condition: crate::ast::Condition::always(),
        };
        let mut bag_power = catalog.powers.values().next().unwrap().clone();
        bag_power.triggers = [Some(998), Some(999), Some(42), Some(43)]
            .into_iter()
            .map(history_trigger)
            .collect();
        let bag = check(RuntimeRule::Ast(Rule::PowerChange(PowerChange {
            op: "apply_power".to_owned(),
            owner: Target::Id(player.clone()),
            power: Box::new(bag_power),
            amount: crate::ast::Quantity::literal("count", 1),
        })));
        let trigger_bag = &bag["body"]["power"]["triggers"];
        let multiplicities = trigger_bag["multiplicities"].as_array().unwrap();
        assert_eq!(multiplicities.len(), 3);
        assert!(multiplicities.iter().any(
            |entry| entry["count"] == 2 && entry["key"]["body"]["history_slot"] == Value::Null
        ));
        let slots: Vec<_> = multiplicities
            .iter()
            .filter_map(|entry| entry["key"]["body"]["history_slot"].as_u64())
            .collect();
        assert_eq!(slots, vec![0, 1]);
        let tokens = crate::features::walk_value(trigger_bag, "triggers", 2, &roles);
        let token_slots: Vec<_> = tokens
            .iter()
            .filter(|token| token.field == "field/history_slot")
            .map(|token| token.numbers[0])
            .collect();
        assert_eq!(token_slots, vec![0.0, 0.125]);
        let actors: Vec<_> = tokens
            .iter()
            .filter(|token| token.tag.starts_with("actor_ref/"))
            .map(|token| token.tag.as_str())
            .collect();
        assert_eq!(actors, vec!["actor_ref/player"; 6]);

        let replay = check(RuntimeRule::CardReplay(crate::ast::CardReplay {
            owner: Target::Id(player.clone()),
            card: crate::ast::CardRef::Copy("source-copy".to_owned()),
            target: None,
            body: Box::new(RuntimeRule::sequence(vec![copy(Some(42)), copy(Some(999))])),
            x_energy: 0,
            retained_last_turn: 0,
            manual_play: 0,
        }));
        let replay_items = replay["body"]["body"]["effects"]["items"]
            .as_array()
            .unwrap();
        assert_eq!(replay_items[0]["history_slot"], json!(0));
        assert_eq!(replay_items[1]["history_slot"], Value::Null);
        let deferred = check(RuntimeRule::Ast(Rule::Deferred(crate::ast::Deferred {
            trigger: Box::new(crate::ast::Trigger {
                struct_tag: Default::default(),
                event: "card_played".to_owned(),
                body: Box::new(Rule::Runtime(Box::new(copy(None)))),
                actor: Some(Target::Id(player.clone())),
                actor_role: Some("player".to_owned()),
                card: None,
                card_filter: None,
                max_per_turn: Some(2),
                max_per_combat: Some(4),
                condition: crate::ast::Condition::always(),
                resolution_condition: crate::ast::Condition::always(),
            }),
        })));
        let deferred_trigger = &deferred["body"]["trigger"];
        assert_eq!(
            deferred_trigger["max_per_turn"],
            json!({"op":"literal", "unit":"count", "value":2})
        );
        assert_eq!(
            deferred_trigger["max_per_combat"],
            json!({"op":"literal", "unit":"count", "value":4})
        );
        assert_eq!(deferred_trigger["body"]["history_slot"], Value::Null);
        for (maximum, timing) in [(1, "immediate"), (2, "after_selection")] {
            let projected = check(RuntimeRule::Ast(Rule::ChooseCards(
                crate::ast::ChooseCards {
                    owner: Target::Id(player.clone()),
                    zone: "hand".to_owned(),
                    filter: crate::ast::CardFilter::Kind("attack".to_owned()),
                    minimum: crate::ast::Quantity::literal("count", 0),
                    maximum: crate::ast::Quantity::literal("count", maximum),
                    order_by: "hand".to_owned(),
                    timing: timing.to_owned(),
                    condition: crate::ast::Condition::always(),
                    body: Box::new(Rule::empty_sequence()),
                    after_selection: None,
                },
            )));
            assert_eq!(
                projected["body"]["timing"],
                if maximum == 1 { "sequential" } else { timing }
            );
        }
        let shiv = check(RuntimeRule::Ast(Rule::Shivs(crate::ast::Shivs {
            op: "use_shiv".to_owned(),
            owner: Target::Id(player.clone()),
            target: Some(Target::Id(enemy.clone())),
            count: Some(crate::ast::Quantity::literal("count", 1)),
            bonus_damage: None,
        })));
        assert_eq!(shiv["body"]["op"], "use_shiv");
        assert_eq!(
            shiv["body"]["tokens_spent"],
            json!({"op":"literal", "unit":"count", "value":1})
        );
        assert_eq!(shiv["body"]["history"]["source"], "nonphysical");
        assert_eq!(shiv["body"]["history"]["template"]["kind"], "attack");
        let excess_shiv = check(RuntimeRule::Ast(Rule::Shivs(crate::ast::Shivs {
            op: "use_excess_shiv".to_owned(),
            owner: Target::Id(player.clone()),
            target: Some(Target::Id(enemy.clone())),
            count: Some(crate::ast::Quantity::literal("count", 2)),
            bonus_damage: None,
        })));
        assert_eq!(excess_shiv["body"]["op"], "use_excess_shiv");
        assert_eq!(
            excess_shiv["body"]["tokens_spent"],
            json!({"op":"literal", "unit":"count", "value":0})
        );
        let scaled = crate::ast::Quantity {
            struct_tag: Default::default(),
            unit: "damage".to_owned(),
            expression: crate::ast::QuantityExpr::Scale(
                Box::new(crate::ast::Quantity {
                    struct_tag: Default::default(),
                    unit: "damage".to_owned(),
                    expression: crate::ast::QuantityExpr::As(Box::new(
                        crate::ast::Quantity::literal("block", 4),
                    )),
                }),
                2,
            ),
        };
        let subtract = check(RuntimeRule::Ast(Rule::SelectedHits(
            crate::ast::SelectedHits {
                op: "selected_hit".to_owned(),
                source: Target::Id(player.clone()),
                target: Some(Target::Id(enemy.clone())),
                amounts: vec![crate::ast::Quantity {
                    struct_tag: Default::default(),
                    unit: "damage".to_owned(),
                    expression: crate::ast::QuantityExpr::Subtract(
                        Box::new(scaled),
                        Box::new(crate::ast::Quantity::literal("damage", 3)),
                    ),
                }],
                damage_totals: BTreeMap::new(),
                modifiers: None,
                vulnerability: BTreeMap::new(),
            },
        )));
        assert_eq!(
            subtract["body"]["amounts"][0],
            json!({
                "op":"subtract", "unit":"damage", "floor":{"op":"literal", "unit":"damage", "value":0},
                "left":{"op":"as", "unit":"damage",
                    "input":{"op":"scale", "unit":"block", "factor":{"op":"literal", "unit":"count", "value":2},
                        "input":{"op":"literal", "unit":"block", "value":4}}},
                "right":{"op":"literal", "unit":"damage", "value":3}
            })
        );
        let monster = catalog.monsters.values().next().unwrap().clone();
        let ordered = check(RuntimeRule::Ast(Rule::Summon(Summon {
            owner: Target::Id(enemy.clone()),
            roster: vec![monster.clone()],
            count: crate::ast::Quantity::literal("count", 2),
            limit: Some(3),
            group: Some("ordered-group".to_owned()),
            pool: None,
            placement: "left".to_owned(),
            hidden_roster: false,
            inherit_boss: false,
            on_arrival: None,
        })));
        assert_eq!(ordered["body"]["selection"], "ordered");
        assert_eq!(ordered["body"]["hidden_roster"], false);
        let pooled = check(RuntimeRule::Ast(Rule::Summon(Summon {
            owner: Target::Id(enemy.clone()),
            roster: vec![monster],
            count: crate::ast::Quantity::literal("count", 2),
            limit: None,
            group: Some("pooled-group".to_owned()),
            pool: Some("slimes".to_owned()),
            placement: "right".to_owned(),
            hidden_roster: true,
            inherit_boss: false,
            on_arrival: None,
        })));
        assert_eq!(pooled["body"]["selection"], "draw_without_replacement");
        assert_eq!(pooled["body"]["hidden_roster"], true);

        drop(check);
        combat.state.card_history.clear();
        let empty_history_copy = RuntimeRule::CardCopy(crate::ast::CardCopy {
            op: "play_history_card_copy".to_owned(),
            owner: Target::Id(player),
            source: None,
            target: None,
            copy: None,
            kind: None,
            x_energy: None,
            retained_last_turn: None,
            eligibility: None,
            history: None,
        });
        let empty_history_reaction = crate::types::PendingReaction {
            id,
            batch: 0,
            trigger: "empty-history".to_owned(),
            body: empty_history_copy,
            condition: crate::ast::Condition::always(),
        };
        let projected = project_pending_reaction(&empty_history_reaction, &HashMap::new()).unwrap();
        assert_eq!(projected["body"]["history_slot"], Value::Null);
    }

    fn load_test_catalog() -> Arc<BoardGameCatalog> {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        Arc::new(BoardGameCatalog::from_json(&raw).expect("parse board_game_catalog.json"))
    }

    fn start_ironclad_combat(cat: Arc<BoardGameCatalog>, seed: i64) -> Combat {
        let mut run = Run::board_game_seeded(
            cat,
            Character::Ironclad,
            BoardGameOptions {
                seed,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        for _ in 0..10 {
            if run.phase == RunPhase::Combat {
                break;
            }
            let actions = run.legal_actions().expect("legal_actions");
            let chosen = actions
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom { .. }))
                .unwrap_or(&actions[0])
                .clone();
            run = run.step(&chosen).expect("step");
        }
        run.combat.expect("combat")
    }

    #[test]
    fn catalog_cache_keeps_enemy_patterns_and_catalog_normalization_validation() {
        let catalog = load_test_catalog();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();

        for monster in catalog.monsters.values() {
            let expected = mechanics(raw_enemy_pattern_mechanics(&monster.pattern).unwrap());
            assert_eq!(
                *cache.enemy_pattern_mechanics(&monster.pattern).unwrap(),
                expected
            );
            assert!(cache
                .enemy_patterns
                .values()
                .flatten()
                .any(|entry| entry.source == monster.pattern));

            // Keep the catalog-wide definition validation in tests without retaining these
            // write-only normalized definitions in the runtime cache.
            mechanics(crate::mechanics::enemy_definition_mechanics(monster).unwrap());
        }

        for event in catalog.events.values() {
            for option in &event.options {
                mechanics(crate::mechanics::run_event_option_mechanics(option));
            }
        }

        let neow = serde_json::to_value(&catalog.neow).expect("serialize Neow catalog");
        mechanics(neow);
    }

    #[test]
    fn combat_obs_key_matches_canonical_for_uncached_entities_and_trigger_mutations() {
        let cat = load_test_catalog();
        let empty_cache = StaticObservationCache::new();
        let mut trigger_memo = TriggerMemo::new();

        let mut base = start_ironclad_combat(Arc::clone(&cat), 42);
        // Install an uncached custom potion and custom enemy pattern (mutating a cloned one).
        let mut custom_potion = cat.potions.values().next().unwrap().clone();
        custom_potion.key = "custom_review_potion".to_owned();
        base.state
            .potions
            .entry(base.player.clone())
            .or_default()
            .items
            .push(custom_potion);
        if let Some(enemy_id) = base.enemy_order.first().cloned() {
            let mut rules = (*base.enemy_rules).clone();
            if let Some(pattern) = rules.get_mut(&enemy_id) {
                pattern.loop_start = Some(0);
                if let Some(mv) = pattern.script.first_mut() {
                    mv.next_index = Some(0);
                }
            }
            base.enemy_rules = crate::types::SharedEnemyRules::new(rules);
        }

        // 1. Two states differing only in hidden draw pile order and RNG must produce identical
        //    typed keys and identical canonical observation keys, even with an empty cache.
        let mut hidden_variant = base.clone();
        if let Some(z) = hidden_variant.state.zones.get_mut(&base.player) {
            z.draw.reverse();
        }
        hidden_variant.state.rng = crate::rng::Rng::new(9999);

        let (k1, _) = combat_obs_key(&base, &empty_cache, &mut trigger_memo).unwrap();
        let (k2, _) = combat_obs_key(&hidden_variant, &empty_cache, &mut trigger_memo).unwrap();
        assert_eq!(
            k1, k2,
            "uncached potion/pattern must have stable semantic ID"
        );
        assert_eq!(
            observation_key(&observe_combat_with_cache(&base, &empty_cache).unwrap()),
            observation_key(&observe_combat_with_cache(&hidden_variant, &empty_cache).unwrap()),
        );

        // 2. Installing and removing a trigger (such as @poison/proc) in state.reactions.triggers:
        //    TriggerMemo must retain the Arc so copy-on-write allocates a new address and
        //    never serves a stale trigger signature.
        let mut poisoned = base.clone();
        // Force a unique Arc (strong_count == 1) before inserting into trigger_memo.
        let _ = &mut *poisoned.state.reactions.triggers;
        let (k_before, _) = combat_obs_key(&poisoned, &empty_cache, &mut trigger_memo).unwrap();
        let obs_before =
            observation_key(&observe_combat_with_cache(&poisoned, &empty_cache).unwrap());

        // Mutate triggers in place via Shared::insert (DerefMut -> Arc::make_mut).
        let sample_trigger = poisoned
            .state
            .reactions
            .triggers
            .values()
            .next()
            .cloned()
            .expect("combat has at least one trigger");
        poisoned
            .state
            .reactions
            .triggers
            .insert("@poison/proc".to_owned(), sample_trigger);
        let (k_after, _) = combat_obs_key(&poisoned, &empty_cache, &mut trigger_memo).unwrap();
        let obs_after =
            observation_key(&observe_combat_with_cache(&poisoned, &empty_cache).unwrap());

        assert_ne!(obs_before, obs_after);
        assert_ne!(
            k_before, k_after,
            "TriggerMemo must not return stale signature after trigger is installed"
        );
        assert_ne!(
            k_before.triggers_sig, k_after.triggers_sig,
            "triggers_sig must reflect newly installed trigger"
        );

        poisoned.state.reactions.triggers.remove("@poison/proc");
        let (k_cleared, _) = combat_obs_key(&poisoned, &empty_cache, &mut trigger_memo).unwrap();
        assert_eq!(
            k_cleared.triggers_sig, k_before.triggers_sig,
            "triggers_sig must return to original after trigger is removed"
        );
    }

    #[test]
    fn combat_action_order_matches_elixir_term_order() {
        let atom = CombatActionRef::EndTurn;
        let tuple2 = CombatActionRef::ChooseOption(0);
        let tuple3 = CombatActionRef::DieControl {
            slot: 0,
            value: None,
        };
        assert!(atom < tuple2 && tuple2 < tuple3);

        let play = |copy: &str, target, x_energy| {
            CombatActionRef::Play(Action {
                copy: copy.to_owned(),
                target,
                x_energy,
            })
        };
        let plays = [
            play("b", None, None),
            play("a", Some("enemy".to_owned()), None),
            play("a", None, None),
            play("a", Some("enemy".to_owned()), Some(0)),
            play("a", None, Some(1)),
        ];
        let mut sorted = plays.to_vec();
        sorted.sort();
        assert_eq!(
            sorted,
            vec![
                plays[4].clone(),
                plays[2].clone(),
                plays[3].clone(),
                plays[1].clone(),
                plays[0].clone()
            ]
        );

        let mut die = vec![
            CombatActionRef::DieControl {
                slot: 1,
                value: None,
            },
            CombatActionRef::DieControl {
                slot: 0,
                value: None,
            },
            CombatActionRef::DieControl {
                slot: 0,
                value: Some(2),
            },
        ];
        die.sort();
        assert_eq!(
            die[0],
            CombatActionRef::DieControl {
                slot: 0,
                value: Some(2)
            }
        );
        assert_eq!(
            die[1],
            CombatActionRef::DieControl {
                slot: 0,
                value: None
            }
        );
        assert_eq!(
            die[2],
            CombatActionRef::DieControl {
                slot: 1,
                value: None
            }
        );

        assert!(
            CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Optional(vec!["z".to_owned()]))
                < CombatActionRef::ChooseEnemy(ChooseEnemyTarget::Single("a".to_owned()))
        );
    }

    #[test]
    fn run_action_ref_order_matches_elixir_term_order() {
        let less =
            |a: &RunActionRef, b: &RunActionRef| run_action_ref_term(a) < run_action_ref_term(b);
        let atom = RunActionRef::Rest;
        let tuple2 = RunActionRef::Smith("a".into());
        let tuple3 = RunActionRef::IgnorePath(0, "a".into());
        assert!(less(&atom, &tuple2) && less(&tuple2, &tuple3));

        let event = |payment| RunActionRef::Event { slot: 0, payment };
        let unpaid = event(None);
        let card = event(Some(EventPaymentRef::Card("a".into())));
        let potion = event(Some(EventPaymentRef::Potion(0)));
        let relic = event(Some(EventPaymentRef::Relic(0)));
        assert!(less(&unpaid, &card) && less(&card, &potion) && less(&potion, &relic));

        let gold = RunActionRef::Reward(RewardActionRef::ClaimGoldReward);
        let take = RunActionRef::Reward(RewardActionRef::ClaimRewardTake(RewardKind::Normal));
        let item_atom = RunActionRef::Reward(RewardActionRef::ClaimRewardItem(
            RewardKind::Normal,
            RunItemActionRef::Item(RunItemAction::ClaimGold),
        ));
        let item_tuple = RunActionRef::Reward(RewardActionRef::ClaimRewardItem(
            RewardKind::Normal,
            RunItemActionRef::DieControl {
                slot: 0,
                value: Some(1),
            },
        ));
        assert!(less(&gold, &take) && less(&item_atom, &take) && less(&take, &item_tuple));

        let combat = RunActionRef::CombatItemCombat(CombatActionRef::EndTurn);
        let run_item = RunActionRef::CombatItemRun(RunItemActionRef::DieControl {
            slot: 0,
            value: Some(1),
        });
        assert!(less(&combat, &run_item));
        assert!(less(
            &RunActionRef::CombatItemRun(RunItemActionRef::Item(RunItemAction::ClaimGold)),
            &RunActionRef::CombatItemCombat(CombatActionRef::ActivatePower(0))
        ));
        let die_some = RunActionRef::Item(RunItemActionRef::DieControl {
            slot: 0,
            value: Some(1),
        });
        let die_none = RunActionRef::Item(RunItemActionRef::DieControl {
            slot: 0,
            value: None,
        });
        assert!(less(&die_some, &die_none));
        assert!(less(
            &RunActionRef::Shop(ShopAction::CloseShop),
            &RunActionRef::Shop(ShopAction::ReturnShopItem(0))
        ));
        assert!(less(
            &RunActionRef::EnterRoom("a".into()),
            &RunActionRef::IgnorePath(0, "a".into())
        ));
    }

    #[test]
    fn opening_run_pairs_are_sorted_legal_and_deduplicate_independently_of_input_order() {
        let cat = load_test_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let run = Run::board_game_seeded(
            Arc::clone(&cat),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        let legal = run.legal_actions().unwrap();
        let pairs = run_action_pairs_with_cache(&run, legal.clone(), cache).unwrap();
        assert!(pairs
            .windows(2)
            .all(|pair| run_action_ref_term(&pair[0].public_ref)
                < run_action_ref_term(&pair[1].public_ref)));
        assert_eq!(pairs.len(), legal.len());
        for pair in &pairs {
            assert!(legal.contains(&pair.engine_action));
            run.clone()
                .step(&pair.engine_action)
                .expect("projected action steps");
        }

        let duplicated = legal.iter().chain(&legal).cloned().collect::<Vec<_>>();
        let mut reversed = duplicated.clone();
        reversed.reverse();
        assert_ne!(duplicated, reversed);
        let forward = run_action_pairs_with_cache(&run, duplicated, cache).unwrap();
        let reverse = run_action_pairs_with_cache(&run, reversed, cache).unwrap();
        assert_eq!(forward.len(), legal.len());
        assert_eq!(reverse.len(), legal.len());
        assert_eq!(
            forward
                .iter()
                .map(|pair| &pair.public_ref)
                .collect::<Vec<_>>(),
            reverse
                .iter()
                .map(|pair| &pair.public_ref)
                .collect::<Vec<_>>()
        );
        assert_eq!(
            forward
                .iter()
                .map(|pair| &pair.engine_action)
                .collect::<Vec<_>>(),
            reverse
                .iter()
                .map(|pair| &pair.engine_action)
                .collect::<Vec<_>>()
        );
    }

    #[test]
    fn multi_card_upgrade_pairs_sort_public_copies_and_preserve_engine_candidates() {
        use crate::run_items::{RunItemPending, RunOfferCardOp};
        use crate::run_rewards::{RevealedReward, RunRewards};

        let cat = load_test_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let mut base = Run::board_game_seeded(
            Arc::clone(&cat),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        for _ in 0..12 {
            if base.items.settled() {
                break;
            }
            let legal = base.legal_actions().unwrap();
            base = base.step(&legal[0]).unwrap();
        }
        assert!(base.items.settled());
        let mut candidates = base
            .items
            .deck
            .iter()
            .filter(|copy| {
                base.items
                    .catalog
                    .card_in_state(&base.items.state, copy)
                    .unwrap()
                    .upgrade
                    .is_some()
            })
            .take(4)
            .cloned()
            .collect::<Vec<_>>();
        candidates.sort_by(|a, b| b.cmp(a));
        let offers = [false, true];
        for reward_offer in offers {
            let mut run = base.clone();
            run.items.deck = candidates.clone();
            if reward_offer {
                run.rewards = RunRewards::default();
                run.rewards.revealed.insert(
                    RewardKind::Upgrade,
                    RevealedReward::Offer(RunItemPending::Cards {
                        op: RunOfferCardOp::UpgradeCards,
                        candidates: Vec::new(),
                        minimum: 2,
                        maximum: 2,
                    }),
                );
            } else {
                run.items.pending = Some(RunItemPending::Cards {
                    op: RunOfferCardOp::UpgradeCards,
                    candidates: candidates.clone(),
                    minimum: 2,
                    maximum: 2,
                });
            }
            let legal = run.legal_actions().unwrap();
            let pairs = match crate::runner::strategic_action_pairs(&run, cache).unwrap() {
                crate::runner::StrategicActions::Choices(pairs) => pairs,
                _ => panic!("multi-card offer must present choices"),
            };
            let chosen = pairs
                .iter()
                .find_map(|pair| match &pair.engine_action {
                    RunAction::Item(RunItemAction::ChooseRunCards(copies)) => {
                        Some((pair.engine_action.clone(), copies.clone()))
                    }
                    RunAction::Reward(RewardAction::ClaimReward(
                        RewardKind::Upgrade,
                        RewardClaim::Item(RunItemAction::ChooseRunCards(copies)),
                    )) => Some((pair.engine_action.clone(), copies.clone())),
                    _ => None,
                })
                .unwrap();
            let mut reverse_copies = chosen.1;
            reverse_copies.reverse();
            let alias = if reward_offer {
                RunAction::Reward(RewardAction::ClaimReward(
                    RewardKind::Upgrade,
                    RewardClaim::Item(RunItemAction::ChooseRunCards(reverse_copies)),
                ))
            } else {
                RunAction::Item(RunItemAction::ChooseRunCards(reverse_copies))
            };
            let forward_representative =
                run_action_pairs_with_cache(&run, vec![chosen.0.clone(), alias.clone()], cache)
                    .unwrap();
            let reverse_representative =
                run_action_pairs_with_cache(&run, vec![alias, chosen.0], cache).unwrap();
            assert_eq!(forward_representative.len(), 1);
            assert_eq!(
                forward_representative[0].public_ref,
                reverse_representative[0].public_ref
            );
            assert_eq!(
                forward_representative[0].engine_action,
                reverse_representative[0].engine_action
            );
            assert_eq!(pairs.len(), legal.len());
            assert!(pairs
                .windows(2)
                .all(|pair| run_action_ref_term(&pair[0].public_ref)
                    < run_action_ref_term(&pair[1].public_ref)));
            let observation = observe_run_with_cache(&run, cache).unwrap();
            assert_eq!(
                observation["legal_actions"]["items"],
                Value::Array(
                    pairs
                        .iter()
                        .map(|pair| pair.public_ref.to_value())
                        .collect()
                )
            );
            for pair in &pairs {
                assert!(legal.contains(&pair.engine_action));
                let projected = match (&pair.engine_action, &pair.public_ref) {
                    (
                        RunAction::Item(RunItemAction::ChooseRunCards(engine)),
                        RunActionRef::Item(RunItemActionRef::ChooseRunCards(public)),
                    ) => Some((engine, public)),
                    (
                        RunAction::Reward(RewardAction::ClaimReward(
                            RewardKind::Upgrade,
                            RewardClaim::Item(RunItemAction::ChooseRunCards(engine)),
                        )),
                        RunActionRef::Reward(RewardActionRef::ClaimRewardItem(
                            RewardKind::Upgrade,
                            RunItemActionRef::ChooseRunCards(public),
                        )),
                    ) => Some((engine, public)),
                    (RunAction::Item(RunItemAction::SkipRunReward), _) => None,
                    other => panic!("unexpected upgrade pair: {other:?}"),
                };
                if let Some((engine_candidates, public_copies)) = projected {
                    let positions = engine_candidates
                        .iter()
                        .map(|copy| {
                            candidates
                                .iter()
                                .position(|candidate| candidate == copy)
                                .unwrap()
                        })
                        .collect::<Vec<_>>();
                    assert!(positions.windows(2).all(|pair| pair[0] < pair[1]));
                    let mut sorted = engine_candidates.clone();
                    sorted.sort();
                    assert_eq!(public_copies, &sorted);
                }
                run.clone()
                    .step(&pair.engine_action)
                    .expect("upgrade decision steps");
            }
        }
    }

    #[test]
    fn campfire_and_event_die_pairs_preserve_slots_and_duplicate_rewards_force() {
        let cat = load_test_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let mut base = Run::board_game_seeded(
            Arc::clone(&cat),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        for _ in 0..12 {
            if base.items.settled() {
                break;
            }
            let legal = base.legal_actions().unwrap();
            base = base.step(&legal[0]).unwrap();
        }
        assert!(base.items.settled());

        let mut campfire = base.clone();
        let room = campfire.maps[&campfire.region]
            .rooms
            .values()
            .find(|room| room.kind == crate::run_map::RoomKind::Campfire)
            .unwrap()
            .clone();
        campfire.phase = crate::run::RunPhase::Room;
        campfire.floor = room.row;
        campfire.position = Some(room.key.clone());
        let pairs = match crate::runner::strategic_action_pairs(&campfire, cache).unwrap() {
            crate::runner::StrategicActions::Choices(pairs) => pairs,
            _ => panic!("campfire must present rest and smith choices"),
        };
        assert!(pairs
            .iter()
            .any(|pair| pair.public_ref == RunActionRef::Rest));
        for pair in &pairs {
            match (&pair.engine_action, &pair.public_ref) {
                (RunAction::Rest, RunActionRef::Rest) => {}
                (RunAction::Smith(copy), RunActionRef::Smith(public_copy)) => {
                    assert_eq!(copy, public_copy);
                }
                other => panic!("unexpected campfire pair: {other:?}"),
            }
            assert!(campfire
                .legal_actions()
                .unwrap()
                .contains(&pair.engine_action));
            campfire
                .clone()
                .step(&pair.engine_action)
                .expect("campfire choice steps");
        }

        let mut event_die = base.clone();
        event_die
            .items
            .equip(cat.relics["BGTheAbacus"].clone(), None)
            .unwrap();
        event_die.items.roll_event_die().unwrap();
        let event_pairs = match crate::runner::strategic_action_pairs(&event_die, cache).unwrap() {
            crate::runner::StrategicActions::Choices(pairs) => pairs,
            _ => panic!("event die must present die control choices"),
        };
        assert!(event_pairs.iter().any(|pair| matches!(
            pair.public_ref,
            RunActionRef::Item(RunItemActionRef::DieControl { .. })
        )));
        for pair in event_pairs {
            assert!(event_die
                .legal_actions()
                .unwrap()
                .contains(&pair.engine_action));
            event_die
                .clone()
                .step(&pair.engine_action)
                .expect("event die choice steps");
        }

        let mut duplicates = base;
        duplicates.items.encounter_items = vec![
            crate::run_items::EncounterRewardKind::Upgrade,
            crate::run_items::EncounterRewardKind::Upgrade,
        ];
        assert!(matches!(
            crate::runner::strategic_action_pairs(&duplicates, cache).unwrap(),
            crate::runner::StrategicActions::Forced(RunAction::Item(
                RunItemAction::RevealEncounterReward(
                    crate::run_items::EncounterRewardKind::Upgrade
                )
            ))
        ));
    }
}
