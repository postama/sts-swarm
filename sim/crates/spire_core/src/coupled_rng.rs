//! Scoped semantic random-event coordinates for paired runs.

use std::cell::RefCell;
use std::collections::BTreeMap;

use crate::catalog::Catalog;
use crate::run::Run;
use crate::run_map::ActRegion;
use crate::state::State;

#[derive(Debug, Clone, PartialEq, Eq)]
struct CouplingState {
    seed: u64,
    region: String,
    current_event: String,
    current_event_occurrence: u64,
    combat_key: u64,
    combat_turn: u64,
    die_roll_index: u64,
    shuffle_index: u64,
    encounter_occurrences: BTreeMap<String, u64>,
    event_occurrences: BTreeMap<String, u64>,
    event_die_rolls: BTreeMap<String, u64>,
    event_rng_indices: BTreeMap<String, u64>,
    misc_indices: BTreeMap<String, u64>,
}

impl CouplingState {
    fn new(seed: u64) -> Self {
        Self {
            seed,
            region: "exordium".to_owned(),
            current_event: String::new(),
            current_event_occurrence: 0,
            combat_key: 0,
            combat_turn: 0,
            die_roll_index: 0,
            shuffle_index: 0,
            encounter_occurrences: BTreeMap::new(),
            event_occurrences: BTreeMap::new(),
            event_die_rolls: BTreeMap::new(),
            event_rng_indices: BTreeMap::new(),
            misc_indices: BTreeMap::new(),
        }
    }
}

thread_local! {
    static ACTIVE: RefCell<Option<CouplingState>> = const { RefCell::new(None) };
}

/// Per-branch semantic state for deliberately coupled random events.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoupledRunContext {
    state: CouplingState,
}

impl CoupledRunContext {
    /// Creates a new coupling context.
    pub fn new(seed: u64) -> Self {
        Self {
            state: CouplingState::new(seed),
        }
    }

    /// Returns the root coupling seed.
    pub const fn seed(&self) -> u64 {
        self.state.seed
    }

    pub(crate) const fn combat_key(&self) -> u64 {
        self.state.combat_key
    }

    pub(crate) fn resume_combat(&mut self, run: &Run) {
        self.state.region = run.region.as_str().to_owned();
        if let Some(combat) = &run.combat {
            self.state.combat_key = derive_seed(
                self.state.seed,
                "combat_continuation",
                &[hash(run.region.as_str()), run.floor as u64],
            );
            self.state.combat_turn = combat.turn as u64;
        }
    }

    /// Derives a domain-separated 64-bit value using SplitMix64 finalization.
    pub fn derive(&self, domain: &str, coordinates: &[u64]) -> u64 {
        derive_seed(self.state.seed, domain, coordinates)
    }

    /// Derives the continuation policy stream.
    pub fn policy_seed(&self, fork: u64) -> u64 {
        self.derive("policy", &[fork])
    }

    /// Derives the continuation MCTS/search stream.
    pub fn search_seed(&self, fork: u64) -> u64 {
        self.derive("search", &[fork])
    }

    /// Installs this branch's state for one real transition and saves updated state on drop.
    pub fn enter(&mut self) -> CoupledRunGuard<'_> {
        let previous = ACTIVE.with(|slot| slot.replace(Some(self.state.clone())));
        CoupledRunGuard {
            context: self,
            previous,
        }
    }
}

/// RAII scope that saves branch-local coordinates and restores the prior thread state.
#[derive(Debug)]
pub struct CoupledRunGuard<'a> {
    context: &'a mut CoupledRunContext,
    previous: Option<CouplingState>,
}

pub(crate) struct CoupledSuspensionGuard(Option<CouplingState>);

impl Drop for CoupledSuspensionGuard {
    fn drop(&mut self) {
        ACTIVE.with(|slot| *slot.borrow_mut() = self.0.take());
    }
}

pub(crate) fn suspend() -> CoupledSuspensionGuard {
    CoupledSuspensionGuard(ACTIVE.with(|slot| slot.replace(None)))
}

impl Drop for CoupledRunGuard<'_> {
    fn drop(&mut self) {
        ACTIVE.with(|slot| {
            if let Some(state) = slot.replace(self.previous.take()) {
                self.context.state = state;
            }
        });
    }
}

