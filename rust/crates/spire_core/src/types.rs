//! Core combat domain types matching Elixir `:spire` structs and invariants.

use std::collections::{BTreeMap, BTreeSet};
use std::ops::{Deref, DerefMut};
use std::sync::Arc;

use serde::{Deserialize, Deserializer, Serialize, Serializer};

pub use crate::ast::{
    CardCopy, CardHistory, CardReplay, FinishCard, FinishScry, Poison, RuntimeRule,
};
use crate::ast::{Condition, DieControl, Trigger};
use crate::catalog::{
    Card, Catalog, EncounterReward, EnemyDefinition, EnemyPattern, Potion, Power,
};
use crate::state::State;

/// Participant role (`Spire.Actor`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActorRole {
    Player,
    Enemy,
}

/// Enemy traits (`Spire.Actor.enemy_traits/0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EnemyTrait {
    GuardedAlly,
}

/// Player orb board variant (`Spire.Actor`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrbBoard {
    Defect,
    Prismatic,
}

impl OrbBoard {
    pub const fn initial_slots(self) -> usize {
        match self {
            Self::Defect => 3,
            Self::Prismatic => 2,
        }
    }
}

/// Orb types sorted alphabetically (`:dark < :frost < :lightning`), matching Elixir `Enum.sort/1`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrbType {
    Dark,
    Frost,
    Lightning,
}

/// Player stances (`Spire.Stance`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Stance {
    Neutral,
    Calm,
    Wrath,
}

impl Stance {
    pub const fn hit_bonus(self) -> i64 {
        match self {
            Self::Wrath => 1,
            Self::Neutral | Self::Calm => 0,
        }
    }

    pub const fn exit_energy(self) -> i64 {
        match self {
            Self::Calm => 2,
            Self::Neutral | Self::Wrath => 0,
        }
    }

    pub const fn end_turn_damage(self) -> i64 {
        match self {
            Self::Wrath => 1,
            Self::Neutral | Self::Calm => 0,
        }
    }
}

/// Combat outcome (`Spire.State.outcome/1`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Outcome {
    Ongoing,
    Won,
    Lost,
}

/// Bounded combat status caps (`Spire.Status`).
pub struct Status;

impl Status {
    pub const STRENGTH_CAP: i64 = 8;
    pub const WEAK_CAP: i64 = 3;
    pub const VULNERABLE_CAP: i64 = 3;

    pub fn cap(resource: &str) -> Result<i64, String> {
        match resource {
            "strength" => Ok(Self::STRENGTH_CAP),
            "weak" => Ok(Self::WEAK_CAP),
            "vulnerable" => Ok(Self::VULNERABLE_CAP),
            other => Err(format!("unknown bounded status resource: {other}")),
        }
    }
}

/// Resource-bearing combat participant (`Spire.Actor`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct Actor {
    pub role: ActorRole,
    pub hp: i64,
    pub max_hp: i64,
    pub enemy_traits: Vec<EnemyTrait>,
    pub block: i64,
    pub energy: i64,
    pub gold: i64,
    pub strength: i64,
    pub weak: i64,
    pub vulnerable: i64,
    pub miracles: i64,
    pub orb_board: Option<OrbBoard>,
    pub orb_slots: usize,
    pub orbs: Vec<OrbType>,
    pub hp_lost_this_turn: i64,
    pub hp_loss_cap_remaining: Option<i64>,
}

impl Actor {
    pub const PLAYER_BLOCK_CAP: i64 = 20;
    pub const ENERGY_CAP: i64 = 6;
    pub const MIRACLE_CAP: i64 = 5;
    pub const GOLD_CAP: i64 = 70;

    pub fn new(role: ActorRole, hp: i64, max_hp: i64) -> Result<Self, String> {
        Self::with_orb_board(role, hp, max_hp, None)
    }

