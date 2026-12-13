//! Combat belief determinization for hidden draw/discard/potion state,
//! matching `SpireML.Tactical.Belief` (`ml/portable/tactical/belief.ex`).

use std::collections::BTreeSet;

use serde_json::Value;

use crate::ast::{Rule, Target};
use crate::catalog::Potion;
use crate::mechanics::potion_mechanics;
use crate::model_observation::mechanics as normalize_mechanics;
use crate::rng::Rng;
use crate::state::State;
use crate::types::{ChoiceCandidate, Combat, RuntimeRule};

const OUTSIDE_DRAW_ZONES: [&str; 8] = [
    "hand", "discard", "exhaust", "supply", "playing", "scry", "attached", "powers",
];

/// Publicly known physical deck (and optional physical potion pool) for combat belief sampling.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct KnownDeck {
    pub deck: Vec<String>,
    pub potion_pool: Option<Vec<Potion>>,
}

impl KnownDeck {
    /// Creates a `KnownDeck` with physical deck copy IDs and no potion belief pool.
    pub fn new(deck: Vec<String>) -> Self {
        Self {
            deck,
            potion_pool: None,
        }
    }

    /// Creates a `KnownDeck` with both physical deck copy IDs and a physical potion pool.
    pub fn with_potion_pool(deck: Vec<String>, potion_pool: Vec<Potion>) -> Self {
        Self {
            deck,
            potion_pool: Some(potion_pool),
        }
    }
}

/// Prepared potion belief for concealed reward potions.
#[derive(Debug, Clone, PartialEq)]
pub enum PotionBelief {
    /// No physical potion deck (`state.potion_deck == None`).
    None,
    /// Empty physical potion deck (`state.potion_deck == Some([])`).
    Empty,
    /// Sample `count` potions from `available` via `Rng::shuffle` + `truncate(count)`.
    Sample {
        available: Vec<Potion>,
        count: usize,
    },
}

/// Precomputed root belief matching the map returned by `SpireML.Tactical.Belief.prepare/4`.
#[derive(Debug, Clone, PartialEq)]
pub struct PreparedBelief {
    /// Public top-first prefix of the draw pile (`zones.known_top`).
    pub top: Vec<String>,
    /// Sorted hidden draw-pile card copies to be shuffled below `top`.
    pub hidden: Vec<String>,
    /// Public top card of the discard pile (`zones.discard.last()`).
    pub discard_top: Option<String>,
    /// All discard-pile card copies.
    pub discard: Vec<String>,
    /// Concealed potion-deck belief.
    pub potions: PotionBelief,
}

/// Returns whether the publicly known `known.deck` accounts for the player's draw pile
/// in `combat` (`SpireML.Tactical.Belief.accounted?/2`).
pub fn accounted(combat: &Combat, known: &KnownDeck) -> Result<bool, String> {
    let (draw_count, top, hidden) = draw_membership_from_combat(combat, &known.deck)?;
    Ok(hidden.len() + top.len() == draw_count)
}

/// Returns whether the publicly known `known.deck` accounts for the player's draw pile
/// in a public `ModelObservation` JSON value (`SpireML.Tactical.Belief.accounted?/2`).
pub fn accounted_obs(observation: &Value, known: &KnownDeck) -> Result<bool, String> {
    let (draw_count, top, hidden) = draw_membership_from_obs(observation, &known.deck)?;
    Ok(hidden.len() + top.len() == draw_count)
}

/// Prepares a reusable root belief from `combat` and `known` (`SpireML.Tactical.Belief.prepare/4`).
pub fn prepare(combat: &Combat, known: &KnownDeck) -> Result<PreparedBelief, String> {
    let (draw_count, top, hidden) = draw_membership_from_combat(combat, &known.deck)?;
    if hidden.len() + top.len() != draw_count {
        return Err("public deck does not account for the draw pile".to_owned());
    }

    let zones = combat.state.zones(&combat.player)?;
    let discard_top = zones.discard.last().cloned();
    let mut discard = zones.discard.clone();
    discard.sort();
    let potions = potion_belief_from_combat(combat, known.potion_pool.as_deref())?;

    Ok(PreparedBelief {
        top,
        hidden,
        discard_top,
        discard,
        potions,
    })
}

/// Prepares a reusable root belief from `combat`, its public `observation`, and `known`
/// (`SpireML.Tactical.Belief.prepare/4`).
pub fn prepare_obs(
    combat: &Combat,
    observation: &Value,
    known: &KnownDeck,
) -> Result<PreparedBelief, String> {
    let (draw_count, top, hidden) = draw_membership_from_obs(observation, &known.deck)?;
    if hidden.len() + top.len() != draw_count {
        return Err("public deck does not account for the draw pile".to_owned());
    }

    let view = observation_player_zones(observation)?;
    let discard_top = view
        .get("discard_top")
        .and_then(Value::as_str)
        .map(str::to_owned);
    let discard = zone_references(
        view.get("discard")
            .ok_or_else(|| "observation missing zones.discard".to_owned())?,
    )?;
    let potions = potion_belief_from_obs(combat, observation, known.potion_pool.as_deref())?;

    Ok(PreparedBelief {
        top,
        hidden,
        discard_top,
        discard,
        potions,
    })
}

