//! Combat belief determinization for hidden draw/discard/potion state,
//! matching `SpireML.Tactical.Belief` (`ml/portable/tactical/belief.ex`).

use serde_json::Value;

use crate::catalog::Potion;
use crate::mechanics::potion_mechanics;
use crate::model_observation::mechanics as normalize_mechanics;
use crate::rng::Rng;
use crate::types::Combat;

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

/// Whether the public prefix and unordered membership account for all draw slots.
pub fn accounted(combat: &Combat) -> Result<bool, String> {
    Ok(combat.state.zones(&combat.player)?.draw_is_accounted())
}

/// Prepares a reusable root belief from public pile membership.
pub fn prepare(combat: &Combat, potion_pool: Option<&[Potion]>) -> Result<PreparedBelief, String> {
    let zones = combat.state.zones(&combat.player)?;
    if !zones.draw_is_accounted() {
        return Err("public deck does not account for the draw pile".to_owned());
    }

    let mut discard = zones.discard.clone();
    discard.sort();
    Ok(PreparedBelief {
        top: zones.known_top.clone(),
        hidden: zones.known_draw_tail().cloned().collect(),
        discard_top: zones.discard.last().cloned(),
        discard,
        potions: potion_belief_from_combat(combat, potion_pool)?,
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
    zones.discard = discard;

    next.state.rng = Rng::new(seed);
    next.state.potion_deck = potion_deck.map(Into::into);
    next.state.put_zones(&next.player.clone(), zones)?;

    Ok(next)
}

/// Prepares a root belief and samples a determinized `Combat` in one call.
#[cfg(test)]
pub fn sample(
    combat: &Combat,
    potion_pool: Option<&[Potion]>,
    rng: &mut Rng,
) -> Result<Combat, String> {
    let belief = prepare(combat, potion_pool)?;
    sample_prepared(combat, &belief, rng)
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