    pub fn with_orb_board(
        role: ActorRole,
        hp: i64,
        max_hp: i64,
        orb_board: Option<OrbBoard>,
    ) -> Result<Self, String> {
        let orb_slots = orb_board.map_or(0, OrbBoard::initial_slots);
        let mut actor = Self {
            role,
            hp,
            max_hp,
            enemy_traits: Vec::new(),
            block: 0,
            energy: 0,
            gold: 0,
            strength: 0,
            weak: 0,
            vulnerable: 0,
            miracles: 0,
            orb_board,
            orb_slots,
            orbs: Vec::new(),
            hp_lost_this_turn: 0,
            hp_loss_cap_remaining: None,
        };
        actor.validate()?;
        Ok(actor)
    }

    pub fn validate(&mut self) -> Result<(), String> {
        if self.max_hp <= 0 || self.hp < 0 || self.hp > self.max_hp {
            return Err("invalid actor HP bounds".to_owned());
        }
        let mut sorted_traits = self.enemy_traits.clone();
        sorted_traits.sort();
        sorted_traits.dedup();
        if sorted_traits != self.enemy_traits {
            return Err("enemy_traits must be sorted and unique".to_owned());
        }
        if self.role == ActorRole::Player && !self.enemy_traits.is_empty() {
            return Err("player cannot have enemy_traits".to_owned());
        }
        if self.block < 0 || (self.role == ActorRole::Player && self.block > Self::PLAYER_BLOCK_CAP)
        {
            return Err("invalid actor block".to_owned());
        }
        if !(0..=Self::ENERGY_CAP).contains(&self.energy) {
            return Err("invalid actor energy".to_owned());
        }
        if !(0..=Self::GOLD_CAP).contains(&self.gold)
            || (self.role != ActorRole::Player && self.gold != 0)
        {
            return Err("invalid actor gold".to_owned());
        }
        if !(0..=Status::STRENGTH_CAP).contains(&self.strength)
            || !(0..=Status::WEAK_CAP).contains(&self.weak)
            || !(0..=Status::VULNERABLE_CAP).contains(&self.vulnerable)
        {
            return Err("invalid actor status tokens".to_owned());
        }
        if !(0..=Self::MIRACLE_CAP).contains(&self.miracles) {
            return Err("invalid actor miracles".to_owned());
        }
        if self.orbs.len() > self.orb_slots {
            return Err("orbs exceed orb_slots".to_owned());
        }
        if self.hp_lost_this_turn < 0 {
            return Err("invalid hp_lost_this_turn".to_owned());
        }
        if let Some(cap) = self.hp_loss_cap_remaining {
            if cap < 0 {
                return Err("invalid hp_loss_cap_remaining".to_owned());
            }
        }
        if self.role != ActorRole::Player
            && (self.miracles != 0
                || self.orb_board.is_some()
                || self.orb_slots != 0
                || self.hp_lost_this_turn != 0
                || self.hp_loss_cap_remaining.is_some())
        {
            return Err("enemy cannot hold player-only fields".to_owned());
        }

        self.orbs.sort();
        Ok(())
    }

    /// Consumes the player's current loss budget before recording actual HP changes.
    pub fn lose_hp(&mut self, amount: i64) -> Result<i64, String> {
        if amount < 0 {
            return Err("HP loss amount must be non-negative".to_owned());
        }
        let mut lost = self.hp.min(amount);
        if let Some(cap) = self.hp_loss_cap_remaining {
            lost = lost.min(cap);
        }
        self.hp -= lost;
        if self.role == ActorRole::Player {
            self.hp_lost_this_turn += lost;
            if let Some(cap) = &mut self.hp_loss_cap_remaining {
                *cap -= lost;
            }
        }
        Ok(lost)
    }