/// Samples a determinized combat state from a precomputed `PreparedBelief`, advancing `rng`
/// in exact parity with `SpireML.Tactical.Belief.sample/3`.
pub fn sample_prepared(
    combat: &Combat,
    belief: &PreparedBelief,
    rng: &mut Rng,
) -> Result<Combat, String> {
    let mut tail = belief.hidden.clone();
    rng.shuffle(&mut tail);

    let mut non_top = belief.discard.clone();
    if let Some(top) = &belief.discard_top {
        if let Some(pos) = non_top.iter().position(|id| id == top) {
            non_top.remove(pos);
        }
    }
    non_top.sort();
    rng.shuffle(&mut non_top);
    let mut discard = non_top;
    if let Some(top) = &belief.discard_top {
        discard.push(top.clone());
    }

    let potion_deck = sample_potions(&belief.potions, rng);
    let seed = rng.next53() as i64;

    let mut next = combat.clone();
    let mut zones = next.state.zones(&next.player)?.clone();
    let mut draw = tail;
    draw.extend(belief.top.iter().rev().cloned());
    zones.draw = draw;
    zones.discard = discard.clone();

    next.state.rng = Rng::new(seed);
    next.state.potion_deck = potion_deck.map(Into::into);
    next.state.put_zones(&next.player.clone(), zones)?;
    reorder_discard_choice(&mut next.state, &next.player, &discard);

    Ok(next)
}

/// Prepares a root belief and samples a determinized `Combat` in one call.
pub fn sample(combat: &Combat, known: &KnownDeck, rng: &mut Rng) -> Result<Combat, String> {
    let belief = prepare(combat, known)?;
    sample_prepared(combat, &belief, rng)
}

fn draw_membership_from_combat(
    combat: &Combat,
    deck: &[String],
) -> Result<(usize, Vec<String>, Vec<String>), String> {
    let zones = combat.state.zones(&combat.player)?;

    let mut visible_elsewhere: BTreeSet<&str> = BTreeSet::new();
    for zone_name in OUTSIDE_DRAW_ZONES {
        for copy in zones.zone(zone_name)? {
            visible_elsewhere.insert(copy.as_str());
        }
    }

    let top = zones.known_top.clone();
    let top_set: BTreeSet<&str> = top.iter().map(String::as_str).collect();

    let mut hidden_set: BTreeSet<String> = BTreeSet::new();
    for copy in deck.iter().chain(zones.known_draw.iter()) {
        if !visible_elsewhere.contains(copy.as_str()) && !top_set.contains(copy.as_str()) {
            hidden_set.insert(copy.clone());
        }
    }

    Ok((zones.draw.len(), top, hidden_set.into_iter().collect()))
}

fn draw_membership_from_obs(
    observation: &Value,
    deck: &[String],
) -> Result<(usize, Vec<String>, Vec<String>), String> {
    let view = observation_player_zones(observation)?;
    let draw_count =
        view.get("draw_count")
            .and_then(Value::as_u64)
            .ok_or_else(|| "observation missing zones.draw_count".to_owned())? as usize;

    let mut visible_elsewhere: BTreeSet<String> = BTreeSet::new();
    for zone_name in OUTSIDE_DRAW_ZONES {
        let zone_val = view
            .get(zone_name)
            .ok_or_else(|| format!("observation missing zones.{zone_name}"))?;
        for copy in zone_references(zone_val)? {
            visible_elsewhere.insert(copy);
        }
    }

    let top = zone_references(
        view.get("known_top")
            .ok_or_else(|| "observation missing zones.known_top".to_owned())?,
    )?;
    let top_set: BTreeSet<&str> = top.iter().map(String::as_str).collect();

    let known_draw = zone_references(
        view.get("known_draw")
            .ok_or_else(|| "observation missing zones.known_draw".to_owned())?,
    )?;

    let mut hidden_set: BTreeSet<String> = BTreeSet::new();
    for copy in deck.iter().chain(known_draw.iter()) {
        if !visible_elsewhere.contains(copy.as_str()) && !top_set.contains(copy.as_str()) {
            hidden_set.insert(copy.clone());
        }
    }

    Ok((draw_count, top, hidden_set.into_iter().collect()))
}

fn observation_player_zones(observation: &Value) -> Result<&Value, String> {
    let player = observation
        .get("player")
        .and_then(Value::as_str)
        .ok_or_else(|| "observation missing player".to_owned())?;
    observation
        .get("state")
        .and_then(|s| s.get("zones"))
        .and_then(|z| z.get(player))
        .ok_or_else(|| format!("observation missing state.zones[{player}]"))
}

fn zone_references(zone: &Value) -> Result<Vec<String>, String> {
    let items = zone
        .get("items")
        .ok_or_else(|| "observation zone missing items".to_owned())?;
    match items {
        Value::Array(arr) => arr
            .iter()
            .map(|v| {
                v.as_str()
                    .map(str::to_owned)
                    .ok_or_else(|| "expected string card copy in zone items".to_owned())
            })
            .collect(),
        Value::Object(map) => Ok(map.keys().cloned().collect()),
        _ => Err("unexpected zone items representation".to_owned()),
    }
}

