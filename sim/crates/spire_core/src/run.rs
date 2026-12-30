//! Solo run scheduler and state machine matching `Spire.Run` (`sim/lib/spire/run.ex`).
//!
//! Coordinates map traversal, Neow opening, encounters, rewards, merchant visits,
//! events, act transitions, ascension rules (A0–A13), Act 4 / Ending unlock,
//! observation projections, and preview boundaries.

use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::ast::{Effect, EffectTarget, Quantity, Rule, Target};
use crate::card_play::{CardAbilitiesOps, CardSupplyOps};
#[cfg(test)]
use crate::catalog::Card;
use crate::catalog::{BoardGameCatalog, Catalog, EnemyDefinition, RunEventOption};
use crate::combat::CombatTransition;
use crate::enemies::EnemyPoolOps;
use crate::merchant::{Merchant, ShopAction, ShopSource};
use crate::neow::Neow;
use crate::rng::Rng;
use crate::run_decks::{Character, DealOptions, RunDecks};
use crate::run_encounter_deck::{EncounterCategory, RunEncounterDeck};
use crate::run_event::{EncounterCategoryShort, EventAction, EventAdvance, RunEventState};
#[cfg(test)]
use crate::run_items::RunItemsOptions;
use crate::run_items::{RunEncounter, RunItemAction, RunItems, RunQueueItem};
use crate::run_map::{ActRegion, RoomKind, RunMap};
use crate::run_rewards::{RewardAction, RewardClaim, RewardKind, RunRewards};
#[cfg(test)]
use crate::state::State;
use crate::subsystems::PotionInventoryOps;
#[cfg(test)]
use crate::types::Actor;
use crate::types::{ActorRole, Combat, CombatAction, CombatPhase, OrbBoard, PotionInventory};

/// Run lifecycle phase (`Spire.Run` `@phases`, all 13 phases).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RunPhase {
    Entry,
    Encounter,
    Room,
    Travel,
    BossDefeated,
    Combat,
    Lost,
    Won,
    EventEntry,
    Event,
    EventCombat,
    OpeningStart,
    OpeningChoice,
}

impl RunPhase {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Entry => "entry",
            Self::Encounter => "encounter",
            Self::Room => "room",
            Self::Travel => "travel",
            Self::BossDefeated => "boss_defeated",
            Self::Combat => "combat",
            Self::Lost => "lost",
            Self::Won => "won",
            Self::EventEntry => "event_entry",
            Self::Event => "event",
            Self::EventCombat => "event_combat",
            Self::OpeningStart => "opening_start",
            Self::OpeningChoice => "opening_choice",
        }
    }
}

/// Act 4 unlock keys (`Spire.Run` `@act_keys`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActKey {
    Emerald,
    Ruby,
    Sapphire,
}

impl ActKey {
    pub const ALL: [Self; 3] = [Self::Ruby, Self::Sapphire, Self::Emerald];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Ruby => "ruby",
            Self::Sapphire => "sapphire",
            Self::Emerald => "emerald",
        }
    }
}

/// Active encounter provenance tracked across combat start and finish.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ActiveEncounterKind {
    First,
    Combat,
    Elite,
    Boss,
    Event,
}

impl ActiveEncounterKind {
    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "first" => Ok(Self::First),
            "combat" => Ok(Self::Combat),
            "elite" => Ok(Self::Elite),
            "boss" => Ok(Self::Boss),
            "event" => Ok(Self::Event),
            other => Err(format!("unknown active encounter kind: {other}")),
        }
    }
}

/// All player actions in `Spire.Run`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RunAction {
    ActivateRelic(String),
    Recall,
    ClaimSapphire,
    Neow(String),
    Event(EventAction),
    Shop(ShopAction),
    Item(RunItemAction),
    Reward(RewardAction),
    EnterRoom(String),
    IgnorePath(String, String),
    FinishRoom,
    EndRun,
    AdvanceRegion,
    Rest,
    Smith(String),
    BeginCombat,
    Combat(CombatAction),
    OpenCombatItem,
    CombatItem(RunItemAction),
    ResumeCombatItem,
    FinishCombat,
}

/// Configuration for `Run::board_game`.
#[derive(Debug, Clone, Default)]
pub struct BoardGameOptions {
    pub seed: i64,
    pub event_seed: Option<i64>,
    pub ascension: u8,
    pub act_four_unlocked: bool,
    pub claw_pack_count: usize,
    pub colorless_unlocked: bool,
    pub neow: Option<bool>,
    pub act_keys: Vec<ActKey>,
    pub encounter_decks: BTreeMap<ActRegion, RunEncounterDeck>,
    pub event_decks: crate::types::Shared<BTreeMap<ActRegion, Vec<String>>>,
}

/// Configuration for `Run::new`.
#[derive(Debug, Clone, Default)]
pub struct RunOptions {
    pub character: Option<Character>,
    pub seed: i64,
    pub ascension: u8,
    pub act_four_unlocked: bool,
    pub colorless_unlocked: Option<bool>,
    pub act_keys: Vec<ActKey>,
    pub neow: bool,
    pub encounter_decks: BTreeMap<ActRegion, RunEncounterDeck>,
    pub event_decks: crate::types::Shared<BTreeMap<ActRegion, Vec<String>>>,
}

/// Resource delta event emitted by `Run::preview_transition` (`resource_changes/2`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunTraceEvent {
    pub op: String,
    pub resource: String,
    pub before: Value,
    pub after: Value,
}

/// Result of `Run::preview_transition`.
#[derive(Debug, Clone, PartialEq)]
pub enum RunTransition {
    Combat {
        transition: Box<CombatTransition>,
    },
    RunResolved {
        run: Box<Run>,
        trace: Vec<RunTraceEvent>,
    },
    RunBlocked {
        run: Box<Run>,
        boundary: &'static str,
        trace: Vec<RunTraceEvent>,
    },
}

/// Solo board-game run engine (`Spire.Run`, all 24 domain fields + optional catalog handle).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Run {
    pub items: RunItems,
    pub maps: crate::types::Shared<BTreeMap<ActRegion, RunMap>>,
    pub rng: Rng,
    pub position: Option<String>,
    pub combat: Option<Combat>,
    pub active_encounter: Option<(ActiveEncounterKind, String)>,
    pub shop: Option<Merchant>,
    pub event: Option<RunEventState>,
    pub event_encounter: Option<RunEventOption>,
    pub opening: Option<RunEventState>,
    pub character: Option<Character>,
    pub floor: i64,
    pub event_decks: crate::types::Shared<BTreeMap<ActRegion, Vec<String>>>,
    pub colorless_unlocked: bool,
    pub region: ActRegion,
    pub maps_revealed: Vec<String>,
    pub phase: RunPhase,
    pub ascension: u8,
    pub bosses_defeated: i64,
    pub act_keys: Vec<ActKey>,
    pub act_four_unlocked: bool,
    pub rewards: RunRewards,
    pub encounter_decks: crate::types::Shared<BTreeMap<ActRegion, RunEncounterDeck>>,
    pub enemy_pools: crate::types::Shared<BTreeMap<String, Vec<String>>>,
    #[serde(skip)]
    pub catalog: Option<Arc<BoardGameCatalog>>,
}

impl PartialEq for Run {
    fn eq(&self, other: &Self) -> bool {
        self.items == other.items
            && self.maps == other.maps
            && self.rng == other.rng
            && self.position == other.position
            && self.combat == other.combat
            && self.active_encounter == other.active_encounter
            && self.shop == other.shop
            && self.event == other.event
            && self.event_encounter == other.event_encounter
            && self.opening == other.opening
            && self.character == other.character
            && self.floor == other.floor
            && self.event_decks == other.event_decks
            && self.colorless_unlocked == other.colorless_unlocked
            && self.region == other.region
            && self.maps_revealed == other.maps_revealed
            && self.phase == other.phase
            && self.ascension == other.ascension
            && self.bosses_defeated == other.bosses_defeated
            && self.act_keys == other.act_keys
            && self.act_four_unlocked == other.act_four_unlocked
            && self.rewards == other.rewards
            && self.encounter_decks == other.encounter_decks
            && self.enemy_pools == other.enemy_pools
    }
}

impl Run {
    fn require_catalog(&self) -> Result<&BoardGameCatalog, String> {
        self.catalog
            .as_deref()
            .ok_or_else(|| "run catalog is required for this operation".to_owned())
    }

    /// Generates Act I–III maps for `seed` matching `Spire.Content.BoardGame.Maps.generate/1`.
    pub fn generate_maps(
        catalog: &BoardGameCatalog,
        seed: i64,
    ) -> Result<BTreeMap<ActRegion, RunMap>, String> {
        Ok(RunMap::generate(catalog, Rng::new(seed))?.maps)
    }

    /// Builds starter `RunItems` (starter deck cards, player HP/orb board, potion slots) for `character`.
    #[inline(never)]
    #[cfg(test)]
    pub fn starter_items(
        catalog: &BoardGameCatalog,
        character: Character,
        options: RunItemsOptions,
    ) -> Result<RunItems, String> {
        let cfg = character.starter_config();
        let mut defs: BTreeMap<String, Card> = BTreeMap::new();
        let mut copies: BTreeMap<String, String> = BTreeMap::new();
        let mut deck: Vec<String> = Vec::new();
        let mut idx = 1usize;

        for (card_key, count) in cfg.starter_cards {
            let card = catalog
                .card(card_key)
                .ok_or_else(|| format!("unknown starter card: {card_key}"))?;
            defs.insert(card.key.clone(), card.clone());
            for _ in 0..*count {
                let copy = format!("c{idx}");
                idx += 1;
                copies.insert(copy.clone(), card.key.clone());
                deck.push(copy);
            }
        }

        let card_catalog = Catalog::new(defs.into_values().collect(), copies)?;
        let mut player =
            Actor::with_orb_board(ActorRole::Player, cfg.max_hp, cfg.max_hp, cfg.orb_board)?;
        player.orb_slots = cfg.orb_slots as usize;

        let mut actors = BTreeMap::new();
        actors.insert("player".to_owned(), player);
        let state = State::new(actors, 0)?;
        let state = PotionInventoryOps::put(
            state,
            "player",
            PotionInventory::for_ascension(Vec::new(), 0)?,
        )?;
        RunItems::new(state, "player", card_catalog, deck, options)
    }

    /// Starts a seeded solo board-game run from a prepared `RunItems`, `maps`, and `character`
    /// (`Spire.Run.board_game/4`).
    #[inline(never)]
    pub fn board_game(
        catalog: Arc<BoardGameCatalog>,
        mut items: RunItems,
        maps: BTreeMap<ActRegion, RunMap>,
        character: Character,
        options: BoardGameOptions,
    ) -> Result<Self, String> {
        let inventory = PotionInventoryOps::get(&items.state, &items.owner);
        let deal_opts = DealOptions {
            claw_pack_count: options.claw_pack_count,
            colorless_unlocked: options.colorless_unlocked,
            owned_relics: items
                .owned_relics()
                .into_iter()
                .map(|r| r.key.clone())
                .collect(),
            owned_potions: inventory.items.iter().map(|p| p.key.clone()).collect(),
        };
        let dealt = RunDecks::deal(&catalog, character, options.seed as u64, deal_opts)?;
        if items.state.potion_deck.is_none() {
            items.state = PotionInventoryOps::put_deck(items.state, dealt.potions);
        }
        let mut seed_rng = Rng::new(options.seed);
        let default_event_seed = seed_rng.next53() as i64;
        items.state.rng = Rng::new(options.event_seed.unwrap_or(default_event_seed));

        // Merge dealt decks with caller-supplied items.decks (caller wins on overlap).
        let mut merged_decks = dealt.decks;
        for (k, v) in items.decks.iter() {
            merged_decks.insert(k.clone(), v.clone());
        }
        items.decks = merged_decks.into();

        if character == Character::Defect {
            let mut actor = items.state.actor(&items.owner)?.clone();
            actor.orb_board = Some(OrbBoard::Defect);
            actor.orb_slots = 3;
            items.state.put_actor(&items.owner, actor)?;
        }

        let starter_relic = character.starter_config().starter_relic;
        for key in [starter_relic, "BoardGame:BGTheDieRelic"] {
            if !items.relics.contains_key(key) {
                let relic = catalog
                    .relic(key)
                    .ok_or_else(|| format!("unknown starter relic: {key}"))?
                    .clone();
                items.equip(relic, None)?;
            }
        }

        items.resolve_effects(vec![RunQueueItem::Effect(Effect {
            op: "gain_gold".to_owned(),
            target: EffectTarget::Target(Target::Id(items.owner.clone())),
            amount: Quantity::literal("gold", 2),
            source: None,
        })])?;

        Self::new(
            catalog,
            items,
            maps,
            RunOptions {
                character: Some(character),
                seed: options.seed,
                ascension: options.ascension,
                act_four_unlocked: options.act_four_unlocked,
                colorless_unlocked: Some(options.colorless_unlocked),
                act_keys: options.act_keys,
                neow: options.neow.unwrap_or(true),
                encounter_decks: options.encounter_decks,
                event_decks: options.event_decks,
            },
        )
    }

