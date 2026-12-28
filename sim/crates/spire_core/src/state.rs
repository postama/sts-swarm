//! Combat state and per-player card zones (`Spire.State`, `Spire.Zones`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

use crate::ast::RunItemHandoff;
use crate::catalog::{Card, Power};
use crate::rng::Rng;
use crate::types::{
    Actor, ActorRole, CardAttachmentEntry, CardCopyEntry, CardHistoryEntry, CardPlaySnapshot,
    CombatStats, Die, EnemyDieIntent, EnemyLayout, HpLossGuardEntry, Outcome, PendingChoice,
    PlayStackEntry, PotionInventory, PowerEntry, ReactionContinuation, ReactionState, RuntimeRule,
    Shared, Stance, SummonEntry, TurnStats,
};

/// Ordered physical card-copy IDs for one player (`Spire.Zones`).
/// The last item in `draw` is the top of the draw pile.
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct Zones {
    pub draw: Vec<String>,
    pub hand: Vec<String>,
    pub discard: Vec<String>,
    pub exhaust: Vec<String>,
    pub supply: Vec<String>,
    pub playing: Vec<String>,
    pub powers: Vec<String>,
    pub scry: Vec<String>,
    pub attached: Vec<String>,
    pub draw_blocked: bool,
    pub retained: Vec<String>,
    pub retain_grants: Vec<String>,
    pub free_grants: Vec<String>,
    pub cost_discounts: BTreeMap<String, i64>,
    pub known_top: Vec<String>,
    /// Sorted physical copies whose draw-pile membership is public, possibly including the prefix.
    pub known_draw: Vec<String>,
}

impl Zones {
    pub const ALL_ZONES: [&'static str; 9] = [
        "draw", "hand", "discard", "exhaust", "supply", "playing", "powers", "scry", "attached",
    ];

    pub fn new() -> Self {
        Self::default()
    }

    /// Unordered public draw membership below the known top-first prefix.
    pub fn known_draw_tail(&self) -> impl Iterator<Item = &String> {
        self.known_draw
            .iter()
            .filter(|copy| !self.known_top.contains(copy))
    }

    /// Whether public card copies account for every draw slot.
    pub(crate) fn draw_is_accounted(&self) -> bool {
        self.known_top.len() + self.known_draw_tail().count() == self.draw.len()
    }

    /// A shuffle hides the prefix order while preserving the cards it revealed.
    pub(crate) fn forget_draw_order(&mut self) {
        self.known_draw.append(&mut self.known_top);
        self.known_draw.sort();
        self.known_draw.dedup();
    }

    pub fn validate(&mut self) -> Result<(), String> {
        for (copy, &amount) in &self.cost_discounts {
            if copy.is_empty() || !self.hand.contains(copy) || amount <= 0 {
                return Err(
                    "cost discounts require held copies and positive Energy amounts".to_owned(),
                );
            }
        }

        let mut seen = BTreeSet::new();
        for pile in [
            &self.draw,
            &self.hand,
            &self.discard,
            &self.exhaust,
            &self.supply,
            &self.playing,
            &self.powers,
            &self.scry,
            &self.attached,
        ] {
            for id in pile {
                if id.is_empty() || !seen.insert(id.as_str()) {
                    return Err("card-copy IDs must be unique strings across all zones".to_owned());
                }
            }
        }

        let hand_set: BTreeSet<&str> = self.hand.iter().map(String::as_str).collect();
        let draw_set: BTreeSet<&str> = self.draw.iter().map(String::as_str).collect();

        Self::validate_hand_markers(&mut self.retained, &hand_set, "retained")?;
        Self::validate_hand_markers(&mut self.retain_grants, &hand_set, "retain_grants")?;
        Self::validate_hand_markers(&mut self.free_grants, &hand_set, "free_grants")?;

        if self.known_top.len() > self.draw.len()
            || !self
                .known_top
                .iter()
                .zip(self.draw.iter().rev())
                .all(|(a, b)| a == b)
        {
            return Err("known top cards must be the actual top-first draw prefix".to_owned());
        }

        let mut sorted_known_draw = self.known_draw.clone();
        sorted_known_draw.sort();
        sorted_known_draw.dedup();
        if sorted_known_draw != self.known_draw
            || !self
                .known_draw
                .iter()
                .all(|id| draw_set.contains(id.as_str()))
        {
            return Err("known draw contents must be a sorted subset without order".to_owned());
        }

        if self.draw.len() == 1 && self.known_draw.len() == 1 {
            self.known_top.clone_from(&self.known_draw);
        }

        Ok(())
    }