fn potion_belief_from_combat(
    combat: &Combat,
    potion_pool: Option<&[Potion]>,
) -> Result<PotionBelief, String> {
    let count = combat.state.potion_deck.as_ref().map_or(0, |d| d.len());

    match potion_pool {
        Some(pool) => {
            let mut visible_mechanics: Vec<Value> = Vec::new();
            if let Some(inv) = combat.state.potions.get(&combat.player) {
                for p in &inv.items {
                    visible_mechanics.push(normalize_mechanics(potion_mechanics(p)?));
                }
            }
            if let Some(offers) = combat.state.potion_offers.get(&combat.player) {
                for p in offers {
                    visible_mechanics.push(normalize_mechanics(potion_mechanics(p)?));
                }
            }
            subtract_visible_potions(pool, &visible_mechanics, count)
        }
        None if count == 0 => {
            if combat
                .state
                .potion_deck
                .as_ref()
                .is_some_and(|d| d.is_empty())
            {
                Ok(PotionBelief::Empty)
            } else {
                Ok(PotionBelief::None)
            }
        }
        None => Err("search requires a belief for concealed potions".to_owned()),
    }
}

fn potion_belief_from_obs(
    combat: &Combat,
    observation: &Value,
    potion_pool: Option<&[Potion]>,
) -> Result<PotionBelief, String> {
    let state = observation
        .get("state")
        .ok_or_else(|| "observation missing state".to_owned())?;
    let player = observation
        .get("player")
        .and_then(Value::as_str)
        .ok_or_else(|| "observation missing player".to_owned())?;
    let count = state
        .get("potion_deck_count")
        .and_then(Value::as_u64)
        .ok_or_else(|| "observation missing state.potion_deck_count".to_owned())?
        as usize;

    match potion_pool {
        Some(pool) => {
            let mut visible_mechanics: Vec<Value> = Vec::new();
            if let Some(owned) = state
                .get("potions")
                .and_then(|p| p.get(player))
                .and_then(|p| p.get("items"))
                .and_then(|i| i.get("items"))
                .and_then(Value::as_array)
            {
                visible_mechanics.extend(owned.iter().cloned());
            }
            if let Some(offers) = state
                .get("potion_offers")
                .and_then(|p| p.get(player))
                .and_then(|i| i.get("items"))
                .and_then(Value::as_array)
            {
                visible_mechanics.extend(offers.iter().cloned());
            }
            subtract_visible_potions(pool, &visible_mechanics, count)
        }
        None if count == 0 => {
            if combat
                .state
                .potion_deck
                .as_ref()
                .is_some_and(|d| d.is_empty())
            {
                Ok(PotionBelief::Empty)
            } else {
                Ok(PotionBelief::None)
            }
        }
        None => Err("search requires a belief for concealed potions".to_owned()),
    }
}

fn subtract_visible_potions(
    pool: &[Potion],
    visible_mechanics: &[Value],
    count: usize,
) -> Result<PotionBelief, String> {
    let mut available: Vec<(Potion, Value)> = pool
        .iter()
        .map(|p| Ok((p.clone(), normalize_mechanics(potion_mechanics(p)?))))
        .collect::<Result<Vec<_>, String>>()?;

    for mech in visible_mechanics {
        if let Some(idx) = available.iter().position(|(_, m)| m == mech) {
            available.remove(idx);
        }
    }

    if count > available.len() {
        return Err("potion belief pool is too small".to_owned());
    }

    Ok(PotionBelief::Sample {
        available: available.into_iter().map(|(p, _)| p).collect(),
        count,
    })
}

fn sample_potions(belief: &PotionBelief, rng: &mut Rng) -> Option<Vec<Potion>> {
    match belief {
        PotionBelief::None => None,
        PotionBelief::Empty => Some(Vec::new()),
        PotionBelief::Sample { count: 0, .. } => Some(Vec::new()),
        PotionBelief::Sample { available, count } => {
            let mut sample = available.clone();
            rng.shuffle(&mut sample);
            sample.truncate(*count);
            Some(sample)
        }
    }
}

fn reorder_discard_choice(state: &mut State, player: &str, discard: &[String]) {
    if let Some(choice) = state.pending_choice.as_mut() {
        if let RuntimeRule::Ast(Rule::ChooseCards(spec)) = &choice.spec {
            if spec.zone == "discard" && matches!(&spec.owner, Target::Id(owner) if owner == player)
            {
                let candidates: BTreeSet<&str> = choice
                    .candidates
                    .iter()
                    .filter_map(|c| match c {
                        ChoiceCandidate::Id(id) => Some(id.as_str()),
                        ChoiceCandidate::Index(_) => None,
                    })
                    .collect();
                choice.candidates = discard
                    .iter()
                    .filter(|id| candidates.contains(id.as_str()))
                    .cloned()
                    .map(ChoiceCandidate::Id)
                    .collect();
            }
        }
    }
}