    /// Clears combat tokens on a newly defeated enemy. Returns `(block, strength, weak, vulnerable)`.
    pub fn finish_hp_change(&mut self, old_hp: i64) -> (i64, i64, i64, i64) {
        if self.role == ActorRole::Enemy && old_hp > 0 && self.hp == 0 {
            let cleared = (self.block, self.strength, self.weak, self.vulnerable);
            self.block = 0;
            self.strength = 0;
            self.weak = 0;
            self.vulnerable = 0;
            cleared
        } else {
            (0, 0, 0, 0)
        }
    }
}

/// Card play action (`Spire.Action`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct Action {
    pub copy: String,
    pub target: Option<String>,
    pub x_energy: Option<i64>,
}

impl Action {
    pub fn play_card(
        copy: impl Into<String>,
        target: Option<String>,
        x_energy: Option<i64>,
    ) -> Result<Self, String> {
        if let Some(x) = x_energy {
            if x < 0 {
                return Err("x_energy must be non-negative".to_owned());
            }
        }
        Ok(Self {
            copy: copy.into(),
            target,
            x_energy,
        })
    }
}

/// Target payload for `:choose_enemy` (`String` when mandatory, `[String]` or `[]` when optional).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ChooseEnemyTarget {
    Single(String),
    Optional(Vec<String>),
}

/// All legal/steppable combat actions (`Spire.Combat`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum CombatAction {
    EndTurn,
    LockDie,
    FaceRow(usize),
    DieControl { id: String, choice: Option<i64> },
    Reaction(u64),
    DiscardPotion(usize),
    SkipPotionOffer(usize),
    ClaimPotionOffer(usize),
    UsePotion(usize),
    UseMiracle,
    Discard(String),
    ChooseCards(Vec<String>),
    ChooseScryDiscards(Vec<String>),
    ChooseShivOverflow(Vec<String>),
    UseShiv(String),
    UseRelic(String),
    ActivatePower(String),
    ChooseOption(usize),
    ChoosePlayer(String),
    ChooseEnemy(ChooseEnemyTarget),
    Play(Action),
}

/// Shared six-sided round die (`Spire.Die`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct Die {
    pub initial: Option<i64>,
    pub face: Option<i64>,
    pub locked: bool,
    pub pending: Option<String>,
}

impl Die {
    pub fn validate(&self) -> Result<(), String> {
        let valid_pending = match &self.pending {
            None => true,
            Some(_) => !self.locked && self.face != self.initial,
        };
        let valid_faces = match (self.initial, self.face) {
            (None, None) => !self.locked,
            (Some(i), Some(f)) => (1..=6).contains(&i) && (1..=6).contains(&f),
            _ => false,
        };
        if valid_pending && valid_faces {
            Ok(())
        } else {
            Err("invalid shared die state".to_owned())
        }
    }
}

/// Per-actor turn counters (`Spire.TurnStats`, 11 nonnegative fields).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub struct TurnStats {
    pub cards_played: i64,
    pub attacks_played: i64,
    pub skills_played: i64,
    pub powers_played: i64,
    pub manual_discards: i64,
    pub discard_actions: i64,
    pub cards_exhausted: i64,
    pub cards_drawn: i64,
    pub hits_dealt: i64,
    pub stance_changes: i64,
    pub leftover_block: i64,
}

impl TurnStats {
    pub fn validate(&self) -> Result<(), String> {
        let vals = [
            self.cards_played,
            self.attacks_played,
            self.skills_played,
            self.powers_played,
            self.manual_discards,
            self.discard_actions,
            self.cards_exhausted,
            self.cards_drawn,
            self.hits_dealt,
            self.stance_changes,
            self.leftover_block,
        ];
        if vals.iter().all(|&v| v >= 0) {
            Ok(())
        } else {
            Err("turn counters must be nonnegative integers".to_owned())
        }
    }