    fn validate_hand_markers(
        markers: &mut Vec<String>,
        hand_set: &BTreeSet<&str>,
        label: &str,
    ) -> Result<(), String> {
        let mut uniq = BTreeSet::new();
        for id in markers.iter() {
            if !hand_set.contains(id.as_str()) || !uniq.insert(id.as_str()) {
                return Err(format!("{label} markers must identify unique hand copies"));
            }
        }
        markers.sort();
        Ok(())
    }

    pub fn zone(&self, name: &str) -> Result<&Vec<String>, String> {
        match name {
            "draw" => Ok(&self.draw),
            "hand" => Ok(&self.hand),
            "discard" => Ok(&self.discard),
            "exhaust" => Ok(&self.exhaust),
            "supply" => Ok(&self.supply),
            "playing" => Ok(&self.playing),
            "powers" => Ok(&self.powers),
            "scry" => Ok(&self.scry),
            "attached" => Ok(&self.attached),
            other => Err(format!("unknown zone: {other}")),
        }
    }

    pub fn zone_mut(&mut self, name: &str) -> Result<&mut Vec<String>, String> {
        match name {
            "draw" => Ok(&mut self.draw),
            "hand" => Ok(&mut self.hand),
            "discard" => Ok(&mut self.discard),
            "exhaust" => Ok(&mut self.exhaust),
            "supply" => Ok(&mut self.supply),
            "playing" => Ok(&mut self.playing),
            "powers" => Ok(&mut self.powers),
            "scry" => Ok(&mut self.scry),
            "attached" => Ok(&mut self.attached),
            other => Err(format!("unknown zone: {other}")),
        }
    }

    /// Leaving hand clears per-copy retention/free/discount memory before entering another zone.
    pub fn remove_hand(&mut self, copy: &str) -> Result<(), String> {
        let pos = self
            .hand
            .iter()
            .position(|c| c == copy)
            .ok_or_else(|| "card copy is not in hand".to_owned())?;
        self.hand.remove(pos);
        self.retained.retain(|c| c != copy);
        self.free_grants.retain(|c| c != copy);
        self.cost_discounts.remove(copy);
        self.retain_grants.retain(|c| c != copy);
        Ok(())
    }

    pub fn contains_any(&self, copy: &str) -> bool {
        self.draw.iter().any(|c| c == copy)
            || self.hand.iter().any(|c| c == copy)
            || self.discard.iter().any(|c| c == copy)
            || self.exhaust.iter().any(|c| c == copy)
            || self.supply.iter().any(|c| c == copy)
            || self.playing.iter().any(|c| c == copy)
            || self.powers.iter().any(|c| c == copy)
            || self.scry.iter().any(|c| c == copy)
            || self.attached.iter().any(|c| c == copy)
    }
}