#[inline]
fn mix(mut value: u64) -> u64 {
    value = (value ^ (value >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
    value = (value ^ (value >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
    value ^ (value >> 31)
}

fn derive_seed(seed: u64, domain: &str, coordinates: &[u64]) -> u64 {
    let mut value = mix(seed ^ 0x9e37_79b9_7f4a_7c15);
    for byte in domain.bytes() {
        value = mix(value ^ u64::from(byte));
    }
    for coordinate in coordinates {
        value = mix(value ^ mix(*coordinate));
    }
    value
}

pub(crate) fn active_seed() -> Option<u64> {
    ACTIVE.with(|slot| slot.borrow().as_ref().map(|state| state.seed))
}

pub(crate) fn keyed_priority(domain: &str, coordinates: &[u64]) -> Option<u64> {
    ACTIVE.with(|slot| {
        slot.borrow().as_ref().map(|state| {
            let mut coords = Vec::with_capacity(coordinates.len() + 1);
            coords.push(hash(&state.region));
            coords.extend_from_slice(coordinates);
            derive_seed(state.seed, domain, &coords)
        })
    })
}

pub(crate) fn event_random(domain: &str, coordinate: u64) -> Option<f64> {
    event_rng(domain, coordinate).map(|value| {
        let value = mix(value) >> 11;
        value as f64 / ((1u64 << 53) as f64)
    })
}

pub(crate) fn event_rng(domain: &str, coordinate: u64) -> Option<u64> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let scope = format!(
            "{}:{}:{}:{domain}",
            state.region, state.current_event, state.current_event_occurrence
        );
        let seed = state.seed;
        let index = state.event_rng_indices.entry(scope.clone()).or_default();
        let value = derive_seed(seed, domain, &[hash(&scope), coordinate, *index]);
        *index += 1;
        Some(value)
    })
}

pub(crate) fn stable_hash(value: &str) -> u64 {
    hash(value)
}

pub(crate) fn set_region(region: ActRegion) {
    ACTIVE.with(|slot| {
        if let Some(state) = slot.borrow_mut().as_mut() {
            state.region = region.as_str().to_owned();
        }
    });
}

pub(crate) fn set_event_key(key: &str) {
    ACTIVE.with(|slot| {
        if let Some(state) = slot.borrow_mut().as_mut() {
            let scope = format!("{}:{key}", state.region);
            let occurrence = state.event_occurrences.entry(scope).or_default();
            state.current_event_occurrence = *occurrence;
            *occurrence += 1;
            state.current_event = key.to_owned();
        }
    });
}

pub(crate) fn begin_combat(kind: &str) -> Option<u64> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let (scope, index) = if kind == "event" {
            let event = state.current_event.clone();
            let scope = format!("{}:event:{event}", state.region);
            (scope, state.current_event_occurrence)
        } else {
            let scope = format!("{}:{kind}", state.region);
            let occurrence = state
                .encounter_occurrences
                .entry(scope.clone())
                .or_default();
            let index = *occurrence;
            *occurrence += 1;
            (scope, index)
        };
        let key = derive_seed(state.seed, "combat", &[hash(&scope), index]);
        state.combat_key = key;
        state.combat_turn = 0;
        state.die_roll_index = 0;
        state.shuffle_index = 0;
        Some(key)
    })
}

pub(crate) fn set_combat_turn(turn: usize) {
    ACTIVE.with(|slot| {
        if let Some(state) = slot.borrow_mut().as_mut() {
            if state.combat_turn != turn as u64 {
                state.combat_turn = turn as u64;
                state.die_roll_index = 0;
            }
        }
    });
}

pub(crate) fn combat_die_face() -> Option<u8> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let index = state.die_roll_index;
        state.die_roll_index += 1;
        let seed = derive_seed(
            state.seed,
            "combat_die",
            &[state.combat_key, state.combat_turn, index],
        );
        Some(die_face_from_seed(seed))
    })
}

pub(crate) fn next_shuffle_key() -> Option<(u64, u64)> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let index = state.shuffle_index;
        state.shuffle_index += 1;
        Some((state.combat_key, index))
    })
}