    pub fn field(&self, name: &str) -> Result<i64, String> {
        match name {
            "cards_played" => Ok(self.cards_played),
            "attacks_played" => Ok(self.attacks_played),
            "skills_played" => Ok(self.skills_played),
            "powers_played" => Ok(self.powers_played),
            "manual_discards" => Ok(self.manual_discards),
            "discard_actions" => Ok(self.discard_actions),
            "cards_exhausted" => Ok(self.cards_exhausted),
            "cards_drawn" => Ok(self.cards_drawn),
            "hits_dealt" => Ok(self.hits_dealt),
            "stance_changes" => Ok(self.stance_changes),
            "leftover_block" => Ok(self.leftover_block),
            other => Err(format!("invalid turn counter reference: {other}")),
        }
    }
}

/// Combat-lifetime resource history (`Spire.CombatStats`, 3 nonnegative fields).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub struct CombatStats {
    pub hp_lost: i64,
    pub rounds_started: i64,
    pub shuffles: i64,
}

impl CombatStats {
    pub fn validate(&self) -> Result<(), String> {
        if self.hp_lost >= 0 && self.rounds_started >= 0 && self.shuffles >= 0 {
            Ok(())
        } else {
            Err("combat history values must be nonnegative integers".to_owned())
        }
    }

    pub fn field(&self, name: &str) -> Result<i64, String> {
        match name {
            "hp_lost" => Ok(self.hp_lost),
            "rounds_started" => Ok(self.rounds_started),
            "shuffles" => Ok(self.shuffles),
            other => Err(format!("invalid combat resource reference: {other}")),
        }
    }
}

/// Public enemy row membership and shared bosses (`Spire.EnemyLayout`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub struct EnemyLayout {
    pub rows: BTreeMap<String, usize>,
    pub bosses: Vec<String>,
    pub player_rows: BTreeMap<String, usize>,
}

impl EnemyLayout {
    pub fn new(actors: &BTreeMap<String, Actor>) -> Self {
        let rows = actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy)
            .map(|(id, _)| (id.clone(), 0))
            .collect();
        Self {
            rows,
            bosses: Vec::new(),
            player_rows: BTreeMap::new(),
        }
    }

    pub fn validate(&self, actors: &BTreeMap<String, Actor>) -> Result<(), String> {
        let enemies: BTreeSet<&str> = actors
            .iter()
            .filter(|(_, a)| a.role == ActorRole::Enemy)
            .map(|(id, _)| id.as_str())
            .collect();
        let row_keys: BTreeSet<&str> = self.rows.keys().map(String::as_str).collect();
        if row_keys != enemies {
            return Err("enemy layout rows must cover exactly the enemy actors".to_owned());
        }
        for id in self.player_rows.keys() {
            match actors.get(id) {
                Some(a) if a.role == ActorRole::Player => {}
                _ => return Err("player_rows keys must be player actors".to_owned()),
            }
        }
        let mut sorted_bosses = self.bosses.clone();
        sorted_bosses.sort();
        sorted_bosses.dedup();
        if sorted_bosses != self.bosses
            || !self.bosses.iter().all(|id| enemies.contains(id.as_str()))
        {
            return Err("bosses must be sorted unique enemy actor IDs".to_owned());
        }
        Ok(())
    }

    pub fn row(&self, enemy: &str) -> Result<usize, String> {
        self.rows
            .get(enemy)
            .copied()
            .ok_or_else(|| format!("enemy {enemy} missing from enemy_layout"))
    }

    /// Living enemies affected by a row effect, including all living Bosses, sorted by ID.
    pub fn members(&self, actors: &BTreeMap<String, Actor>, row: usize) -> Vec<String> {
        self.rows
            .iter()
            .filter(|(id, assigned)| {
                actors.get(*id).is_some_and(|a| a.hp > 0)
                    && (**assigned == row || self.bosses.iter().any(|b| b == *id))
            })
            .map(|(id, _)| id.clone())
            .collect()
    }

    /// Derives action order from rows and placement, with delayed moves and then Bosses.
    pub fn action_order<F>(&self, placement: &[String], mut acts_last: F) -> Vec<String>
    where
        F: FnMut(&str) -> bool,
    {
        let mut keyed: Vec<(bool, bool, usize, String)> = placement
            .iter()
            .map(|id| {
                let is_boss = self.bosses.iter().any(|b| b == id);
                let key = if is_boss {
                    (true, false, 0)
                } else {
                    (
                        false,
                        acts_last(id),
                        self.rows.get(id).copied().unwrap_or(0),
                    )
                };
                (key.0, key.1, key.2, id.clone())
            })
            .collect();
        keyed.sort_by_key(|(is_boss, delayed, row, _)| (*is_boss, *delayed, *row));
        keyed.into_iter().map(|(_, _, _, id)| id).collect()
    }
}