    /// Convenience seeded constructor that generates `starter_items` and Act I–III `maps` from `seed`.
    #[cfg(test)]
    pub fn board_game_seeded(
        catalog: Arc<BoardGameCatalog>,
        character: Character,
        options: BoardGameOptions,
    ) -> Result<Self, String> {
        let items = Self::starter_items(&catalog, character, RunItemsOptions::default())?;
        let maps = Self::generate_maps(&catalog, options.seed)?;
        Self::board_game(catalog, items, maps, character, options)
    }

    /// Constructs and initializes a `Run` from `items`, `maps`, and `options` (`Spire.Run.new/3`).
    #[inline(never)]
    pub fn new(
        catalog: Arc<BoardGameCatalog>,
        mut items: RunItems,
        mut maps: BTreeMap<ActRegion, RunMap>,
        options: RunOptions,
    ) -> Result<Self, String> {
        if options.ascension > 13 || !maps.contains_key(&ActRegion::Exordium) {
            return Err("invalid run options or maps".to_owned());
        }
        for map in maps.values() {
            map.validate()?;
        }

        let mut act_keys = options.act_keys;
        act_keys.sort();
        act_keys.dedup();

        if options.act_four_unlocked {
            maps.insert(
                ActRegion::Ending,
                RunMap::ending(i64::from(options.ascension))?,
            );
        } else {
            maps.remove(&ActRegion::Ending);
        }

        let mut rng = Rng::new(options.seed);
        if let Some(ch) = options.character {
            rng = RunDecks::add_foreign(&catalog, &mut items.decks, ch, rng)?;
        }

        let colorless_unlocked = options
            .colorless_unlocked
            .unwrap_or_else(|| !items.decks.get("colorless").is_none_or(Vec::is_empty));

        let mut run = Self {
            items,
            maps: maps.into(),
            rng,
            position: None,
            combat: None,
            active_encounter: None,
            shop: None,
            event: None,
            event_encounter: None,
            opening: None,
            character: options.character,
            floor: 0,
            event_decks: options.event_decks.into(),
            colorless_unlocked,
            region: ActRegion::Exordium,
            maps_revealed: Vec::new(),
            phase: RunPhase::Entry,
            ascension: options.ascension,
            bosses_defeated: 0,
            act_keys,
            act_four_unlocked: options.act_four_unlocked,
            rewards: RunRewards::default(),
            encounter_decks: options.encounter_decks.into(),
            enemy_pools: crate::types::Shared::default(),
            catalog: Some(catalog),
        };

        run = run.prepare_map()?;
        run = run.apply_ascension_start()?;
        run = run.deal_encounters()?;
        run = run.deal_events()?;
        run = run.start_opening(options.neow)?;
        run.validate()?;
        Ok(run)
    }

    /// Validates all run invariants matching `Spire.Codec.decode_run/1` & `Spire.Run.new/3`.
    #[inline(never)]
    pub fn validate(&self) -> Result<(), String> {
        if self.ascension > 13 || self.floor < 0 || self.bosses_defeated < 0 {
            return Err("invalid run ascension, floor, or boss count".to_owned());
        }
        let mut sorted_keys = self.act_keys.clone();
        sorted_keys.sort();
        sorted_keys.dedup();
        if sorted_keys != self.act_keys {
            return Err("invalid act keys".to_owned());
        }
        for map in self.maps.values() {
            map.validate()?;
        }
        let map = self
            .maps
            .get(&self.region)
            .ok_or_else(|| "missing current region map".to_owned())?;
        if let Some(pos) = &self.position {
            if !map.rooms.contains_key(pos) {
                return Err("run position outside current map".to_owned());
            }
        }
        if !self.maps_revealed.iter().all(|k| map.rooms.contains_key(k)) {
            return Err("maps_revealed contains unknown room".to_owned());
        }
        if (self.phase == RunPhase::Combat) != self.combat.is_some() {
            return Err("combat phase and combat struct disagree".to_owned());
        }
        if self.phase == RunPhase::OpeningChoice && self.opening.is_none() {
            return Err("opening_choice phase missing opening payload".to_owned());
        }
        if self.phase == RunPhase::Event && self.event.is_none() {
            return Err("event phase missing event payload".to_owned());
        }
        if self.phase == RunPhase::EventCombat && self.event_encounter.is_none() {
            return Err("event_combat phase missing event_encounter payload".to_owned());
        }
        if self.phase == RunPhase::Encounter && self.active_encounter.is_none() {
            return Err("encounter phase missing active_encounter payload".to_owned());
        }
        if let Some(combat) = &self.combat {
            combat.validate()?;
        }
        validate_run_items(&self.items)?;
        Ok(())
    }

    fn current_map(&self) -> Result<&RunMap, String> {
        self.maps
            .get(&self.region)
            .ok_or_else(|| format!("missing map for region {}", self.region.as_str()))
    }

    fn current_room(&self) -> Result<Option<RoomKind>, String> {
        match &self.position {
            None => Ok(None),
            Some(pos) => Ok(Some(self.current_map()?.room(pos)?.kind)),
        }
    }

    /// Returns all currently legal `RunAction`s in exact `Spire.Run.legal_actions/1` order.
    #[inline(never)]
    pub fn legal_actions(&self) -> Result<Vec<RunAction>, String> {
        match self.phase {
            RunPhase::Lost | RunPhase::Won => Ok(Vec::new()),
            RunPhase::Combat => {
                let combat = self
                    .combat
                    .as_ref()
                    .ok_or_else(|| "combat phase missing active combat".to_owned())?;
                if self.items.combat_item.is_some() {
                    let mut out: Vec<RunAction> = self
                        .items
                        .combat_item_actions(combat)?
                        .into_iter()
                        .map(RunAction::CombatItem)
                        .collect();
                    if self.items.settled()
                        && combat.state.pending_choice.is_none()
                        && combat.state.reactions.pending.is_empty()
                    {
                        out.push(RunAction::ResumeCombatItem);
                    }
                    return Ok(out);
                }
                if combat.state.run_item_request.is_some() {
                    return Ok(vec![RunAction::OpenCombatItem]);
                }
                if matches!(combat.phase, CombatPhase::Won | CombatPhase::Lost) {
                    let actions: Vec<RunAction> = combat
                        .legal_actions()?
                        .into_iter()
                        .map(RunAction::Combat)
                        .collect();
                    if combat.state.pending_choice.is_some()
                        || !combat.state.reactions.pending.is_empty()
                        || !combat.state.reaction_continuations.is_empty()
                    {
                        return Ok(actions);
                    }
                    let mut out = Vec::with_capacity(actions.len() + 1);
                    out.push(RunAction::FinishCombat);
                    out.extend(actions);
                    return Ok(out);
                }
                Ok(combat
                    .legal_actions()?
                    .into_iter()
                    .map(RunAction::Combat)
                    .collect())
            }
            _ => {
                let mut item_actions: Vec<RunAction> = self
                    .items
                    .legal_actions()?
                    .into_iter()
                    .map(RunAction::Item)
                    .collect();
                item_actions.extend(self.manual_actions());

                if !self.items.settled() {
                    return Ok(item_actions);
                }
                if !self.rewards.empty() {
                    let mut out = self.sapphire_actions();
                    out.extend(
                        self.rewards
                            .legal_actions(&self.items)?
                            .into_iter()
                            .map(RunAction::Reward),
                    );
                    out.extend(item_actions);
                    return Ok(out);
                }
                if let Some(shop) = &self.shop {
                    let mut out: Vec<RunAction> = shop
                        .legal_actions(&self.items, i64::from(self.ascension))?
                        .into_iter()
                        .map(RunAction::Shop)
                        .collect();
                    out.extend(item_actions);
                    return Ok(out);
                }
                let mut out = self.room_actions()?;
                out.extend(item_actions);
                Ok(out)
            }
        }
    }

    /// Checks whether `action` is currently legal (`action in legal_actions(run)`).
    pub fn is_legal_action(&self, action: &RunAction) -> Result<bool, String> {
        Ok(self.legal_actions()?.contains(action))
    }

    fn manual_actions(&self) -> Vec<RunAction> {
        let locked = self
            .event
            .as_ref()
            .is_some_and(|e| e.definition.locks_relic_activation);
        if self.items.settled() && !locked {
            self.items
                .active_relics()
                .into_iter()
                .map(RunAction::ActivateRelic)
                .collect()
        } else {
            Vec::new()
        }
    }

    fn room_actions(&self) -> Result<Vec<RunAction>, String> {
        match self.phase {
            RunPhase::OpeningChoice => {
                let opening = self
                    .opening
                    .as_ref()
                    .ok_or_else(|| "opening_choice phase missing opening event".to_owned())?;
                Ok(opening
                    .actions(&self.items, self.character)?
                    .into_iter()
                    .map(|a| RunAction::Neow(a.key))
                    .collect())
            }
            RunPhase::Event => {
                let event = self
                    .event
                    .as_ref()
                    .ok_or_else(|| "event phase missing event".to_owned())?;
                let actions = event.actions(&self.items, self.character)?;
                if actions.is_empty() {
                    Ok(vec![RunAction::FinishRoom])
                } else {
                    Ok(actions.into_iter().map(RunAction::Event).collect())
                }
            }
            RunPhase::EventCombat => Ok(vec![RunAction::BeginCombat]),
            RunPhase::Entry => Ok(vec![RunAction::EnterRoom(
                self.current_map()?.start.clone(),
            )]),
            RunPhase::Encounter => {
                if self.encounter_keys()?.is_empty() {
                    Ok(Vec::new())
                } else {
                    Ok(vec![RunAction::BeginCombat])
                }
            }
            RunPhase::Room => {
                if self.current_room()? == Some(RoomKind::Campfire) {
                    self.campfire_actions()
                } else {
                    Ok(vec![RunAction::FinishRoom])
                }
            }
            RunPhase::Travel => {
                let map = self.current_map()?;
                let pos = self
                    .position
                    .as_deref()
                    .ok_or_else(|| "travel phase missing position".to_owned())?;
                let paths = map.exits(pos);
                let mut moves: Vec<RunAction> =
                    paths.iter().cloned().map(RunAction::EnterRoom).collect();
                let next_row = map.room(pos)?.row + 1;
                if !paths.is_empty() {
                    let above = map.above(pos);
                    for key in &self.items.order {
                        if !self.items.can_ignore_path(key) {
                            continue;
                        }
                        for target in &above {
                            if !paths.contains(target) && map.room(target)?.row == next_row {
                                moves.push(RunAction::IgnorePath(key.clone(), target.clone()));
                            }
                        }
                    }
                }
                Ok(moves)
            }
            RunPhase::BossDefeated => {
                let next = self.region.next();
                let may_enter = match next {
                    Some(ActRegion::City) | Some(ActRegion::Beyond) => true,
                    Some(ActRegion::Ending) => {
                        self.act_four_unlocked
                            && ActKey::ALL.iter().all(|k| self.act_keys.contains(k))
                    }
                    _ => false,
                };
                let mut out = vec![RunAction::EndRun];
                if let Some(region) = next {
                    if may_enter && self.maps.contains_key(&region) {
                        out.push(RunAction::AdvanceRegion);
                    }
                }
                Ok(out)
            }
            RunPhase::OpeningStart
            | RunPhase::EventEntry
            | RunPhase::Combat
            | RunPhase::Won
            | RunPhase::Lost => Ok(Vec::new()),
        }
    }

    fn campfire_actions(&self) -> Result<Vec<RunAction>, String> {
        let mut actions = Vec::new();
        if !self.items.policy("block_rest") {
            actions.push(RunAction::Rest);
        }
        if !self.items.policy("block_smith") {
            for copy in &self.items.deck {
                if self
                    .items
                    .catalog
                    .card_in_state(&self.items.state, copy)?
                    .upgrade
                    .is_some()
                {
                    actions.push(RunAction::Smith(copy.clone()));
                }
            }
        }
        if self.act_four_unlocked && !self.act_keys.contains(&ActKey::Ruby) {
            actions.push(RunAction::Recall);
        }
        if actions.is_empty() {
            Ok(vec![RunAction::FinishRoom])
        } else {
            Ok(actions)
        }
    }

    fn sapphire_actions(&self) -> Vec<RunAction> {
        let in_sapphire_room = self
            .current_room()
            .ok()
            .flatten()
            .is_some_and(|r| matches!(r, RoomKind::Elite | RoomKind::Treasure));
        if self.act_four_unlocked
            && in_sapphire_room
            && !self.act_keys.contains(&ActKey::Sapphire)
            && self.rewards.available(RewardKind::Relic)
        {
            vec![RunAction::ClaimSapphire]
        } else {
            Vec::new()
        }
    }

    /// Executes one legal `RunAction` and settles opening/events/defeat (`Spire.Run.step/2`).
    #[inline(never)]
    pub fn step(self, action: &RunAction) -> Result<Self, String> {
        let legal = self.is_legal_action(action)?;
        if !legal {
            return Err("illegal run action".to_owned());
        }
        self.step_legal(action)
    }

    #[inline(never)]
    fn step_legal(self, action: &RunAction) -> Result<Self, String> {
        let mut updated = self.apply_action(action)?;
        updated = updated.settle_event()?;
        updated = updated.settle_opening()?;
        if updated.phase != RunPhase::Combat
            && updated.items.state.actor(&updated.items.owner)?.hp == 0
        {
            updated.phase = RunPhase::Lost;
        }
        Ok(updated)
    }