pub(crate) fn priority_shuffle(
    cards: &mut Vec<String>,
    catalog: Option<&Catalog>,
    state: &State,
) -> bool {
    let Some((combat_key, shuffle_index)) = next_shuffle_key() else {
        return false;
    };
    let Some(seed) = active_seed() else {
        return false;
    };
    let mut sorted = cards
        .iter()
        .map(|copy| {
            let key = catalog
                .and_then(|catalog| catalog.card_in_state(state, copy).ok())
                .or_else(|| state.card_instances.get(copy))
                .map(|card| card.key.split('+').next().unwrap_or(&card.key).to_owned())
                .unwrap_or_else(|| copy.clone());
            (key, copy.clone())
        })
        .collect::<Vec<_>>();
    sorted.sort();
    let mut occurrences = BTreeMap::<String, u64>::new();
    let mut keyed = sorted
        .into_iter()
        .map(|(key, copy)| {
            let occurrence = occurrences.entry(key.clone()).or_default();
            let priority = derive_seed(
                seed,
                "draw_pile",
                &[combat_key, shuffle_index, hash(&key), *occurrence],
            );
            *occurrence += 1;
            (priority, copy)
        })
        .collect::<Vec<_>>();
    keyed.sort_by_key(|(priority, copy)| (*priority, copy.clone()));
    cards.clear();
    cards.extend(keyed.into_iter().map(|(_, copy)| copy));
    true
}

pub(crate) fn next_misc(domain: &str, coordinate: u64) -> Option<u64> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let scope = format!("{domain}:{coordinate}");
        let index = state.misc_indices.entry(scope).or_default();
        let result =
            mix(state.seed ^ state.combat_key ^ hash(domain) ^ mix(coordinate) ^ mix(*index));
        *index += 1;
        Some(result)
    })
}

pub(crate) fn semantic_shuffle(cards: &mut Vec<String>, domain: &str) -> bool {
    let Some(seed) = active_seed() else {
        return false;
    };
    let combat_key = ACTIVE.with(|slot| slot.borrow().as_ref().map_or(0, |state| state.combat_key));
    let mut keyed = cards
        .iter()
        .cloned()
        .map(|card| {
            let priority = derive_seed(seed, domain, &[combat_key, hash(&card)]);
            (priority, card)
        })
        .collect::<Vec<_>>();
    keyed.sort_by_key(|(priority, card)| (*priority, card.clone()));
    cards.clear();
    cards.extend(keyed.into_iter().map(|(_, card)| card));
    true
}

pub(crate) fn active_event_die() -> Option<u8> {
    ACTIVE.with(|slot| {
        let mut active = slot.borrow_mut();
        let state = active.as_mut()?;
        let scope = format!(
            "{}:{}:{}",
            state.region, state.current_event, state.current_event_occurrence
        );
        let index = state.event_die_rolls.entry(scope.clone()).or_default();
        let seed = derive_seed(
            state.seed,
            "event_die",
            &[hash(&scope), state.current_event_occurrence, *index],
        );
        let face = die_face_from_seed(seed);
        *index += 1;
        Some(face)
    })
}

fn die_face_from_seed(seed: u64) -> u8 {
    let mut rng = crate::rng::Rng::from_state(seed);
    ((rng.random() * 6.0) as u8) + 1
}

fn hash(value: &str) -> u64 {
    value.bytes().fold(0xcbf2_9ce4_8422_2325, |hash, byte| {
        mix(hash ^ u64::from(byte))
    })
}

/// Pre-deals any missing act encounter and event decks before branches are cloned.
pub fn prepare_coupled_fork_run(run: &mut Run, seed: u64) -> Result<CoupledRunContext, String> {
    let mut prepared_run = run.clone();
    let regions = [ActRegion::Exordium, ActRegion::City, ActRegion::Beyond];
    for region in regions {
        let mut prepared = prepared_run.clone();
        prepared.region = region;
        prepared.rng = crate::rng::Rng::from_state(
            CoupledRunContext::new(seed).derive("encounters", &[hash(region.as_str())]),
        );
        prepared = prepared.deal_encounters()?;
        prepared_run
            .encounter_decks
            .insert(region, prepared.encounter_decks[&region].clone());
        let mut event_run = prepared_run.clone();
        event_run.region = region;
        event_run.rng = crate::rng::Rng::from_state(
            CoupledRunContext::new(seed).derive("events", &[hash(region.as_str())]),
        );
        event_run = event_run.deal_events()?;
        prepared_run
            .event_decks
            .insert(region, event_run.event_decks[&region].clone());
    }
    *run = prepared_run;
    let mut context = CoupledRunContext::new(seed);
    context.state.region = run.region.as_str().to_owned();
    Ok(context)
}