/// Pending deferred reaction entry inside `ReactionState`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PendingReaction {
    pub id: u64,
    pub batch: u64,
    pub trigger: String,
    pub body: RuntimeRule,
    pub condition: Condition,
}

/// Generic copy-on-write `Arc` wrapper with transparent `serde` serialization.
#[derive(Debug, PartialEq, Eq, Default)]
pub struct Shared<T>(Arc<T>);

impl<T> Shared<T> {
    #[inline]
    pub fn new(value: T) -> Self {
        Self(Arc::new(value))
    }

    #[inline]
    pub fn as_arc(&self) -> &Arc<T> {
        &self.0
    }
}

impl<T: Clone> Shared<T> {
    #[inline]
    pub fn make_mut(&mut self) -> &mut T {
        Arc::make_mut(&mut self.0)
    }
}

impl<T> Clone for Shared<T> {
    #[inline]
    fn clone(&self) -> Self {
        Self(Arc::clone(&self.0))
    }
}

impl<T> From<T> for Shared<T> {
    #[inline]
    fn from(value: T) -> Self {
        Self::new(value)
    }
}

impl<T> Deref for Shared<T> {
    type Target = T;

    #[inline]
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl<T: Clone> DerefMut for Shared<T> {
    #[inline]
    fn deref_mut(&mut self) -> &mut Self::Target {
        Arc::make_mut(&mut self.0)
    }
}

impl<T> AsRef<T> for Shared<T> {
    #[inline]
    fn as_ref(&self) -> &T {
        &self.0
    }
}

impl<'a, K, V> IntoIterator for &'a Shared<BTreeMap<K, V>> {
    type Item = (&'a K, &'a V);
    type IntoIter = std::collections::btree_map::Iter<'a, K, V>;

    #[inline]
    fn into_iter(self) -> Self::IntoIter {
        self.0.iter()
    }
}

impl<K: Ord, V> FromIterator<(K, V)> for Shared<BTreeMap<K, V>> {
    fn from_iter<T: IntoIterator<Item = (K, V)>>(iter: T) -> Self {
        Self::new(iter.into_iter().collect())
    }
}

impl<T: Serialize> Serialize for Shared<T> {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        self.0.as_ref().serialize(serializer)
    }
}

impl<'de, T: Deserialize<'de>> Deserialize<'de> for Shared<T> {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        T::deserialize(deserializer).map(Self::new)
    }
}

/// Deferred-reaction state (`Spire.ReactionState`).
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct ReactionState {
    pub triggers: Shared<BTreeMap<String, Trigger>>,
    pub pending: Vec<PendingReaction>,
    pub turn_uses: BTreeMap<String, i64>,
    pub combat_uses: BTreeMap<String, i64>,
    pub next_id: u64,
    pub next_batch: u64,
    pub one_shots: Vec<String>,
    pub next_schedule: u64,
}

/// Candidate item inside `PendingChoice.candidates` (string ID or option index).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ChoiceCandidate {
    Id(String),
    Index(usize),
}

/// Card completion metadata attached to `PendingChoice.completion`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CardCompletion {
    pub owner: String,
    pub copy: String,
    pub card: Card,
}