    /// Previews one legal `RunAction` up to its private transition boundary
    /// (`Spire.Run.preview_transition/2`).
    #[inline(never)]
    pub fn preview_transition(self, action: &RunAction) -> Result<RunTransition, String> {
        let _suspended = crate::coupled_rng::suspend();
        if !self.is_legal_action(action)? {
            return Err("illegal run action".to_owned());
        }
        match action {
            RunAction::Combat(ca) => {
                let combat = self
                    .combat
                    .ok_or_else(|| "combat action requires active combat".to_owned())?;
                let transition = combat.preview_transition(ca)?;
                Ok(RunTransition::Combat {
                    transition: Box::new(transition),
                })
            }
            _ => match self.preview_boundary(action)? {
                None => {
                    let before_items = self.items.clone();
                    let next = self.step_legal(action)?;
                    let trace = resource_changes(&before_items, &next.items)?;
                    Ok(RunTransition::RunResolved {
                        run: Box::new(next),
                        trace,
                    })
                }
                Some(boundary) => Ok(RunTransition::RunBlocked {
                    run: Box::new(self),
                    boundary,
                    trace: Vec::new(),
                }),
            },
        }
    }

    fn preview_boundary(&self, action: &RunAction) -> Result<Option<&'static str>, String> {
        match action {
            RunAction::EnterRoom(room) | RunAction::IgnorePath(_, room) => {
                self.room_preview_boundary(room)
            }
            RunAction::Recall
            | RunAction::FinishRoom
            | RunAction::EndRun
            | RunAction::ClaimSapphire
            | RunAction::Smith(_) => Ok(None),
            RunAction::Reward(ra) => match ra {
                RewardAction::DiscardForReward(_)
                | RewardAction::ClaimGoldReward
                | RewardAction::ClaimBonusPotion(_)
                | RewardAction::SkipBonusPotion(_) => Ok(None),
                RewardAction::ClaimReward(RewardKind::Potion, RewardClaim::Take) => Ok(None),
                RewardAction::ClaimReward(
                    RewardKind::Upgrade,
                    RewardClaim::Item(RunItemAction::ChooseRunCards(_)),
                ) => Ok(None),
                RewardAction::ClaimReward(
                    kind @ (RewardKind::Normal | RewardKind::UpgradedNormal | RewardKind::Rare),
                    RewardClaim::Item(RunItemAction::ClaimRunReward(_)),
                ) => Ok(self.reward_close_boundary(*kind)),
                RewardAction::ClaimReward(RewardKind::Relic | RewardKind::Boss, _) => {
                    Ok(Some("relic_acquisition"))
                }
                RewardAction::ClaimReward(_, _) => Ok(Some("run_resolution")),
                RewardAction::SkipReward(kind) => Ok(self.reward_close_boundary(*kind)),
                RewardAction::RevealReward(_) => Ok(Some("reward_reveal")),
            },
            RunAction::BeginCombat => Ok(Some("encounter_setup")),
            RunAction::AdvanceRegion => Ok(Some("act_setup")),
            RunAction::Shop(sa) => match sa {
                ShopAction::BuyShopItem(index) => {
                    let shop = self
                        .shop
                        .as_ref()
                        .ok_or_else(|| "shop action requires open merchant".to_owned())?;
                    let offer = shop
                        .stock
                        .get(*index)
                        .ok_or_else(|| "shop offer index out of range".to_owned())?;
                    if offer.source == ShopSource::Relic {
                        Ok(Some("relic_acquisition"))
                    } else {
                        Ok(None)
                    }
                }
                ShopAction::ShopRemove(copy) => {
                    let card = self.items.catalog.card_in_state(&self.items.state, copy)?;
                    if card.on_master_deck_remove.is_some() {
                        Ok(Some("card_removal_effect"))
                    } else {
                        Ok(None)
                    }
                }
                _ => Ok(None),
            },
            RunAction::Rest => {
                let has_non_trivial_hook = self.items.owned_relics().into_iter().any(|relic| {
                    relic.run_hooks.iter().any(|hook| {
                        hook.event == "rest"
                            && hook.effects.iter().any(|eff| {
                                let op = match eff {
                                    Rule::RunItemEffect(e) => e.op.as_str(),
                                    Rule::Effect(e) => e.op.as_str(),
                                    _ => "",
                                };
                                !matches!(op, "heal" | "remove_cards")
                            })
                    })
                });
                if has_non_trivial_hook {
                    Ok(Some("rest_hook"))
                } else {
                    Ok(None)
                }
            }
            RunAction::Event(ev) if ev.payment.is_none() => {
                let event = self
                    .event
                    .as_ref()
                    .ok_or_else(|| "event action requires active event".to_owned())?;
                let option = event
                    .definition
                    .options
                    .iter()
                    .find(|o| o.key == ev.key && Some(o.stage.as_str()) == event.stage.as_deref())
                    .ok_or_else(|| format!("unknown event option {}", ev.key))?;
                let immediate = [
                    "heal",
                    "heal_full",
                    "lose_hp",
                    "damage",
                    "gain_gold",
                    "lose_gold",
                    "lose_all_gold",
                    "upgrade_cards",
                    "upgrade_first",
                ];
                if event.skip_option.as_deref() == Some(ev.key.as_str())
                    || option.opens_shop
                    || option
                        .effects
                        .iter()
                        .any(|e| !immediate.contains(&e.op.as_str()))
                {
                    Ok(Some("event_resolution"))
                } else {
                    Ok(None)
                }
            }
            _ => Ok(Some("run_resolution")),
        }
    }

    fn reward_close_boundary(&self, kind: RewardKind) -> Option<&'static str> {
        match self.rewards.revealed.get(&kind) {
            Some(crate::run_rewards::RevealedReward::Offer(
                crate::run_items::RunItemPending::Pack { packs, .. },
            )) if *packs > 1 => Some("reward_reveal"),
            Some(_) if !self.items.queue.is_empty() => Some("reward_reveal"),
            _ => None,
        }
    }

    fn room_preview_boundary(&self, key: &str) -> Result<Option<&'static str>, String> {
        match self.current_map()?.room(key)?.kind {
            RoomKind::Shop => Ok(Some("merchant_stock")),
            RoomKind::Event => Ok(Some("event_reveal")),
            _ => Ok(None),
        }
    }

    #[inline(never)]
    fn apply_action(self, action: &RunAction) -> Result<Self, String> {
        match action {
            RunAction::ActivateRelic(_)
            | RunAction::Recall
            | RunAction::ClaimSapphire
            | RunAction::Neow(_)
            | RunAction::Event(_) => self.apply_action_meta(action),
            RunAction::Shop(_) | RunAction::Item(_) | RunAction::Reward(_) => {
                self.apply_action_shop_item_reward(action)
            }
            RunAction::EnterRoom(_)
            | RunAction::IgnorePath(_, _)
            | RunAction::FinishRoom
            | RunAction::EndRun
            | RunAction::AdvanceRegion
            | RunAction::Rest
            | RunAction::Smith(_) => self.apply_action_room(action),
            RunAction::BeginCombat
            | RunAction::Combat(_)
            | RunAction::OpenCombatItem
            | RunAction::CombatItem(_)
            | RunAction::ResumeCombatItem
            | RunAction::FinishCombat => self.apply_action_combat(action),
        }
    }

    #[inline(never)]
    fn apply_action_meta(mut self, action: &RunAction) -> Result<Self, String> {
        match action {
            RunAction::ActivateRelic(key) => {
                self.items.activate(key)?;
                Ok(self)
            }
            RunAction::Recall => {
                self.phase = RunPhase::Travel;
                Ok(self.gain_key(ActKey::Ruby))
            }
            RunAction::ClaimSapphire => {
                let (rewards, items) = self
                    .rewards
                    .step(self.items, &RewardAction::SkipReward(RewardKind::Relic))?;
                self.rewards = rewards;
                self.items = items;
                Ok(self.gain_key(ActKey::Sapphire))
            }
            RunAction::Neow(key) => {
                let opening = self
                    .opening
                    .take()
                    .ok_or_else(|| "missing opening event".to_owned())?;
                self.opening = Some(opening.choose(key, None)?);
                Ok(self)
            }
            RunAction::Event(ev) => self.choose_event(&ev.key, ev.payment.clone()),
            _ => unreachable!(),
        }
    }

    #[inline(never)]
    fn apply_action_shop_item_reward(mut self, action: &RunAction) -> Result<Self, String> {
        match action {
            RunAction::Shop(shop_action) => {
                let shop = self
                    .shop
                    .take()
                    .ok_or_else(|| "missing active shop".to_owned())?;
                let (next_shop, items) =
                    shop.step(self.items, shop_action, i64::from(self.ascension))?;
                self.items = items;
                self.shop = next_shop;
                if self.shop.is_none() {
                    self.phase = RunPhase::Travel;
                }
                Ok(self)
            }
            RunAction::Item(item_action) => {
                let mut items = self.items.step(item_action)?;
                match items.room_jump.take() {
                    None => {
                        self.items = items;
                        Ok(self)
                    }
                    Some(target) => {
                        self.items = items;
                        self = self.complete_event();
                        if self.items.state.actor(&self.items.owner)?.hp > 0 {
                            self.enter_room(&target)
                        } else {
                            self.phase = RunPhase::Lost;
                            Ok(self)
                        }
                    }
                }
            }
            RunAction::Reward(RewardAction::DiscardForReward(index)) => {
                let owner = self.items.owner.clone();
                let (state, _) = PotionInventoryOps::discard(self.items.state, &owner, *index)?;
                self.items.state = state;
                Ok(self)
            }
            RunAction::Reward(ra) => {
                let (rewards, items) = self.rewards.step(self.items, ra)?;
                self.rewards = rewards;
                self.items = items;
                Ok(self)
            }
            _ => unreachable!(),
        }
    }

    #[inline(never)]
    fn apply_action_room(mut self, action: &RunAction) -> Result<Self, String> {
        match action {
            RunAction::EnterRoom(room) => self.enter_room(room),
            RunAction::IgnorePath(key, room) => {
                self.items.spend_path_charge(key)?;
                self.enter_room(room)
            }
            RunAction::FinishRoom => {
                self = self.complete_event();
                self.phase = RunPhase::Travel;
                Ok(self)
            }
            RunAction::EndRun => {
                self.phase = RunPhase::Won;
                Ok(self)
            }
            RunAction::AdvanceRegion => {
                let next = self
                    .region
                    .next()
                    .ok_or_else(|| "no region after ending".to_owned())?;
                self.enter_region(next)
            }
            RunAction::Rest => {
                self.phase = RunPhase::Travel;
                self.items.rest_with_recovery(Quantity::literal("hp", 3))?;
                Ok(self)
            }
            RunAction::Smith(copy) => {
                self.phase = RunPhase::Travel;
                self.items.smith_copy(copy)?;
                Ok(self)
            }
            _ => unreachable!(),
        }
    }

    #[inline(never)]
    fn apply_action_combat(mut self, action: &RunAction) -> Result<Self, String> {
        match action {
            RunAction::BeginCombat => self.begin_combat(),
            RunAction::Combat(ca) => {
                let combat = self
                    .combat
                    .take()
                    .ok_or_else(|| "missing active combat".to_owned())?;
                let (next_combat, _) = combat.step(ca)?;
                self.combat = Some(next_combat);
                Ok(self)
            }
            RunAction::OpenCombatItem => {
                let combat = self
                    .combat
                    .as_ref()
                    .ok_or_else(|| "missing active combat".to_owned())?;
                self.items = self.items.open_combat_item(combat)?;
                Ok(self)
            }
            RunAction::CombatItem(item_action) => {
                let combat = self
                    .combat
                    .take()
                    .ok_or_else(|| "missing active combat".to_owned())?;
                let (items, next_combat, _) = self.items.step_combat_item(combat, item_action)?;
                self.items = items;
                self.combat = Some(next_combat);
                Ok(self)
            }
            RunAction::ResumeCombatItem => {
                let combat = self
                    .combat
                    .take()
                    .ok_or_else(|| "missing active combat".to_owned())?;
                let (items, next_combat) = self.items.resume_combat_item(combat)?;
                self.items = items;
                self.combat = Some(next_combat);
                Ok(self)
            }
            RunAction::FinishCombat => {
                let combat = self
                    .combat
                    .take()
                    .ok_or_else(|| "missing active combat".to_owned())?;
                let items = self.items.finish_combat_with_options(&combat, true)?;
                self.items = items;
                self.enemy_pools.clear();
                if combat.phase == CombatPhase::Lost {
                    self.items = RunRewards::discard_encounter(self.items, Vec::new());
                    self.active_encounter = None;
                    self.event_encounter = None;
                    self.phase = RunPhase::Lost;
                    Ok(self)
                } else {
                    let kind = self.combat_reward_room()?;
                    let (items, rewards) = RunRewards::encounter(self.items, kind, self.region)?;
                    self.items = items;
                    self = self.return_encounter();
                    let burning = self.is_burning_elite()?;
                    self.rewards = rewards;
                    self.event_encounter = None;
                    self.phase = RunPhase::Travel;
                    if burning {
                        self = self.gain_key(ActKey::Emerald);
                    }
                    if kind == RoomKind::Boss {
                        Ok(self.boss_defeated())
                    } else {
                        Ok(self)
                    }
                }
            }
            _ => unreachable!(),
        }
    }

    #[inline(never)]
    fn begin_combat(mut self) -> Result<Self, String> {
        let catalog = self.catalog.clone().ok_or_else(|| {
            "run catalog is required to begin combat (call attach_catalog after decoding)"
                .to_owned()
        })?;
        let (key, next_run) = self.draw_encounter()?;
        self = next_run;
        let lineup = RunEncounterDeck::fetch_encounter(&catalog, &key, i64::from(self.ascension))?;

        let coupled_combat_key = self.active_encounter.as_ref().and_then(|(kind, _)| {
            crate::coupled_rng::begin_combat(match kind {
                ActiveEncounterKind::First => "first",
                ActiveEncounterKind::Combat => "combat",
                ActiveEncounterKind::Elite => "elite",
                ActiveEncounterKind::Boss => "boss",
                ActiveEncounterKind::Event => "event",
            })
        });

        let mut members: Vec<(EnemyDefinition, usize)> = Vec::with_capacity(lineup.slots.len());
        let mut rng = coupled_combat_key
            .map(|combat_key| {
                Rng::from_state(
                    crate::coupled_rng::keyed_priority("enemy_pool", &[combat_key])
                        .unwrap_or(combat_key),
                )
            })
            .unwrap_or(self.rng);
        for slot in &lineup.slots {
            let (monster_key, row, pool_key) = &slot.items;
            let resolved_key = match pool_key {
                None => monster_key.clone(),
                Some(pk) => {
                    let pool = catalog
                        .enemy_pools
                        .get(pk)
                        .ok_or_else(|| format!("unknown enemy pool: {pk}"))?;
                    if pool.variants.first().map(String::as_str) != Some(monster_key.as_str()) {
                        return Err(format!(
                            "slot base monster {monster_key} does not match enemy pool {pk}"
                        ));
                    }
                    let (drawn, next_rng) =
                        EnemyPoolOps::draw(pk, &pool.variants, &mut self.enemy_pools, rng)?;
                    rng = next_rng;
                    drawn
                }
            };
            let def = catalog
                .monster(&resolved_key)
                .ok_or_else(|| format!("unknown monster definition: {resolved_key}"))?
                .clone();
            let row_idx = usize::try_from(*row).map_err(|_| "invalid enemy row".to_owned())?;
            members.push((def, row_idx));
        }

        let boss_indices: Vec<usize> = lineup
            .bosses
            .iter()
            .map(|&idx| usize::try_from(idx).map_err(|_| "invalid boss index".to_owned()))
            .collect::<Result<Vec<_>, _>>()?;

        let reward = self
            .event_encounter
            .as_ref()
            .and_then(|o| o.combat_reward.clone())
            .or_else(|| Some(lineup.reward.clone()));

        let combat_seed = coupled_combat_key
            .map(|combat_key| {
                crate::coupled_rng::keyed_priority("combat_misc", &[combat_key])
                    .unwrap_or(combat_key) as i64
            })
            .unwrap_or_else(|| rng.next53() as i64);
        let burn_base = catalog
            .card("BGBurn")
            .ok_or_else(|| "missing BGBurn in catalog".to_owned())?;
        let dazed_base = catalog
            .card("BGDazed")
            .ok_or_else(|| "missing BGDazed in catalog".to_owned())?;
        let burning = self.is_burning_elite()?;
        let burn_shared = CardSupplyOps::shared_status(burn_base)?;
        let temporary_count = if burning { 2 } else { 0 };
        let temporary_cards = vec![burn_shared; temporary_count];
        let supply_cards =
            CardSupplyOps::default_shared_status_supply(dazed_base, burn_base, temporary_count)?;

        let carry_event_die_uses = self.event_encounter.is_some();
        let (items, mut combat) = self.items.begin_encounter(RunEncounter {
            members,
            boss_indices,
            reward,
            ascension: self.ascension,
            seed: combat_seed,
            carry_event_die_uses,
        })?;

        if !temporary_cards.is_empty() || !supply_cards.is_empty() {
            let mut zones = combat.state.zones(&combat.player)?.clone();
            for card in temporary_cards {
                let copy = combat.catalog.instantiate(&mut combat.state, card)?;
                zones.known_draw.push(copy.clone());
                zones.draw.push(copy);
            }
            for card in supply_cards {
                let copy = combat.catalog.instantiate(&mut combat.state, card)?;
                zones.supply.push(copy);
            }
            zones.known_draw.sort();
            combat.state.put_zones(&combat.player, zones)?;
            combat.state = CardAbilitiesOps::sync(combat.state, &combat.catalog, &combat.player)?;
            combat.validate()?;
        }

        let (started, _) = combat.start()?;
        self.items = items;
        self.rng = rng;
        self.phase = RunPhase::Combat;
        self.combat = Some(started);
        Ok(self)
    }

    fn combat_reward_room(&self) -> Result<RoomKind, String> {
        if let Some(opt) = &self.event_encounter {
            if opt.encounter_room {
                if let Some(crate::catalog::OptionEncounter::Kind(k)) = &opt.encounter {
                    return RoomKind::from_str(k);
                }
            }
        }
        self.current_room()?
            .ok_or_else(|| "missing current room for combat rewards".to_owned())
    }

    fn enter_region(mut self, region: ActRegion) -> Result<Self, String> {
        crate::coupled_rng::set_region(region);
        let owner = self.items.owner.clone();
        let mut actor = self.items.state.actor(&owner)?.clone();
        actor.hp = if self.ascension >= 6 {
            (actor.hp + 4).min(actor.max_hp)
        } else {
            actor.max_hp
        };
        self.items.state.put_actor(&owner, actor)?;

        if matches!(region, ActRegion::City | ActRegion::Beyond) {
            self.rng = RunDecks::shuffle_normal(&mut self.items.decks, self.rng)?;
        }

        self.items.room_targets.clear();
        self.phase = RunPhase::Entry;
        self.region = region;
        self.position = None;
        self.floor = 0;
        self.maps_revealed.clear();
        self.bosses_defeated = 0;
        self.enemy_pools.clear();

        self = self.prepare_map()?;
        self = self.deal_encounters()?;
        self = self.deal_events()?;
        Ok(self)
    }

    fn boss_defeated(mut self) -> Self {
        let count = self.bosses_defeated + 1;
        let phase = if self.region == ActRegion::Beyond && self.ascension >= 13 && count == 1 {
            RunPhase::Encounter
        } else {
            RunPhase::BossDefeated
        };
        self.bosses_defeated = count;
        self.phase = phase;
        self
    }

    fn enter_room(mut self, position: &str) -> Result<Self, String> {
        let map = self.current_map()?.clone();
        let room = map.room(position)?.clone();
        self.items.room_targets(map.above(position));

        let (shop, items) = if room.kind == RoomKind::Shop {
            let (s, i) = Merchant::open(self.items, self.colorless_unlocked)?;
            (Some(s), i)
        } else {
            (None, self.items)
        };
        self.items = items;
        self.shop = shop;

        self.phase = match room.kind {
            RoomKind::Combat | RoomKind::Elite | RoomKind::Boss => RunPhase::Encounter,
            RoomKind::Event if self.region != ActRegion::Ending => {
                self.items.enter_event(false)?;
                RunPhase::EventEntry
            }
            _ => RunPhase::Room,
        };

        self.position = Some(position.to_owned());
        self.floor += 1;
        self.rewards = if room.kind == RoomKind::Treasure {
            RunRewards::new(vec![(RewardKind::Relic, 1)])
        } else {
            RunRewards::default()
        };
        if !self.maps_revealed.iter().any(|k| k == position) {
            self.maps_revealed.insert(0, position.to_owned());
        }
        Ok(self)
    }

    fn start_opening(mut self, neow: bool) -> Result<Self, String> {
        if !neow {
            return Ok(self);
        }
        let catalog = self.require_catalog()?.clone();
        let (opening, rng) = Neow::draw(&catalog, &self.items, self.rng, self.colorless_unlocked)?;
        let owner = self.items.owner.clone();
        self.items
            .resolve_effects(vec![RunQueueItem::Effect(Effect {
                op: "gain_gold".to_owned(),
                target: EffectTarget::Target(Target::Id(owner)),
                amount: Quantity::literal("gold", 3),
                source: None,
            })])?;
        self.items
            .open_card_offer(crate::run_items::RunItemDeckKind::Normal, 3, None)?;
        self.phase = RunPhase::OpeningStart;
        self.opening = Some(opening);
        self.rng = rng;
        self.settle_opening()
    }

    #[inline(never)]
    fn settle_opening(mut self) -> Result<Self, String> {
        match self.phase {
            RunPhase::OpeningStart => {
                if !self.items.settled() {
                    return Ok(self);
                }
                if self.opening.is_none() {
                    let catalog = self.require_catalog()?.clone();
                    let (opening, rng) =
                        Neow::draw(&catalog, &self.items, self.rng, self.colorless_unlocked)?;
                    self.opening = Some(opening);
                    self.rng = rng;
                }
                self.phase = RunPhase::OpeningChoice;
                Ok(self)
            }
            RunPhase::OpeningChoice => {
                let opening = self
                    .opening
                    .take()
                    .ok_or_else(|| "opening_choice missing opening event".to_owned())?;
                let catalog_arc = self.catalog.clone();
                match opening.advance_with_catalog(self.items, self.rng, catalog_arc.as_deref())? {
                    EventAdvance::Waiting { event, items, rng } => {
                        self.opening = Some(event);
                        self.items = items;
                        self.rng = rng;
                        Ok(self)
                    }
                    EventAdvance::Done { items, rng, .. } => {
                        self.opening = None;
                        self.items = items;
                        self.rng = rng;
                        self.phase = RunPhase::Entry;
                        Ok(self)
                    }
                }
            }
            _ => Ok(self),
        }
    }

    fn choose_event(
        mut self,
        key: &str,
        payment: Option<crate::run_event::EventPayment>,
    ) -> Result<Self, String> {
        let event = self
            .event
            .take()
            .ok_or_else(|| "missing active event".to_owned())?;
        if event.skip_option.as_deref() == Some(key) {
            let def_key = event.definition.key.clone();
            self.event = Some(event);
            self = self.recycle_event();
            self.draw_event(&[def_key])
        } else {
            self.event = Some(event.choose(key, payment)?);
            Ok(self)
        }
    }

    #[inline(never)]
    fn settle_event(mut self) -> Result<Self, String> {
        match self.phase {
            RunPhase::EventEntry => {
                if self.items.settled() {
                    self.draw_event(&[])
                } else {
                    Ok(self)
                }
            }
            RunPhase::Event => {
                let event = self
                    .event
                    .take()
                    .ok_or_else(|| "event phase missing active event".to_owned())?;
                let catalog_arc = self.catalog.clone();
                let event_rng = crate::coupled_rng::event_rng(
                    "event_advance",
                    crate::coupled_rng::stable_hash(&event.definition.key),
                )
                .map(Rng::from_state)
                .unwrap_or(self.rng);
                match event.advance_with_catalog(self.items, event_rng, catalog_arc.as_deref())? {
                    EventAdvance::Waiting { event, items, rng } => {
                        self.event = Some(event);
                        self.items = items;
                        self.rng = rng;
                        Ok(self)
                    }
                    EventAdvance::Done { event, items, rng } => {
                        let option = event
                            .option
                            .clone()
                            .ok_or_else(|| "finished event missing chosen option".to_owned())?;
                        self.items = items;
                        self.rng = rng;
                        self.event = Some(event);
                        self = self.complete_event();
                        self.finish_event(&option)
                    }
                }
            }
            _ => Ok(self),
        }
    }

    fn finish_event(mut self, option: &RunEventOption) -> Result<Self, String> {
        if option.opens_shop {
            let (shop, items) = Merchant::open(self.items, self.colorless_unlocked)?;
            self.shop = Some(shop);
            self.items = items;
            self.phase = RunPhase::Room;
            Ok(self)
        } else if option.encounter.is_none() {
            self.phase = RunPhase::Travel;
            Ok(self)
        } else {
            self.event_encounter = Some(option.clone());
            self.phase = RunPhase::EventCombat;
            Ok(self)
        }
    }

    fn draw_event(mut self, skipped: &[String]) -> Result<Self, String> {
        let catalog = self.require_catalog()?.clone();
        let keys = self
            .event_decks
            .get(&self.region)
            .ok_or_else(|| format!("missing event deck for region {}", self.region.as_str()))?
            .clone();

        let split_pos = keys.iter().position(|k| !skipped.contains(k));
        let Some(pos) = split_pos else {
            self.event = None;
            self.phase = RunPhase::Room;
            return Ok(self);
        };

        let key = keys[pos].clone();
        let mut remaining: Vec<String> = Vec::with_capacity(keys.len() - 1);
        remaining.extend_from_slice(&keys[..pos]);
        remaining.extend_from_slice(&keys[pos + 1..]);

        let def = catalog
            .events
            .get(&key)
            .ok_or_else(|| format!("unknown event definition: {key}"))?
            .clone();

        let skip = self.skip_first_event(&def)?;
        if skip && def.first_skip_option.is_none() {
            remaining.push(key.clone());
            self.event_decks.insert(self.region, remaining);
            let mut next_skipped = skipped.to_vec();
            next_skipped.push(key);
            return self.draw_event(&next_skipped);
        }

        crate::coupled_rng::set_event_key(&key);

        self.event_decks.insert(self.region, remaining);
        let skip_opt = if skip {
            def.first_skip_option.clone()
        } else {
            None
        };
        let event_rng =
            crate::coupled_rng::event_rng("event_reveal", crate::coupled_rng::stable_hash(&key))
                .map(Rng::from_state)
                .unwrap_or(self.rng);
        let (mut event, rng) = RunEventState::reveal(def, &self.items, event_rng, skip_opt)?;
        let mut available = Vec::new();
        if !self
            .encounter_decks
            .get(&self.region)
            .is_none_or(|d| d.empty(EncounterCategory::Combat))
        {
            available.push(EncounterCategoryShort::Combat);
        }
        if !self
            .encounter_decks
            .get(&self.region)
            .is_none_or(|d| d.empty(EncounterCategory::Elite))
        {
            available.push(EncounterCategoryShort::Elite);
        }
        event.available_encounters = available;
        self.event = Some(event);
        self.phase = RunPhase::Event;
        self.rng = rng;
        Ok(self)
    }

    fn skip_first_event(&self, def: &crate::catalog::RunEventDefinition) -> Result<bool, String> {
        if self.region != ActRegion::Exordium || !def.first_floor_skip {
            return Ok(false);
        }
        let map = self.current_map()?;
        for key in &self.maps_revealed {
            if Some(key.as_str()) != self.position.as_deref()
                && map.room(key)?.kind == RoomKind::Event
            {
                return Ok(false);
            }
        }
        Ok(true)
    }

    fn recycle_event(mut self) -> Self {
        if let Some(event) = self.event.take() {
            let key = event.definition.key;
            self.event_decks.entry(self.region).or_default().push(key);
        }
        self
    }

    fn complete_event(self) -> Self {
        if self.event.is_some() {
            self.recycle_event()
        } else {
            self
        }
    }

    pub(crate) fn deal_events(mut self) -> Result<Self, String> {
        if self.event_decks.contains_key(&self.region) {
            return Ok(self);
        }
        let mut cards = if self.region == ActRegion::Ending {
            Vec::new()
        } else {
            let catalog = self.require_catalog()?;
            let subkey = match (self.ascension >= 3, self.colorless_unlocked) {
                (false, false) => "a0_base",
                (false, true) => "a0_colorless",
                (true, false) => "a3_base",
                (true, true) => "a3_colorless",
            };
            catalog
                .event_pools
                .get(self.region.as_str())
                .and_then(|m| m.get(subkey))
                .ok_or_else(|| {
                    format!("missing event pool for {} / {subkey}", self.region.as_str())
                })?
                .clone()
        };
        self.rng.shuffle(&mut cards);
        self.event_decks.insert(self.region, cards);
        Ok(self)
    }

    fn draw_encounter(mut self) -> Result<(String, Self), String> {
        if let Some(crate::catalog::OptionEncounter::Explicit(keys)) = self
            .event_encounter
            .as_ref()
            .and_then(|o| o.encounter.as_ref())
        {
            if keys.is_empty() {
                return Err("event encounter key list is empty".to_owned());
            }
            let val = crate::coupled_rng::event_random(
                "explicit_event_encounter",
                crate::coupled_rng::stable_hash(
                    &self
                        .event_encounter
                        .as_ref()
                        .map(|option| option.key.as_str())
                        .unwrap_or("event"),
                ),
            )
            .unwrap_or_else(|| self.rng.random());
            let idx = (val * (keys.len() as f64)) as usize;
            let key = keys[idx].clone();
            self.active_encounter = Some((ActiveEncounterKind::Event, key.clone()));
            return Ok((key, self));
        }

        let kind = self.encounter_kind()?;
        let deck = self
            .encounter_decks
            .get_mut(&self.region)
            .ok_or_else(|| format!("missing encounter deck for {}", self.region.as_str()))?;
        let key = match kind {
            ActiveEncounterKind::First => {
                if deck.first.is_empty() {
                    return Err("empty first encounter deck".to_owned());
                }
                deck.first.remove(0)
            }
            ActiveEncounterKind::Combat => {
                if deck.combat.is_empty() {
                    return Err("empty combat encounter deck".to_owned());
                }
                deck.combat.remove(0)
            }
            ActiveEncounterKind::Elite => {
                if deck.elite.is_empty() {
                    return Err("empty elite encounter deck".to_owned());
                }
                deck.elite.remove(0)
            }
            ActiveEncounterKind::Boss => {
                if deck.boss.is_empty() {
                    return Err("empty boss encounter deck".to_owned());
                }
                let k = deck.boss.remove(0);
                deck.boss.retain(|other| other != &k);
                k
            }
            ActiveEncounterKind::Event => unreachable!(),
        };
        self.active_encounter = Some((kind, key.clone()));
        Ok((key, self))
    }

    fn return_encounter(mut self) -> Self {
        let Some((kind, key)) = self.active_encounter.take() else {
            return self;
        };
        if !matches!(
            kind,
            ActiveEncounterKind::Boss | ActiveEncounterKind::First | ActiveEncounterKind::Event
        ) {
            if let Some(deck) = self.encounter_decks.get_mut(&self.region) {
                match kind {
                    ActiveEncounterKind::Combat => deck.combat.push(key),
                    ActiveEncounterKind::Elite => deck.elite.push(key),
                    _ => {}
                }
            }
        }
        self
    }

    fn gain_key(mut self, key: ActKey) -> Self {
        if !self.act_keys.contains(&key) {
            self.act_keys.push(key);
            self.act_keys.sort();
        }
        self
    }

    fn is_burning_elite(&self) -> Result<bool, String> {
        let pos = self
            .position
            .as_deref()
            .ok_or_else(|| "missing position checking burning elite".to_owned())?;
        Ok(self.current_map()?.room(pos)?.burning)
    }

    pub(crate) fn prepare_map(mut self) -> Result<Self, String> {
        let map = self.current_map()?.clone();
        let coupled_rng = crate::coupled_rng::keyed_priority("map_burning_elite", &[]);
        let map_rng = coupled_rng.map(Rng::from_state).unwrap_or(self.rng);
        let (next_map, next_rng) =
            if self.act_four_unlocked && !self.act_keys.contains(&ActKey::Emerald) {
                map.mark_burning_elite(map_rng)?
            } else {
                (map.clear_burning_elites(), map_rng)
            };
        self.maps.insert(self.region, next_map);
        if coupled_rng.is_none() {
            self.rng = next_rng;
        }
        Ok(self)
    }

    pub(crate) fn deal_encounters(mut self) -> Result<Self, String> {
        if self.encounter_decks.contains_key(&self.region) {
            return Ok(self);
        }
        let catalog = self.require_catalog()?;
        let (decks, rng) =
            RunEncounterDeck::deal(catalog, self.region, i64::from(self.ascension), self.rng)?;
        self.rng = rng;
        self.encounter_decks.insert(self.region, decks);
        Ok(self)
    }

    fn apply_ascension_start(mut self) -> Result<Self, String> {
        let owner = self.items.owner.clone();
        let mut actor = self.items.state.actor(&owner)?.clone();
        let max_hp = actor.max_hp - if self.ascension >= 2 { 1 } else { 0 };
        let hp = actor.hp.min(max_hp) - if self.ascension >= 9 { 1 } else { 0 };
        if hp < 1 {
            return Err("starting HP must be positive".to_owned());
        }
        actor.max_hp = max_hp;
        actor.hp = hp;
        let inventory = PotionInventoryOps::get(&self.items.state, &owner);
        self.items.state.put_actor(&owner, actor)?;
        self.items.state = PotionInventoryOps::put(
            self.items.state,
            &owner,
            PotionInventory::for_ascension(inventory.items, self.ascension)?,
        )?;
        if self.ascension >= 5 {
            let catalog = self.require_catalog()?;
            let bane = catalog
                .card("BGAscendersBane")
                .ok_or_else(|| "missing BGAscendersBane in catalog".to_owned())?
                .clone();
            let copy = self
                .items
                .catalog
                .instantiate(&mut self.items.state, bane)?;
            self.items.deck.insert(0, copy);
        }
        Ok(self)
    }

    fn encounter_keys(&self) -> Result<Vec<String>, String> {
        let Some(deck) = self.encounter_decks.get(&self.region) else {
            return Ok(Vec::new());
        };
        let keys = match self.encounter_kind()? {
            ActiveEncounterKind::First => deck.first.clone(),
            ActiveEncounterKind::Combat => deck.combat.clone(),
            ActiveEncounterKind::Elite => deck.elite.clone(),
            ActiveEncounterKind::Boss => deck.boss.clone(),
            ActiveEncounterKind::Event => Vec::new(),
        };
        Ok(keys)
    }

    fn encounter_kind(&self) -> Result<ActiveEncounterKind, String> {
        if let Some(crate::catalog::OptionEncounter::Kind(kind)) = self
            .event_encounter
            .as_ref()
            .and_then(|o| o.encounter.as_ref())
        {
            return ActiveEncounterKind::from_str(kind);
        }
        let kind = self
            .current_room()?
            .ok_or_else(|| "encounter phase missing current room".to_owned())?;
        if kind == RoomKind::Combat
            && self.region == ActRegion::Exordium
            && self.floor == 1
            && !self
                .encounter_decks
                .get(&ActRegion::Exordium)
                .is_none_or(|d| d.first.is_empty())
        {
            return Ok(ActiveEncounterKind::First);
        }
        match kind {
            RoomKind::Combat => Ok(ActiveEncounterKind::Combat),
            RoomKind::Elite => Ok(ActiveEncounterKind::Elite),
            RoomKind::Boss => Ok(ActiveEncounterKind::Boss),
            other => Err(format!("room kind {} is not an encounter", other.as_str())),
        }
    }

    pub(crate) fn observe_for_model(&self) -> Result<Value, String> {
        let visible_map = self.current_map()?.observe();
        let current_room = self.current_room()?;
        let boss = self.observe_boss(&visible_map)?;
        let shop = self
            .shop
            .as_ref()
            .map(|s| s.observe(i64::from(self.ascension), Some(&self.items)));
        let event = self
            .event
            .as_ref()
            .map(|e| e.observe(&self.items, self.character))
            .transpose()?;
        let opening = self
            .opening
            .as_ref()
            .map(|o| o.observe(&self.items, self.character))
            .transpose()?;
        Ok(json!({
            "region": self.region.as_str(), "character": self.character.map(Character::as_str),
            "floor": self.floor, "ascension": self.ascension, "bosses_defeated": self.bosses_defeated,
            "act_keys": self.act_keys.iter().map(|k| k.as_str()).collect::<Vec<_>>(),
            "act_four_unlocked": self.act_four_unlocked, "position": self.position,
            "room": current_room.map(RoomKind::as_str), "map": visible_map, "boss": boss,
            "phase": self.phase.as_str(), "items": self.items.observe_for_model()?,
            "rewards": self.rewards.observe(Some(&self.items))?, "shop": shop, "event": event, "opening": opening,
        }))
    }

    fn observe_boss(&self, visible_map: &Value) -> Result<Value, String> {
        let boss_key = match &self.active_encounter {
            Some((ActiveEncounterKind::Boss, key)) => Some(key.clone()),
            _ if matches!(
                self.phase,
                RunPhase::BossDefeated | RunPhase::Lost | RunPhase::Won
            ) =>
            {
                return Ok(Value::Null);
            }
            _ => {
                let in_boss_combat =
                    self.phase == RunPhase::Combat && self.current_room()? == Some(RoomKind::Boss);
                let has_boss_room = visible_map["rooms"]
                    .as_array()
                    .is_some_and(|rooms| rooms.iter().any(|r| r["kind"] == "boss"));
                if !in_boss_combat && has_boss_room {
                    self.encounter_decks
                        .get(&self.region)
                        .and_then(|d| d.boss.first().cloned())
                } else {
                    None
                }
            }
        };

        let Some(key) = boss_key else {
            return Ok(Value::Null);
        };
        let catalog = self.require_catalog()?;
        let lineup = RunEncounterDeck::fetch_encounter(catalog, &key, i64::from(self.ascension))?;
        let reward = crate::enemies::EncounterRewardOps::apply_ascension(
            Some(lineup.reward.clone()),
            &lineup
                .bosses
                .iter()
                .map(|b| b.to_string())
                .collect::<Vec<_>>(),
            self.ascension,
        )
        .ok_or_else(|| "missing boss reward".to_owned())?;

        let mut members = Vec::with_capacity(lineup.slots.len());
        for (index, slot) in lineup.slots.iter().enumerate() {
            let (monster_key, row, _) = &slot.items;
            let def = catalog
                .monster(monster_key)
                .ok_or_else(|| format!("unknown boss monster: {monster_key}"))?;
            members.push(json!({
                "row": row,
                "boss": lineup.bosses.contains(&(index as i64)),
                "definition": crate::mechanics::enemy_definition_mechanics(def)?,
            }));
        }

        Ok(json!({
            "key": key,
            "reward": crate::mechanics::encounter_reward_mechanics(&reward),
            "members": members,
        }))
    }
}