#[cfg(test)]
mod tests {
    use super::{
        active_event_die, active_seed, begin_combat, combat_die_face, priority_shuffle,
        semantic_shuffle, set_combat_turn, set_event_key, set_region, CoupledRunContext,
    };
    use crate::run_map::ActRegion;
    use crate::state::State;

    #[test]
    fn guard_saves_branch_state_and_restores_nested_scope() {
        let mut context = CoupledRunContext::new(12);
        {
            let _guard = context.enter();
            assert_eq!(active_seed(), Some(12));
        }
        assert_eq!(active_seed(), None);
    }

    #[test]
    fn seeds_use_independent_avalanched_domains() {
        let context = CoupledRunContext::new(8);
        assert_ne!(context.policy_seed(0), context.policy_seed(1));
        assert_ne!(context.policy_seed(1), context.search_seed(1));
    }

    #[test]
    fn combat_die_turn_coordinates_ignore_prior_rerolls() {
        fn faces(with_reroll: bool) -> (u8, u8) {
            let mut context = CoupledRunContext::new(88);
            let _guard = context.enter();
            begin_combat("combat");
            set_combat_turn(1);
            let first = combat_die_face().unwrap();
            if with_reroll {
                let _ = combat_die_face();
            }
            set_combat_turn(2);
            (first, combat_die_face().unwrap())
        }
        assert_eq!(faces(false), faces(true));
    }

    #[test]
    fn combat_die_coordinates_ignore_deck_size_and_reshuffle_timing() {
        fn turn_two(deck_size: usize, shuffle_on_turn: usize) -> u8 {
            let mut context = CoupledRunContext::new(918);
            let _guard = context.enter();
            begin_combat("combat");
            set_combat_turn(1);
            let mut cards = (0..deck_size)
                .map(|index| format!("card/{index}"))
                .collect();
            if shuffle_on_turn == 1 {
                semantic_shuffle(&mut cards, "pile");
            }
            let _ = combat_die_face();
            set_combat_turn(2);
            if shuffle_on_turn == 2 {
                semantic_shuffle(&mut cards, "pile");
            }
            combat_die_face().unwrap()
        }
        assert_eq!(turn_two(11, 1), turn_two(10, 2));
    }

    #[test]
    fn event_die_faces_use_event_coordinates() {
        fn face() -> u8 {
            let mut context = CoupledRunContext::new(700);
            let _guard = context.enter();
            set_region(ActRegion::City);
            set_event_key("BGTestEvent");
            active_event_die().unwrap()
        }
        assert_eq!(face(), face());
    }

    #[test]
    fn event_combat_identity_uses_current_event_key() {
        fn key(event: &str) -> u64 {
            let mut context = CoupledRunContext::new(701);
            let _guard = context.enter();
            set_region(ActRegion::City);
            set_event_key(event);
            begin_combat("event").unwrap()
        }
        assert_eq!(key("BGTestEvent"), key("BGTestEvent"));
        assert_ne!(key("BGTestEvent"), key("BGOtherEvent"));
    }

    #[test]
    fn shared_cards_keep_relative_priority_and_seed_changes_permutation() {
        fn shuffle(seed: u64, mut cards: Vec<String>) -> Vec<String> {
            let mut context = CoupledRunContext::new(seed);
            let _guard = context.enter();
            begin_combat("combat");
            priority_shuffle(
                &mut cards,
                None,
                &State::new(std::collections::BTreeMap::new(), 0).unwrap(),
            );
            cards
        }
        let shared = ["s0", "s1", "s2", "s3", "s4"].map(str::to_owned);
        let left = shuffle(4, shared.into());
        let right = shuffle(
            4,
            vec![
                "new0".into(),
                "s0".into(),
                "new1".into(),
                "s1".into(),
                "s2".into(),
                "s3".into(),
                "s4".into(),
            ],
        );
        let shared_right = right
            .into_iter()
            .filter(|card| card.starts_with('s'))
            .collect::<Vec<_>>();
        assert_eq!(left, shared_right);
        let other_seed = shuffle(5, ["s0", "s1", "s2", "s3", "s4"].map(str::to_owned).into());
        assert_ne!(left, other_seed);
    }
}