/// Suspended player decision snapshot (`Spire.PendingChoice`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PendingChoice {
    pub spec: RuntimeRule,
    pub minimum: usize,
    pub maximum: usize,
    pub candidates: Vec<ChoiceCandidate>,
    pub continuation: Vec<RuntimeRule>,
    pub completion: Option<CardCompletion>,
    pub catalog: Option<Catalog>,
    pub ethereal: bool,
}

/// Reaction continuation frame (`state.reaction_continuations`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReactionContinuation {
    pub body: RuntimeRule,
    pub combat: bool,
    pub catalog: Option<Catalog>,
}

/// Die-intent group entry (`state.enemy_die_intents`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EnemyDieIntent {
    pub faces: Vec<i64>,
    pub body: RuntimeRule,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SummonPlacement {
    Left,
    Right,
}

/// Active summoned enemy metadata (`state.summons`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SummonEntry {
    pub definition: EnemyDefinition,
    pub owner: String,
    pub group: Option<String>,
    pub placement: SummonPlacement,
    pub index: i64,
}

/// Active card copy lineage (`state.card_copies`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CardCopyEntry {
    pub owner: String,
    pub source: Option<String>,
    pub history: Option<i64>,
}

/// Active card play snapshot (`state.card_play_snapshots`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CardPlaySnapshot {
    pub owner: String,
    pub card: Card,
    pub x_energy: i64,
    pub entered: bool,
    pub fixed_zero: bool,
}

/// Active card/attack window on `state.play_stack`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlayStackEntry {
    pub owner: String,
    pub copy: Option<String>,
    pub kind: String,
    pub retaliations: BTreeMap<String, i64>,
}

/// Completed card-body history entry (`state.card_history`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CardHistoryEntry {
    pub id: i64,
    pub owner: String,
    pub source: Option<String>,
    pub card: Card,
    pub x_energy: i64,
    pub fixed_zero: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AttachmentPhase {
    Reserved,
    Attached,
    Released,
}

/// Card attachment entry (`state.card_attachments`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CardAttachmentEntry {
    pub id: i64,
    pub owner: String,
    pub target: String,
    pub phase: AttachmentPhase,
    pub power: Power,
    pub damage: i64,
}

/// HP-loss guard entry (`state.hp_loss_guards`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct HpLossGuardEntry {
    pub card: String,
    pub remaining: i64,
}

/// Installed Power stacks + definition (`state.powers`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PowerEntry {
    pub definition: Shared<Power>,
    pub stacks: i64,
}

/// Owned potion copies and capacity (`Spire.PotionInventory`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PotionInventory {
    pub limit: usize,
    pub items: Vec<Potion>,
}

impl Default for PotionInventory {
    fn default() -> Self {
        Self {
            limit: 3,
            items: Vec::new(),
        }
    }
}

impl PotionInventory {
    pub fn new(items: Vec<Potion>, limit: usize) -> Result<Self, String> {
        if (limit != 2 && limit != 3) || items.len() > limit {
            return Err("invalid potion inventory".to_owned());
        }
        Ok(Self { limit, items })
    }

    pub fn for_ascension(items: Vec<Potion>, ascension: u8) -> Result<Self, String> {
        let limit = if ascension >= 4 { 2 } else { 3 };
        Self::new(items, limit)
    }
}

/// All 20 `Spire.Combat` phases (`@phases`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CombatPhase {
    Setup,
    StartTurn,
    Draw,
    Roll,
    DieModify,
    DieLock,
    IntentEffects,
    StartWindow,
    Facing,
    ChooseFacing,
    Play,
    Discard,
    EnemyReset,
    EnemyNext,
    EnemyBody,
    EnemyAfter,
    EnemyExpiry,
    CombatEnd,
    Won,
    Lost,
}