fn resource_changes(before: &RunItems, after: &RunItems) -> Result<Vec<RunTraceEvent>, String> {
    let a = before.state.actor(&before.owner)?;
    let b = after.state.actor(&after.owner)?;
    let checks = [
        ("hp", "hp", a.hp, b.hp),
        ("max_hp", "hp", a.max_hp, b.max_hp),
        ("block", "block", a.block, b.block),
        ("gold", "gold", a.gold, b.gold),
    ];
    let mut out = Vec::new();
    for (resource, unit, va, vb) in checks {
        if va != vb {
            out.push(RunTraceEvent {
                op: "resource_change".to_owned(),
                resource: resource.to_owned(),
                before: literal_q(unit, va),
                after: literal_q(unit, vb),
            });
        }
    }
    Ok(out)
}

fn literal_q(unit: &str, value: i64) -> Value {
    crate::mechanics::literal_q(unit, value)
}

pub(crate) fn validate_run_items(items: &RunItems) -> Result<(), String> {
    if items.state.actor(&items.owner)?.role != ActorRole::Player {
        return Err("run requires a player owner".to_owned());
    }
    Catalog::validate_instances(&items.state, Some(&items.catalog))?;
    let mut uniq_deck = BTreeSet::new();
    for copy in &items.deck {
        if !uniq_deck.insert(copy.as_str()) {
            return Err("run deck copies must be unique".to_owned());
        }
        let _ = items.catalog.card_in_state(&items.state, copy)?;
    }
    for copy in &items.bottled {
        if !uniq_deck.contains(copy.as_str()) {
            return Err("invalid bottled cards".to_owned());
        }
    }
    let relic_keys: BTreeSet<&str> = items.relics.keys().map(String::as_str).collect();
    let order_keys: BTreeSet<&str> = items.order.iter().map(String::as_str).collect();
    if order_keys.len() != items.order.len() || relic_keys != order_keys {
        return Err("run relic order must match owned relics".to_owned());
    }
    for key in &items.order {
        if !items.relic_history.contains(key) {
            return Err("owned relics must appear in relic_history".to_owned());
        }
    }
    for key in items.decks.keys() {
        let _ = crate::run_items::RunItemDeckKind::from_str(key)?;
    }
    if let Some(active) = items.active_encounter {
        if active == 0 || active != items.encounter_sequence {
            return Err("active_encounter must match encounter_sequence".to_owned());
        }
    }
    if items.encounter_gold < 0 {
        return Err("encounter_gold must be non-negative".to_owned());
    }
    let canonical_items = [
        crate::run_items::EncounterRewardKind::Potion,
        crate::run_items::EncounterRewardKind::Relic,
        crate::run_items::EncounterRewardKind::Upgrade,
        crate::run_items::EncounterRewardKind::Normal,
    ];
    let expected_items: Vec<_> = canonical_items
        .iter()
        .copied()
        .filter(|k| items.encounter_items.contains(k))
        .collect();
    if items.encounter_items != expected_items {
        return Err("invalid pending encounter rewards".to_owned());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::StructTag;
    use crate::catalog::RunEventDefinition;
    use crate::run_map::{RunMapRoom, TokenColor};

    fn bg_catalog() -> Arc<BoardGameCatalog> {
        Arc::new(
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .expect("catalog loads"),
        )
    }

    fn single_room_map(key: &str, kind: RoomKind) -> RunMap {
        RunMap::new(
            vec![RunMapRoom {
                key: key.to_owned(),
                kind,
                row: 0,
                token: false,
                token_back: None,
                burning: false,
            }],
            vec![],
            key.to_owned(),
        )
        .unwrap()
    }

    fn three_act_minimal_maps() -> BTreeMap<ActRegion, RunMap> {
        let exordium = RunMap::new(
            vec![
                RunMapRoom {
                    key: "start".to_owned(),
                    kind: RoomKind::Combat,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "boss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 1,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![("start".to_owned(), "boss".to_owned())],
            "start".to_owned(),
        )
        .unwrap();
        let city = RunMap::new(
            vec![
                RunMapRoom {
                    key: "c0".to_owned(),
                    kind: RoomKind::Combat,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "cboss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 1,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![("c0".to_owned(), "cboss".to_owned())],
            "c0".to_owned(),
        )
        .unwrap();
        let beyond = RunMap::new(
            vec![
                RunMapRoom {
                    key: "b0".to_owned(),
                    kind: RoomKind::Combat,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "bboss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 1,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![("b0".to_owned(), "bboss".to_owned())],
            "b0".to_owned(),
        )
        .unwrap();
        BTreeMap::from([
            (ActRegion::Exordium, exordium),
            (ActRegion::City, city),
            (ActRegion::Beyond, beyond),
        ])
    }

    fn finish_pending_combat(mut run: Run, win: bool) -> Run {
        let mut combat = run.combat.take().unwrap();
        combat.state.reactions.pending.clear();
        combat.state.reaction_continuations.clear();
        combat.state.pending_choice = None;
        combat.state.run_item_request = None;
        if win {
            for (id, actor) in combat.state.actors.clone() {
                if actor.role == ActorRole::Enemy {
                    let mut dead = actor;
                    dead.hp = 0;
                    combat.state.put_actor(&id, dead).unwrap();
                }
            }
            combat.phase = CombatPhase::Won;
        } else {
            let mut p = combat.state.actor("player").unwrap().clone();
            p.hp = 0;
            combat.state.put_actor("player", p).unwrap();
            combat.phase = CombatPhase::Lost;
        }
        run.combat = Some(combat);
        run.step(&RunAction::FinishCombat).unwrap()
    }

    #[test]
    fn board_game_seeded_starts_with_neow_and_starter_items() {
        let cat = bg_catalog();
        let run = Run::board_game_seeded(
            cat.clone(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 42,
                ascension: 0,
                ..BoardGameOptions::default()
            },
        )
        .unwrap();

        assert_eq!(run.phase, RunPhase::OpeningStart);
        assert_eq!(run.region, ActRegion::Exordium);
        assert_eq!(run.character, Some(Character::Ironclad));
        assert_eq!(run.items.state.actor("player").unwrap().gold, 5); // 2 + 3 from Neow setup
        assert!(run.items.relics.contains_key("BoardGame:BurningBlood"));
        assert!(run.items.relics.contains_key("BoardGame:BGTheDieRelic"));
        assert_eq!(run.items.deck.len(), 10);
        assert!(run.opening.is_some());

        // Pick one normal card from the opening 3-card offer -> settles into OpeningChoice.
        let actions = run.legal_actions().unwrap();
        let claim = actions
            .iter()
            .find(|a| matches!(a, RunAction::Item(RunItemAction::ClaimRunReward(0))))
            .expect("normal card pack offered during opening");
        let run = run.step(claim).unwrap();
        assert_eq!(run.phase, RunPhase::OpeningChoice);
        assert_eq!(run.items.deck.len(), 11);

        // Choose first Neow option -> transitions to Entry (or waiting if follow-up item decision).
        let neow_actions = run.legal_actions().unwrap();
        assert!(neow_actions.iter().any(|a| matches!(a, RunAction::Neow(_))));
    }

    #[test]
    fn defect_gets_orb_board_and_three_slots() {
        let cat = bg_catalog();
        let run = Run::board_game_seeded(
            cat,
            Character::Defect,
            BoardGameOptions {
                seed: 7,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        assert_eq!(run.phase, RunPhase::Entry);
        let player = run.items.state.actor("player").unwrap();
        assert_eq!(player.orb_board, Some(OrbBoard::Defect));
        assert_eq!(player.orb_slots, 3);
    }

    #[test]
    fn coupled_fork_predeals_future_act_decks_deterministically() {
        let cat = bg_catalog();
        let mut first = Run::board_game_seeded(
            cat.clone(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 210,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let mut second = first.clone();
        let original_rng = first.rng;
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut first, 9001).unwrap();
        crate::coupled_rng::prepare_coupled_fork_run(&mut second, 9001).unwrap();
        assert_eq!(first.rng, original_rng);
        assert_eq!(first.encounter_decks, second.encounter_decks);
        assert_eq!(first.event_decks, second.event_decks);
        for region in [ActRegion::Exordium, ActRegion::City, ActRegion::Beyond] {
            assert!(first.encounter_decks.contains_key(&region));
            assert!(first.event_decks.contains_key(&region));
        }
        assert_eq!(context.seed(), 9001);
    }

    #[test]
    fn coupled_fork_leaves_visible_maps_alone_and_keys_future_burning_elite() {
        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 212,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        fork.act_four_unlocked = true;
        let visible_maps = fork.maps.clone();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 9002).unwrap();
        assert_eq!(fork.maps, visible_maps);
        let mut left = fork.clone();
        let mut right = fork;
        let mut left_context = context.clone();
        let mut right_context = context;
        {
            let _guard = left_context.enter();
            left = left.prepare_map().unwrap();
        }
        {
            let _guard = right_context.enter();
            right = right.prepare_map().unwrap();
        }
        assert_eq!(left.maps, right.maps);
        assert_eq!(left.rng, right.rng);
    }

    #[test]
    fn inactive_coupling_context_preserves_run_step_bit_for_bit() {
        let run = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 211,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let action = RunAction::EnterRoom(run.current_map().unwrap().start.clone());
        let baseline = run.clone().step(&action).unwrap();
        let context = crate::coupled_rng::CoupledRunContext::new(123456);
        let observed = run.step(&action).unwrap();
        assert_eq!(context.seed(), 123456);
        assert_eq!(baseline, observed);
    }

    #[test]
    fn coupled_real_combat_steps_align_dice_and_shared_draw_order() {
        fn start_combat(
            mut run: Run,
            context: &mut crate::coupled_rng::CoupledRunContext,
            add_card: bool,
        ) -> Run {
            if add_card {
                let card = run
                    .catalog
                    .as_ref()
                    .unwrap()
                    .card("BGClothesline")
                    .unwrap()
                    .clone();
                let copy = run
                    .items
                    .catalog
                    .instantiate(&mut run.items.state, card)
                    .unwrap();
                run.items.deck.push(copy);
            }
            let start = run.current_map().unwrap().start.clone();
            let _guard = context.enter();
            run = run.step(&RunAction::EnterRoom(start)).unwrap();
            run.step(&RunAction::BeginCombat).unwrap()
        }

        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 314,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 1776).unwrap();
        let mut left_context = context.clone();
        let mut right_context = context;
        let left = start_combat(fork.clone(), &mut left_context, true);
        let right = start_combat(fork, &mut right_context, false);
        let left_combat = left.combat.as_ref().unwrap();
        let right_combat = right.combat.as_ref().unwrap();
        assert_eq!(left_combat.state.die.face, right_combat.state.die.face);
        let left_shared = left_combat
            .state
            .zones(&left_combat.player)
            .unwrap()
            .draw
            .iter()
            .filter(|copy| {
                right_combat
                    .state
                    .zones(&right_combat.player)
                    .unwrap()
                    .draw
                    .contains(copy)
            })
            .cloned()
            .collect::<Vec<_>>();
        let right_shared = right_combat
            .state
            .zones(&right_combat.player)
            .unwrap()
            .draw
            .iter()
            .filter(|copy| {
                left_combat
                    .state
                    .zones(&left_combat.player)
                    .unwrap()
                    .draw
                    .contains(copy)
            })
            .cloned()
            .collect::<Vec<_>>();
        assert_eq!(left_shared, right_shared);

        let mut left = left;
        let mut right = right;
        {
            let _guard = left_context.enter();
            left = left
                .step(&RunAction::Combat(CombatAction::EndTurn))
                .unwrap();
        }
        {
            let _guard = right_context.enter();
            right = right
                .step(&RunAction::Combat(CombatAction::EndTurn))
                .unwrap();
        }
        assert_eq!(
            left.combat.as_ref().unwrap().state.die.face,
            right.combat.as_ref().unwrap().state.die.face
        );
    }

    #[test]
    fn coupled_shuffle_forgets_combat_only_slot_when_instance_id_is_reused() {
        fn branch(
            mut run: Run,
            mut context: crate::coupled_rng::CoupledRunContext,
            shuffle_dazed: bool,
        ) -> (Vec<String>, String, String) {
            let next_id = run.items.state.next_card_instance;
            let mut combat_state = run.items.state.clone();
            let dazed = run
                .catalog
                .as_ref()
                .unwrap()
                .card("BGDazed")
                .unwrap()
                .clone();
            let mut dazed_ids = Vec::new();
            for _ in 0..2 {
                dazed_ids.push(
                    run.items
                        .catalog
                        .instantiate(&mut combat_state, dazed.clone())
                        .unwrap(),
                );
            }
            assert_eq!(run.items.state.next_card_instance, next_id);

            {
                let _guard = context.enter();
                crate::coupled_rng::begin_combat("normal");
                if shuffle_dazed {
                    let mut temporary_draw = dazed_ids.clone();
                    crate::coupled_rng::priority_shuffle(
                        &mut temporary_draw,
                        Some(&run.items.catalog),
                        &combat_state,
                    );
                }
            }

            let bash = run
                .catalog
                .as_ref()
                .unwrap()
                .card("BGBash")
                .unwrap()
                .clone();
            let bash_id = run
                .items
                .catalog
                .instantiate(&mut run.items.state, bash)
                .unwrap();
            run.items.deck.push(bash_id);
            let clothesline = run
                .catalog
                .as_ref()
                .unwrap()
                .card("BGClothesline")
                .unwrap()
                .clone();
            let clothesline_id = run
                .items
                .catalog
                .instantiate(&mut run.items.state, clothesline)
                .unwrap();
            run.items.deck.push(clothesline_id.clone());
            assert_eq!(clothesline_id, dazed_ids[1]);

            let mut draw = run.items.deck.clone();
            {
                let _guard = context.enter();
                crate::coupled_rng::begin_combat("normal");
                crate::coupled_rng::priority_shuffle(
                    &mut draw,
                    Some(&run.items.catalog),
                    &run.items.state,
                );
            }
            (draw, clothesline_id, dazed_ids[1].clone())
        }

        let mut run = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 402,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut run, 4).unwrap();
        let (with_status_shuffle, reused_a, dazed_a) = branch(run.clone(), context.clone(), true);
        let (without_status_shuffle, reused_b, dazed_b) = branch(run, context, false);
        assert_eq!(reused_a, dazed_a);
        assert_eq!(reused_b, dazed_b);
        assert_eq!(with_status_shuffle, without_status_shuffle);
    }

    #[test]
    fn coupled_advance_region_ignores_act_one_rng_and_supply_size_divergence() {
        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 315,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 1777).unwrap();
        let mut left = fork.clone();
        let mut right = fork;
        left.phase = RunPhase::BossDefeated;
        right.phase = RunPhase::BossDefeated;
        let normal = left.items.decks.get("normal").unwrap();
        let unique = normal
            .iter()
            .position(|item| {
                let key = match item {
                    crate::run_decks::DeckItem::Card(card) => &card.key,
                    crate::run_decks::DeckItem::Relic(relic) => &relic.key,
                    crate::run_decks::DeckItem::GoldenTicket => return true,
                };
                normal
                    .iter()
                    .filter(|other| match other {
                        crate::run_decks::DeckItem::Card(card) => &card.key == key,
                        crate::run_decks::DeckItem::Relic(relic) => &relic.key == key,
                        crate::run_decks::DeckItem::GoldenTicket => false,
                    })
                    .count()
                    == 1
            })
            .unwrap();
        left.items.decks.get_mut("normal").unwrap().remove(unique);
        left.rng.next53();
        let mut left_context = context.clone();
        let mut right_context = context;
        {
            let _guard = left_context.enter();
            left = left.step(&RunAction::AdvanceRegion).unwrap();
        }
        {
            let _guard = right_context.enter();
            right = right.step(&RunAction::AdvanceRegion).unwrap();
        }
        assert_eq!(left.region, ActRegion::City);
        assert_eq!(
            left.encounter_decks[&ActRegion::City],
            right.encounter_decks[&ActRegion::City]
        );
        assert_eq!(
            left.event_decks[&ActRegion::City],
            right.event_decks[&ActRegion::City]
        );
        let item_key = |item: &crate::run_decks::DeckItem| match item {
            crate::run_decks::DeckItem::Card(card) => card.key.clone(),
            crate::run_decks::DeckItem::Relic(relic) => relic.key.clone(),
            crate::run_decks::DeckItem::GoldenTicket => "golden_ticket".to_owned(),
        };
        let left_keys = left.items.decks["normal"]
            .iter()
            .map(item_key)
            .collect::<Vec<_>>();
        let right_keys = right.items.decks["normal"]
            .iter()
            .map(item_key)
            .collect::<Vec<_>>();
        assert_eq!(
            left_keys,
            right_keys
                .into_iter()
                .filter(|key| left_keys.contains(key))
                .collect::<Vec<_>>()
        );
    }

    #[test]
    fn coupled_real_combat_shuffle_aligns_upgrade_and_shifted_instance_branches() {
        fn enter_combat(mut run: Run, context: &mut crate::coupled_rng::CoupledRunContext) -> Run {
            let start = run.current_map().unwrap().start.clone();
            let _guard = context.enter();
            run = run.step(&RunAction::EnterRoom(start)).unwrap();
            run.step(&RunAction::BeginCombat).unwrap()
        }
        fn base_draw_keys(run: &Run) -> Vec<String> {
            let combat = run.combat.as_ref().unwrap();
            combat
                .state
                .zones(&combat.player)
                .unwrap()
                .draw
                .iter()
                .map(|copy| {
                    combat
                        .catalog
                        .card_in_state(&combat.state, copy)
                        .unwrap()
                        .key
                        .split('+')
                        .next()
                        .unwrap()
                        .to_owned()
                })
                .collect()
        }

        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 316,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 1778).unwrap();
        let mut left = fork.clone();
        let mut right = fork;
        let upgradeable = left
            .items
            .deck
            .iter()
            .filter(|copy| {
                left.items
                    .catalog
                    .card_in_state(&left.items.state, copy)
                    .unwrap()
                    .upgrade
                    .is_some()
            })
            .cloned()
            .collect::<Vec<_>>();
        left.items.upgrade(&upgradeable[0]).unwrap();
        right.items.upgrade(&upgradeable[1]).unwrap();
        let mut left_context = context.clone();
        let mut right_context = context;
        left = enter_combat(left, &mut left_context);
        right = enter_combat(right, &mut right_context);
        assert_eq!(base_draw_keys(&left), base_draw_keys(&right));

        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 317,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 1779).unwrap();
        let mut left = fork.clone();
        let mut right = fork;
        let card = left
            .catalog
            .as_ref()
            .unwrap()
            .card("BGClothesline")
            .unwrap()
            .clone();
        let left_copy = left
            .items
            .catalog
            .instantiate(&mut left.items.state, card.clone())
            .unwrap();
        left.items.deck.push(left_copy.clone());
        let dummy = right
            .catalog
            .as_ref()
            .unwrap()
            .card("BGAnger")
            .unwrap()
            .clone();
        right
            .items
            .catalog
            .instantiate(&mut right.items.state, dummy)
            .unwrap();
        let right_copy = right
            .items
            .catalog
            .instantiate(&mut right.items.state, card)
            .unwrap();
        right.items.deck.push(right_copy.clone());
        let instance_index = |copy: &str| {
            copy.strip_prefix("@instance/")
                .unwrap()
                .parse::<u64>()
                .unwrap()
        };
        assert_eq!(
            instance_index(right_copy.as_str()),
            instance_index(left_copy.as_str()) + 1
        );
        let mut left_context = context.clone();
        let mut right_context = context;
        left = enter_combat(left, &mut left_context);
        right = enter_combat(right, &mut right_context);
        assert_eq!(base_draw_keys(&left), base_draw_keys(&right));
    }

    #[test]
    fn coupled_real_combat_shuffle_preserves_duplicate_strike_slots_after_removal() {
        fn enter_combat(mut run: Run, context: &mut crate::coupled_rng::CoupledRunContext) -> Run {
            let start = run.current_map().unwrap().start.clone();
            let _guard = context.enter();
            run = run.step(&RunAction::EnterRoom(start)).unwrap();
            run.step(&RunAction::BeginCombat).unwrap()
        }
        fn draw_ids(run: &Run) -> Vec<String> {
            let combat = run.combat.as_ref().unwrap();
            combat.state.zones(&combat.player).unwrap().draw.clone()
        }

        let mut fork = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 319,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut fork, 1781).unwrap();
        let mut removed_branch = fork.clone();
        let mut full_branch = fork;
        let strikes = full_branch
            .items
            .deck
            .iter()
            .filter(|copy| {
                full_branch
                    .items
                    .catalog
                    .card_in_state(&full_branch.items.state, copy)
                    .unwrap()
                    .key
                    .starts_with("BGStrike")
            })
            .cloned()
            .collect::<Vec<_>>();
        assert!(strikes.len() >= 2);
        let removed = strikes[0].clone();
        let surviving_upgraded = strikes[1].clone();
        removed_branch.items.remove_card(&removed).unwrap();
        removed_branch.items.upgrade(&surviving_upgraded).unwrap();
        full_branch.items.upgrade(&surviving_upgraded).unwrap();

        let mut removed_context = context.clone();
        let mut full_context = context;
        let removed_branch = enter_combat(removed_branch, &mut removed_context);
        let full_branch = enter_combat(full_branch, &mut full_context);
        let removed_draw = draw_ids(&removed_branch);
        let expected = draw_ids(&full_branch)
            .into_iter()
            .filter(|copy| copy != &removed)
            .collect::<Vec<_>>();
        assert_eq!(removed_draw, expected);
        let combat = removed_branch.combat.as_ref().unwrap();
        assert!(combat
            .catalog
            .card_in_state(&combat.state, &surviving_upgraded)
            .unwrap()
            .key
            .ends_with('+'));
        assert!(removed_draw.iter().any(|copy| {
            combat
                .catalog
                .card_in_state(&combat.state, copy)
                .unwrap()
                .key
                == "BGBash"
        }));
    }

    #[test]
    fn preparing_active_event_snapshot_restores_event_die_identity() {
        let mut run = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 318,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        run.event = Some(crate::run_event::RunEventState::script(
            "BGTestEvent",
            Vec::new(),
        ));
        let context = crate::coupled_rng::prepare_coupled_fork_run(&mut run, 1780).unwrap();
        let face = |mut context: crate::coupled_rng::CoupledRunContext| {
            let _guard = context.enter();
            crate::coupled_rng::active_event_die().unwrap()
        };
        let matching = {
            let mut context = crate::coupled_rng::CoupledRunContext::new(1780);
            let _guard = context.enter();
            crate::coupled_rng::set_region(ActRegion::Exordium);
            crate::coupled_rng::set_event_key("BGTestEvent");
            crate::coupled_rng::active_event_die().unwrap()
        };
        let other = {
            let mut context = crate::coupled_rng::CoupledRunContext::new(1780);
            let _guard = context.enter();
            crate::coupled_rng::set_region(ActRegion::Exordium);
            crate::coupled_rng::set_event_key("BGOtherEvent");
            crate::coupled_rng::active_event_die().unwrap()
        };
        assert_eq!(face(context.clone()), matching);
        assert_ne!(face(context), other);
    }

    #[test]
    fn gambling_chip_event_reroll_ignores_divergent_prior_city_combats() {
        fn run_event(prior_combats: usize) -> (i64, i64) {
            let mut run = Run::board_game_seeded(
                bg_catalog(),
                Character::Ironclad,
                BoardGameOptions {
                    seed: 320,
                    neow: Some(false),
                    ..BoardGameOptions::default()
                },
            )
            .unwrap();
            let chip = run
                .catalog
                .as_ref()
                .unwrap()
                .relic("BGGambling Chip")
                .unwrap()
                .clone();
            run.items.equip(chip, None).unwrap();
            let event = run.catalog.as_ref().unwrap().events["BGWheel of Change"].clone();
            let (event, event_rng) =
                crate::run_event::RunEventState::reveal(event, &run.items, run.rng, None).unwrap();
            run.rng = event_rng;
            run.event = Some(event);
            run.region = ActRegion::City;
            run.phase = RunPhase::Event;
            let context = crate::coupled_rng::prepare_coupled_fork_run(&mut run, 1782).unwrap();
            let mut context = context;
            {
                let _guard = context.enter();
                crate::coupled_rng::set_region(ActRegion::City);
                for _ in 0..prior_combats {
                    crate::coupled_rng::begin_combat("combat");
                }
                let action = run
                    .event
                    .as_ref()
                    .unwrap()
                    .actions(&run.items, run.character)
                    .unwrap()
                    .into_iter()
                    .find(|action| action.key == "spin")
                    .unwrap();
                run = run.step(&RunAction::Event(action)).unwrap();
                let initial = run.items.state.die.face.unwrap();
                let reroll = run
                    .legal_actions()
                    .unwrap()
                    .into_iter()
                    .find_map(|action| match action {
                        RunAction::Item(RunItemAction::Shared(CombatAction::DieControl {
                            id,
                            choice,
                        })) => Some((id, choice)),
                        _ => None,
                    })
                    .unwrap();
                run = run
                    .step(&RunAction::Item(RunItemAction::Shared(
                        CombatAction::DieControl {
                            id: reroll.0,
                            choice: reroll.1,
                        },
                    )))
                    .unwrap();
                (initial, run.items.state.die.face.unwrap())
            }
        }
        assert_eq!(run_event(1), run_event(2));
    }

    #[test]
    fn ascension_start_and_act_transitions_match_board_game_rules() {
        let cat = bg_catalog();
        // Ascension 9: A2 (-1 max_hp), A4 (2 potion slots), A5 (Ascender's Bane), A6 (+4 heal on act transition), A9 (-1 current hp)
        let items =
            Run::starter_items(&cat, Character::Ironclad, RunItemsOptions::default()).unwrap();
        let maps = three_act_minimal_maps();
        let mut run = Run::new(
            cat.clone(),
            items,
            maps,
            RunOptions {
                character: Some(Character::Ironclad),
                seed: 123,
                ascension: 9,
                neow: false,
                ..RunOptions::default()
            },
        )
        .unwrap();

        let p = run.items.state.actor("player").unwrap();
        assert_eq!(p.max_hp, 9);
        assert_eq!(p.hp, 8);
        assert_eq!(run.items.state.potions["player"].limit, 2);
        assert_eq!(run.items.deck.len(), 11);
        let top_copy = &run.items.deck[0];
        assert_eq!(
            run.items
                .catalog
                .card_in_state(&run.items.state, top_copy)
                .unwrap()
                .key,
            "BGAscendersBane"
        );

        // Damage player to 2 HP before advancing to City -> heals min(2 + 4, 9) = 6
        let mut damaged = run.items.state.actor("player").unwrap().clone();
        damaged.hp = 2;
        run.items.state.put_actor("player", damaged).unwrap();

        let run = run.step(&RunAction::EnterRoom("start".to_owned())).unwrap();
        let run = run.step(&RunAction::BeginCombat).unwrap();
        let run = finish_pending_combat(run, true);
        // Drain rewards so Travel allows entering boss
        let mut run = run;
        while let Some(a) = run.legal_actions().unwrap().into_iter().find(|a| {
            matches!(
                a,
                RunAction::Reward(
                    RewardAction::ClaimGoldReward
                        | RewardAction::SkipReward(_)
                        | RewardAction::SkipBonusPotion(_)
                )
            )
        }) {
            run = run.step(&a).unwrap();
        }
        let run = run.step(&RunAction::EnterRoom("boss".to_owned())).unwrap();
        let run = run.step(&RunAction::BeginCombat).unwrap();
        let mut run = finish_pending_combat(run, true);
        while let Some(a) = run.legal_actions().unwrap().into_iter().find(|a| {
            matches!(
                a,
                RunAction::Reward(
                    RewardAction::ClaimGoldReward
                        | RewardAction::SkipReward(_)
                        | RewardAction::SkipBonusPotion(_)
                )
            )
        }) {
            run = run.step(&a).unwrap();
        }
        assert_eq!(run.phase, RunPhase::BossDefeated);
        let run = run.step(&RunAction::AdvanceRegion).unwrap();
        assert_eq!(run.region, ActRegion::City);
        assert_eq!(run.items.state.actor("player").unwrap().hp, 6);
        assert_eq!(run.phase, RunPhase::Entry);
    }

    #[test]
    fn burning_elite_deals_burn_cards_and_grants_emerald_key() {
        let cat = bg_catalog();
        let items =
            Run::starter_items(&cat, Character::Silent, RunItemsOptions::default()).unwrap();
        let map = RunMap::new(
            vec![
                RunMapRoom {
                    key: "start".to_owned(),
                    kind: RoomKind::Combat,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "elite".to_owned(),
                    kind: RoomKind::Combat,
                    row: 1,
                    token: true,
                    token_back: Some(TokenColor::Dark),
                    burning: false,
                },
                RunMapRoom {
                    key: "boss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 2,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![
                ("start".to_owned(), "elite".to_owned()),
                ("elite".to_owned(), "boss".to_owned()),
            ],
            "start".to_owned(),
        )
        .unwrap();
        let maps = BTreeMap::from([(ActRegion::Exordium, map)]);
        let run = Run::new(
            cat.clone(),
            items,
            maps,
            RunOptions {
                character: Some(Character::Silent),
                seed: 1,
                act_four_unlocked: true,
                ..RunOptions::default()
            },
        )
        .unwrap();
        assert!(run.maps[&ActRegion::Exordium].rooms["elite"].burning);

        // Travel through start combat to elite
        let run = run.step(&RunAction::EnterRoom("start".to_owned())).unwrap();
        let run = run.step(&RunAction::BeginCombat).unwrap();
        let mut run = finish_pending_combat(run, true);
        while let Some(a) = run.legal_actions().unwrap().into_iter().find(|a| {
            matches!(
                a,
                RunAction::Reward(
                    RewardAction::ClaimGoldReward
                        | RewardAction::SkipReward(_)
                        | RewardAction::SkipBonusPotion(_)
                )
            )
        }) {
            run = run.step(&a).unwrap();
        }
        let run = run.step(&RunAction::EnterRoom("elite".to_owned())).unwrap();
        let run = run.step(&RunAction::BeginCombat).unwrap();
        let combat = run.combat.as_ref().unwrap();
        let zones = combat.state.zones("player").unwrap();
        assert!(crate::belief::accounted(combat).unwrap());
        let mut draw_members = zones.draw.clone();
        draw_members.sort();
        assert_eq!(zones.known_draw, draw_members);
        // 2 temporary BGBurns added to combat cards + 10 Dazed + 34 Burn in supply
        let mut burn_in_combat = 0;
        let mut dazed_in_supply = 0;
        let mut burn_in_supply = 0;
        for copy in zones
            .draw
            .iter()
            .chain(zones.hand.iter())
            .chain(zones.discard.iter())
        {
            if combat
                .catalog
                .card_in_state(&combat.state, copy)
                .unwrap()
                .key
                == "BGBurn"
            {
                burn_in_combat += 1;
            }
        }
        for copy in &zones.supply {
            match combat
                .catalog
                .card_in_state(&combat.state, copy)
                .unwrap()
                .key
                .as_str()
            {
                "BGDazed" => dazed_in_supply += 1,
                "BGBurn" => burn_in_supply += 1,
                _ => {}
            }
        }
        assert_eq!(burn_in_combat, 2);
        assert_eq!(dazed_in_supply, 10);
        assert_eq!(burn_in_supply, 34);

        let run = finish_pending_combat(run, true);
        assert!(run.act_keys.contains(&ActKey::Emerald));
    }

    #[test]
    fn act_keys_recall_sapphire_and_ending_unlock() {
        let cat = bg_catalog();
        let items =
            Run::starter_items(&cat, Character::Watcher, RunItemsOptions::default()).unwrap();
        let map = RunMap::new(
            vec![
                RunMapRoom {
                    key: "start".to_owned(),
                    kind: RoomKind::Campfire,
                    row: 0,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "tre".to_owned(),
                    kind: RoomKind::Treasure,
                    row: 1,
                    token: false,
                    token_back: None,
                    burning: false,
                },
                RunMapRoom {
                    key: "boss".to_owned(),
                    kind: RoomKind::Boss,
                    row: 2,
                    token: false,
                    token_back: None,
                    burning: false,
                },
            ],
            vec![
                ("start".to_owned(), "tre".to_owned()),
                ("tre".to_owned(), "boss".to_owned()),
            ],
            "start".to_owned(),
        )
        .unwrap();
        let beyond = single_room_map("bboss", RoomKind::Boss);
        let mut run = Run::new(
            cat.clone(),
            items,
            BTreeMap::from([(ActRegion::Exordium, map), (ActRegion::Beyond, beyond)]),
            RunOptions {
                character: Some(Character::Watcher),
                seed: 5,
                act_four_unlocked: true,
                act_keys: vec![ActKey::Emerald],
                ..RunOptions::default()
            },
        )
        .unwrap();

        run = run.step(&RunAction::EnterRoom("start".to_owned())).unwrap();
        assert!(run.legal_actions().unwrap().contains(&RunAction::Recall));
        run = run.step(&RunAction::Recall).unwrap();
        assert!(run.act_keys.contains(&ActKey::Ruby));

        run = run.step(&RunAction::EnterRoom("tre".to_owned())).unwrap();
        assert!(run
            .legal_actions()
            .unwrap()
            .contains(&RunAction::ClaimSapphire));
        run = run.step(&RunAction::ClaimSapphire).unwrap();
        run = run.step(&RunAction::FinishRoom).unwrap();
        assert_eq!(
            run.act_keys,
            vec![ActKey::Emerald, ActKey::Ruby, ActKey::Sapphire]
        );
    }

    #[test]
    fn a13_beyond_requires_double_boss_and_ignores_ending_until_second_defeated() {
        let cat = bg_catalog();
        let items =
            Run::starter_items(&cat, Character::Ironclad, RunItemsOptions::default()).unwrap();
        let mut run = Run::new(
            cat.clone(),
            items,
            three_act_minimal_maps(),
            RunOptions {
                character: Some(Character::Ironclad),
                seed: 9,
                ascension: 13,
                act_four_unlocked: true,
                act_keys: vec![ActKey::Emerald, ActKey::Ruby, ActKey::Sapphire],
                ..RunOptions::default()
            },
        )
        .unwrap();

        // Jump straight to Beyond boss room at A13
        run = run.enter_region(ActRegion::Beyond).unwrap();
        run = run.step(&RunAction::EnterRoom("b0".to_owned())).unwrap();
        run = run.step(&RunAction::BeginCombat).unwrap();
        run = finish_pending_combat(run, true);
        while let Some(a) = run.legal_actions().unwrap().into_iter().find(|a| {
            matches!(
                a,
                RunAction::Reward(
                    RewardAction::ClaimGoldReward
                        | RewardAction::SkipReward(_)
                        | RewardAction::SkipBonusPotion(_)
                )
            )
        }) {
            run = run.step(&a).unwrap();
        }
        run = run.step(&RunAction::EnterRoom("bboss".to_owned())).unwrap();
        run = run.step(&RunAction::BeginCombat).unwrap();
        let first_boss = run.active_encounter.as_ref().unwrap().1.clone();
        run = finish_pending_combat(run, true);
        assert_eq!(run.bosses_defeated, 1);
        assert_eq!(run.phase, RunPhase::Encounter);

        // Drain first boss rewards then fight second Beyond boss
        while let Some(a) = run.legal_actions().unwrap().into_iter().find(|a| {
            matches!(
                a,
                RunAction::Reward(
                    RewardAction::ClaimGoldReward
                        | RewardAction::SkipReward(_)
                        | RewardAction::SkipBonusPotion(_)
                )
            )
        }) {
            run = run.step(&a).unwrap();
        }
        assert_eq!(run.phase, RunPhase::Encounter);
        run = run.step(&RunAction::BeginCombat).unwrap();
        let second_boss = run.active_encounter.as_ref().unwrap().1.clone();
        assert_ne!(first_boss, second_boss);
        run = finish_pending_combat(run, true);
        assert_eq!(run.bosses_defeated, 2);
        assert_eq!(run.phase, RunPhase::BossDefeated);
    }

    #[test]
    fn lethal_event_transitions_run_to_lost() {
        let cat = bg_catalog();
        let mut items =
            Run::starter_items(&cat, Character::Ironclad, RunItemsOptions::default()).unwrap();
        let mut player = items.state.actor("player").unwrap().clone();
        player.hp = 2;
        items.state.put_actor("player", player).unwrap();

        let lethal_def = RunEventDefinition {
            struct_tag: StructTag::default(),
            key: "lethal_probe".to_owned(),
            options: vec![RunEventOption {
                struct_tag: StructTag::default(),
                key: "die_now".to_owned(),
                effects: vec![crate::catalog::RunEventRule {
                    struct_tag: StructTag::default(),
                    op: "lose_hp".to_owned(),
                    amount: Quantity::literal("hp", 5),
                    card_tag: None,
                    card_rarity: None,
                    die_success: None,
                    relic: None,
                    character: None,
                    rarities: vec![],
                }],
                next_stage: None,
                required_relic: None,
                required_potion: None,
                die_success: None,
                revealed_card_slot: None,
                encounter: None,
                combat_reward: None,
                excluded_character: None,
                stage: "intro".to_owned(),
                min_gold: 0,
                min_transforms: 0,
                min_upgrades: 0,
                min_cards: 0,
                min_relics: 0,
                min_potions: 0,
                die_faces: vec![],
                no_removable_revealed: false,
                encounter_room: false,
                opens_shop: false,
            }],
            first_skip_option: None,
            reveal_cards: 0,
            select_relic: None,
            locks_relic_activation: false,
            first_floor_skip: false,
        };
        let mut run = Run::new(
            cat,
            items,
            BTreeMap::from([(ActRegion::Exordium, single_room_map("e", RoomKind::Event))]),
            RunOptions {
                character: Some(Character::Ironclad),
                seed: 1,
                ..RunOptions::default()
            },
        )
        .unwrap();
        let (ev, rng) = RunEventState::reveal(lethal_def, &run.items, run.rng, None).unwrap();
        run.rng = rng;
        run.event = Some(ev);
        run.phase = RunPhase::Event;

        let run = run
            .step(&RunAction::Event(EventAction {
                key: "die_now".to_owned(),
                payment: None,
            }))
            .unwrap();
        assert_eq!(run.phase, RunPhase::Lost);
        assert!(run.legal_actions().unwrap().is_empty());
    }

    #[test]
    fn model_observation_and_preview_transition_cover_boundaries_and_combat() {
        let run = Run::board_game_seeded(
            bg_catalog(),
            Character::Ironclad,
            BoardGameOptions {
                seed: 11,
                neow: Some(false),
                ..BoardGameOptions::default()
            },
        )
        .unwrap();
        let obs = crate::model_observation::observe_run(&run).unwrap();
        assert_eq!(obs["phase"], "entry");
        assert_eq!(obs["region"], "exordium");
        assert!(obs["boss"].is_object());
        let legal = run.legal_actions().unwrap();
        assert_eq!(legal.len(), 1);
        let enter = legal.into_iter().next().unwrap();
        let run = match run.clone().preview_transition(&enter).unwrap() {
            RunTransition::RunResolved { run, .. } => run,
            other => panic!("unexpected transition: {other:?}"),
        };
        assert_eq!(
            crate::model_observation::observe_run(&run).unwrap()["phase"],
            "encounter"
        );
        match run
            .clone()
            .preview_transition(&RunAction::BeginCombat)
            .unwrap()
        {
            RunTransition::RunBlocked { boundary, .. } => assert_eq!(boundary, "encounter_setup"),
            other => panic!("unexpected transition: {other:?}"),
        }
        let run = run.step(&RunAction::BeginCombat).unwrap();
        let obs_c = crate::model_observation::observe_run(&run).unwrap();
        assert_eq!(obs_c["phase"], "combat");
        assert!(obs_c["combat"].is_object());
    }
}