/// Complete immutable combat state (`Spire.State`, all 39 fields).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct State {
    pub actors: BTreeMap<String, Actor>,
    pub rng: Rng,
    pub enemy_layout: EnemyLayout,
    pub enemy_intents: Shared<BTreeMap<String, RuntimeRule>>,
    pub enemy_die_intents: Shared<BTreeMap<String, Vec<EnemyDieIntent>>>,
    pub summons: BTreeMap<String, SummonEntry>,
    pub summon_pools: BTreeMap<String, Vec<String>>,
    pub next_summon: i64,
    pub death_arrivals: BTreeMap<String, Vec<RuntimeRule>>,
    pub enemy_jumps: BTreeMap<String, usize>,
    pub regrowing: BTreeMap<String, Power>,
    pub escaped: Vec<String>,
    pub card_instances: Shared<BTreeMap<String, Card>>,
    pub card_copies: BTreeMap<String, CardCopyEntry>,
    pub card_play_snapshots: BTreeMap<String, CardPlaySnapshot>,
    pub play_stack: Vec<PlayStackEntry>,
    pub card_history: Vec<CardHistoryEntry>,
    pub card_attachments: BTreeMap<String, CardAttachmentEntry>,
    pub hp_loss_guards: BTreeMap<String, Vec<HpLossGuardEntry>>,
    pub next_card_attachment: i64,
    pub next_card_history: i64,
    pub next_card_instance: i64,
    pub stances: BTreeMap<String, Stance>,
    pub shivs: BTreeMap<String, i64>,
    pub poison: BTreeMap<String, i64>,
    pub zones: BTreeMap<String, Zones>,
    pub reactions: ReactionState,
    pub die: Die,
    pub die_controls: BTreeMap<String, crate::ast::DieControl>,
    pub die_control_uses: BTreeMap<String, i64>,
    pub powers: BTreeMap<String, BTreeMap<String, PowerEntry>>,
    pub potions: BTreeMap<String, PotionInventory>,
    pub potion_deck: Option<Shared<Vec<crate::catalog::Potion>>>,
    pub potion_offers: BTreeMap<String, Vec<crate::catalog::Potion>>,
    pub run_item_request: Option<RunItemHandoff>,
    pub pending_choice: Option<PendingChoice>,
    pub reaction_continuations: Vec<ReactionContinuation>,
    pub turn_stats: BTreeMap<String, TurnStats>,
    pub combat_stats: BTreeMap<String, CombatStats>,
}

impl State {
    pub fn new(mut actors: BTreeMap<String, Actor>, seed: i64) -> Result<Self, String> {
        for (id, actor) in &mut actors {
            if id.is_empty() {
                return Err("actor IDs must be non-empty strings".to_owned());
            }
            actor.validate()?;
        }

        let mut stances = BTreeMap::new();
        let mut shivs = BTreeMap::new();
        for (id, actor) in &actors {
            if actor.role == ActorRole::Player {
                stances.insert(id.clone(), Stance::Neutral);
                shivs.insert(id.clone(), 0);
            }
        }
        let enemy_layout = EnemyLayout::new(&actors);

        Ok(Self {
            actors,
            rng: Rng::new(seed),
            enemy_layout,
            enemy_intents: Shared::default(),
            enemy_die_intents: Shared::default(),
            summons: BTreeMap::new(),
            summon_pools: BTreeMap::new(),
            next_summon: 1,
            death_arrivals: BTreeMap::new(),
            enemy_jumps: BTreeMap::new(),
            regrowing: BTreeMap::new(),
            escaped: Vec::new(),
            card_instances: Shared::default(),
            card_copies: BTreeMap::new(),
            card_play_snapshots: BTreeMap::new(),
            play_stack: Vec::new(),
            card_history: Vec::new(),
            card_attachments: BTreeMap::new(),
            hp_loss_guards: BTreeMap::new(),
            next_card_attachment: 1,
            next_card_history: 1,
            next_card_instance: 1,
            stances,
            shivs,
            poison: BTreeMap::new(),
            zones: BTreeMap::new(),
            reactions: ReactionState::default(),
            die: Die::default(),
            die_controls: BTreeMap::new(),
            die_control_uses: BTreeMap::new(),
            powers: BTreeMap::new(),
            potions: BTreeMap::new(),
            potion_deck: None,
            potion_offers: BTreeMap::new(),
            run_item_request: None,
            pending_choice: None,
            reaction_continuations: Vec::new(),
            turn_stats: BTreeMap::new(),
            combat_stats: BTreeMap::new(),
        })
    }

    pub fn actor(&self, id: &str) -> Result<&Actor, String> {
        self.actors
            .get(id)
            .ok_or_else(|| format!("unknown actor: {id}"))
    }

    #[cfg(test)]
    pub fn actor_mut(&mut self, id: &str) -> Result<&mut Actor, String> {
        self.actors
            .get_mut(id)
            .ok_or_else(|| format!("unknown actor: {id}"))
    }

    pub fn put_actor(&mut self, id: &str, mut actor: Actor) -> Result<(), String> {
        if !self.actors.contains_key(id) {
            return Err(format!("unknown actor: {id}"));
        }
        actor.validate()?;
        let clear_poison = actor.role == ActorRole::Enemy && actor.hp == 0;
        self.actors.insert(id.to_owned(), actor);
        if clear_poison && self.poison.remove(id).is_some() && self.poison.is_empty() {
            self.reactions.triggers.remove("@poison/proc");
        }
        Ok(())
    }