impl CombatPhase {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Setup => "setup",
            Self::StartTurn => "start_turn",
            Self::Draw => "draw",
            Self::Roll => "roll",
            Self::DieModify => "die_modify",
            Self::DieLock => "die_lock",
            Self::IntentEffects => "intent_effects",
            Self::StartWindow => "start_window",
            Self::Facing => "facing",
            Self::ChooseFacing => "choose_facing",
            Self::Play => "play",
            Self::Discard => "discard",
            Self::EnemyReset => "enemy_reset",
            Self::EnemyNext => "enemy_next",
            Self::EnemyBody => "enemy_body",
            Self::EnemyAfter => "enemy_after",
            Self::EnemyExpiry => "enemy_expiry",
            Self::CombatEnd => "combat_end",
            Self::Won => "won",
            Self::Lost => "lost",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EnemySelectionKind {
    Script,
    Die,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct EnemyTrackSelection {
    pub kind: EnemySelectionKind,
    pub index: usize,
}

/// Enemy action track (`Spire.EnemyTrack`).
#[derive(Debug, Clone, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub struct EnemyTrack {
    pub turns_taken: usize,
    pub forced_index: Option<usize>,
    pub selection: Option<EnemyTrackSelection>,
}

/// Reference-counted enemy pattern map so `Combat::clone()` is O(1) for enemy rules.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct SharedEnemyRules(Arc<BTreeMap<String, EnemyPattern>>);

impl SharedEnemyRules {
    pub fn new(map: BTreeMap<String, EnemyPattern>) -> Self {
        Self(Arc::new(map))
    }

    pub fn make_mut(&mut self) -> &mut BTreeMap<String, EnemyPattern> {
        Arc::make_mut(&mut self.0)
    }
}

impl Deref for SharedEnemyRules {
    type Target = BTreeMap<String, EnemyPattern>;

    #[inline]
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl DerefMut for SharedEnemyRules {
    #[inline]
    fn deref_mut(&mut self) -> &mut Self::Target {
        Arc::make_mut(&mut self.0)
    }
}

impl<'a> IntoIterator for &'a SharedEnemyRules {
    type Item = (&'a String, &'a EnemyPattern);
    type IntoIter = std::collections::btree_map::Iter<'a, String, EnemyPattern>;

    fn into_iter(self) -> Self::IntoIter {
        self.0.iter()
    }
}

impl Serialize for SharedEnemyRules {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        self.0.as_ref().serialize(serializer)
    }
}

impl<'de> Deserialize<'de> for SharedEnemyRules {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        BTreeMap::<String, EnemyPattern>::deserialize(deserializer).map(Self::new)
    }
}

/// Top-level `Spire.Combat` data shell (18 fields, matching `sim/lib/spire/combat.ex`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Combat {
    pub state: State,
    pub catalog: Catalog,
    pub player: String,
    pub enemy_order: Vec<String>,
    pub enemy_rules: SharedEnemyRules,
    pub acting_enemy: Option<String>,
    pub encounter_reward: Option<EncounterReward>,
    pub run_encounter: Option<i64>,
    pub phase: CombatPhase,
    pub turn: usize,
    pub hand_size: usize,
    pub energy_per_turn: i64,
    pub remaining_enemies: Vec<String>,
    pub enemy_tracks: BTreeMap<String, EnemyTrack>,
    pub pending_intents: Vec<String>,
    pub end_protected: Vec<String>,
    pub ethereal_reactions: Vec<u64>,
    pub wrath_end_pending: bool,
}

pub fn validate_die_control(control: &DieControl) -> Result<(), String> {
    if !matches!(control.mode.as_str(), "adjust" | "reroll" | "select") || control.max_uses <= 0 {
        return Err("invalid die control".to_owned());
    }
    let valid_delta = if control.mode == "adjust" {
        control.delta == -1 || control.delta == 1
    } else {
        control.delta == 0
    };
    if !valid_delta {
        return Err("invalid die control delta".to_owned());
    }
    Ok(())
}