    pub fn zones(&self, id: &str) -> Result<&Zones, String> {
        self.zones
            .get(id)
            .ok_or_else(|| format!("unknown actor zones: {id}"))
    }

    pub fn put_zones(&mut self, id: &str, mut zones: Zones) -> Result<(), String> {
        let _ = self.actor(id)?;
        zones.validate()?;
        if let Some(guards) = self.hp_loss_guards.get_mut(id) {
            guards.retain(|g| zones.powers.contains(&g.card) || zones.playing.contains(&g.card));
            if guards.is_empty() {
                self.hp_loss_guards.remove(id);
            }
        }
        self.zones.insert(id.to_owned(), zones);
        Ok(())
    }

    pub fn stance(&self, owner: &str) -> Result<Stance, String> {
        if self.actor(owner)?.role != ActorRole::Player {
            return Err("only players have stances".to_owned());
        }
        self.stances
            .get(owner)
            .copied()
            .ok_or_else(|| format!("missing stance for player {owner}"))
    }

    pub fn put_stance(&mut self, owner: &str, stance: Stance) -> Result<(), String> {
        let _ = self.stance(owner)?;
        self.stances.insert(owner.to_owned(), stance);
        Ok(())
    }

    pub fn outcome(&self) -> Outcome {
        if self
            .actors
            .values()
            .any(|a| a.role == ActorRole::Player && a.hp == 0)
        {
            Outcome::Lost
        } else if self.death_arrivals.is_empty()
            && !self
                .actors
                .values()
                .any(|a| a.role == ActorRole::Enemy && a.hp > 0)
        {
            Outcome::Won
        } else {
            Outcome::Ongoing
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{State, Zones};
    use crate::types::{Actor, ActorRole, HpLossGuardEntry, Outcome};
    use std::collections::BTreeMap;

    #[test]
    fn zones_validate_promotes_singleton_known_draw_to_known_top() {
        let mut zones = Zones::new();
        zones.draw = vec!["c1".to_owned()];
        zones.known_draw = vec!["c1".to_owned()];
        zones.validate().unwrap();
        assert_eq!(zones.known_top, vec!["c1".to_owned()]);
    }

    #[test]
    fn zones_validate_rejects_duplicate_ids_and_bad_known_top() {
        let mut zones = Zones::new();
        zones.draw = vec!["c1".to_owned()];
        zones.hand = vec!["c1".to_owned()];
        assert!(zones.validate().is_err());

        let mut zones = Zones::new();
        zones.draw = vec!["c1".to_owned(), "c2".to_owned()];
        zones.known_top = vec!["c1".to_owned()]; // c2 is top!
        assert!(zones.validate().is_err());
    }

    #[test]
    fn state_outcome_and_put_actor_put_zones_invariants() {
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 10, 10).unwrap(),
        );
        actors.insert("e".to_owned(), Actor::new(ActorRole::Enemy, 5, 5).unwrap());
        let mut state = State::new(actors, 42).unwrap();
        assert_eq!(state.outcome(), Outcome::Ongoing);

        // Poison cleared when enemy HP drops to 0 via put_actor
        state.poison.insert("e".to_owned(), 3);
        let dead_enemy = Actor::new(ActorRole::Enemy, 0, 5).unwrap();
        state.put_actor("e", dead_enemy).unwrap();
        assert!(state.poison.is_empty());
        assert_eq!(state.outcome(), Outcome::Won);

        // Player HP == 0 => Lost even if enemies also 0
        let dead_player = Actor::new(ActorRole::Player, 0, 10).unwrap();
        state.put_actor("p", dead_player).unwrap();
        assert_eq!(state.outcome(), Outcome::Lost);

        // put_zones prunes stale hp_loss_guards
        state.hp_loss_guards.insert(
            "p".to_owned(),
            vec![HpLossGuardEntry {
                card: "g1".to_owned(),
                remaining: 1,
            }],
        );
        let mut zones = Zones::new();
        zones.discard = vec!["g1".to_owned()];
        state.put_zones("p", zones).unwrap();
        assert!(!state.hp_loss_guards.contains_key("p"));
    }
}
