//! Shared run inventory, master deck, relic hooks, potion rewards, event die, and
//! mid-combat item handoff engine matching Elixir `Spire.RunItems` (`sim/lib/spire/run_items.ex`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::{
    CardBonus, CardCostSpec, CardFilter, CardPlayRule, CardPlayRuleConsume, CardPlayRuleCost,
    Condition, DieControl, Effect, EffectTarget, EnemyRecovery, EnemyRegrowth, HitBonus, HpLossCap,
    OrbModifier, PotionReward, PowerRestriction, Program, Quantity, QuantityExpr, Rule,
    RunItemEffect, RunItemHandoff, RunItemHook, StructTag, Target, Trigger,
};
use crate::catalog::{
    Card, Catalog, EncounterReward, EnemyDefinition, EnemyPattern, Potion, Power, Relic,
    ResetRetention,
};
use crate::codec::encode_combat_action;
use crate::combat::CombatOptions;
use crate::enemies::{m2b_host, EncounterOps, EncounterRewardOps};
use crate::eval::{eval_card_filter, eval_quantity, Bindings};
use crate::powers::{DieControlOps, PowerChangeOps, PowerOps, RelicOps};
use crate::program::{bind_rule_targets, run, RunOptions};
use crate::resolver::{DieOps, TraceEvent, TransitionResult};
use crate::run_decks::{Character, DeckItem};
use crate::state::{State, Zones};
use crate::subsystems::PotionInventoryOps;
use crate::types::{
    Actor, ActorRole, Combat, CombatAction, CombatPhase, Die, OrbBoard, RuntimeRule, Stance,
};

/// Physical run supply deck identifier (`RunItems.@item_decks` + `RunItems.foreign_deck_kinds/0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RunItemDeckKind {
    Normal,
    Rare,
    Relic,
    Boss,
    Colorless,
    Curse,
    NormalIronclad,
    RareIronclad,
    NormalSilent,
    RareSilent,
    NormalDefect,
    RareDefect,
    NormalWatcher,
    RareWatcher,
}

impl RunItemDeckKind {
    pub const ALL: [Self; 14] = [
        Self::Normal,
        Self::Rare,
        Self::Relic,
        Self::Boss,
        Self::Colorless,
        Self::Curse,
        Self::NormalIronclad,
        Self::RareIronclad,
        Self::NormalSilent,
        Self::RareSilent,
        Self::NormalDefect,
        Self::RareDefect,
        Self::NormalWatcher,
        Self::RareWatcher,
    ];

    pub const FOREIGN: [Self; 8] = [
        Self::NormalIronclad,
        Self::RareIronclad,
        Self::NormalSilent,
        Self::RareSilent,
        Self::NormalDefect,
        Self::RareDefect,
        Self::NormalWatcher,
        Self::RareWatcher,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Normal => "normal",
            Self::Rare => "rare",
            Self::Relic => "relic",
            Self::Boss => "boss",
            Self::Colorless => "colorless",
            Self::Curse => "curse",
            Self::NormalIronclad => "normal_ironclad",
            Self::RareIronclad => "rare_ironclad",
            Self::NormalSilent => "normal_silent",
            Self::RareSilent => "rare_silent",
            Self::NormalDefect => "normal_defect",
            Self::RareDefect => "rare_defect",
            Self::NormalWatcher => "normal_watcher",
            Self::RareWatcher => "rare_watcher",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "normal" => Ok(Self::Normal),
            "rare" => Ok(Self::Rare),
            "relic" => Ok(Self::Relic),
            "boss" => Ok(Self::Boss),
            "colorless" => Ok(Self::Colorless),
            "curse" => Ok(Self::Curse),
            "normal_ironclad" => Ok(Self::NormalIronclad),
            "rare_ironclad" => Ok(Self::RareIronclad),
            "normal_silent" => Ok(Self::NormalSilent),
            "rare_silent" => Ok(Self::RareSilent),
            "normal_defect" => Ok(Self::NormalDefect),
            "rare_defect" => Ok(Self::RareDefect),
            "normal_watcher" => Ok(Self::NormalWatcher),
            "rare_watcher" => Ok(Self::RareWatcher),
            other => Err(format!("unknown run item deck kind: {other}")),
        }
    }

    pub const fn is_foreign(self) -> bool {
        matches!(
            self,
            Self::NormalIronclad
                | Self::RareIronclad
                | Self::NormalSilent
                | Self::RareSilent
                | Self::NormalDefect
                | Self::RareDefect
                | Self::NormalWatcher
                | Self::RareWatcher
        )
    }

    pub const fn for_character(ch: Character) -> (Self, Self) {
        match ch {
            Character::Ironclad => (Self::NormalIronclad, Self::RareIronclad),
            Character::Silent => (Self::NormalSilent, Self::RareSilent),
            Character::Defect => (Self::NormalDefect, Self::RareDefect),
            Character::Watcher => (Self::NormalWatcher, Self::RareWatcher),
        }
    }
}

/// Encounter reward item category (`Spire.EncounterReward`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EncounterRewardKind {
    Potion,
    Relic,
    Upgrade,
    Normal,
}

impl EncounterRewardKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Potion => "potion",
            Self::Relic => "relic",
            Self::Upgrade => "upgrade",
            Self::Normal => "normal",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "potion" => Ok(Self::Potion),
            "relic" => Ok(Self::Relic),
            "upgrade" => Ok(Self::Upgrade),
            "normal" => Ok(Self::Normal),
            other => Err(format!("unknown encounter reward kind: {other}")),
        }
    }

    pub fn reveal_rule(self, owner: &str) -> RunQueueItem {
        match self {
            Self::Potion => RunQueueItem::PotionReward(PotionReward {
                owner: Target::Id(owner.to_owned()),
                count: Quantity::literal("count", 1),
            }),
            Self::Relic => RunQueueItem::RunItemEffect(RunItemEffect::new(
                "relic_offer",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            )),
            Self::Upgrade => RunQueueItem::RunItemEffect(RunItemEffect::new(
                "upgrade_cards",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            )),
            Self::Normal => RunQueueItem::RunItemEffect(RunItemEffect::new(
                "normal_packs",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            )),
        }
    }
}

/// Physical deck provenance for an owned relic (`:relic | :boss`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RelicSource {
    Relic,
    Boss,
}

impl RelicSource {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Relic => "relic",
            Self::Boss => "boss",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "relic" => Ok(Self::Relic),
            "boss" => Ok(Self::Boss),
            other => Err(format!("unknown relic source: {other}")),
        }
    }

    pub const fn as_deck_kind(self) -> RunItemDeckKind {
        match self {
            Self::Relic => RunItemDeckKind::Relic,
            Self::Boss => RunItemDeckKind::Boss,
        }
    }
}

/// Owned relic runtime entry stored in `RunItems.relics`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct OwnedRelic {
    pub relic: Relic,
    pub charges: Option<i64>,
    pub source: Option<RelicSource>,
}

/// Card selection operation for `RunItemPending::Cards`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RunOfferCardOp {
    UpgradeCards,
    RemoveCards,
    TransformCards,
}

impl RunOfferCardOp {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::UpgradeCards => "upgrade_cards",
            Self::RemoveCards => "remove_cards",
            Self::TransformCards => "transform_cards",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "upgrade_cards" => Ok(Self::UpgradeCards),
            "remove_cards" => Ok(Self::RemoveCards),
            "transform_cards" => Ok(Self::TransformCards),
            other => Err(format!("unknown run card offer op: {other}")),
        }
    }
}

/// Revealed reward entry inside a `RunItemPending::Pack` offer.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RunOfferItem {
    Card(Card),
    Relic(Relic),
}

/// Revealed Courier purchase deck choice (`:potion | :relic`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PurchaseDeckKind {
    Potion,
    Relic,
}

impl PurchaseDeckKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Potion => "potion",
            Self::Relic => "relic",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "potion" => Ok(Self::Potion),
            "relic" => Ok(Self::Relic),
            other => Err(format!("unknown purchase deck kind: {other}")),
        }
    }
}

/// Revealed Courier purchase candidate (`%Relic{}` or `%Potion{}`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum PurchaseItem {
    Relic(Relic),
    Potion(Potion),
}

/// Pending interactive run-level item decision (`RunItems.pending`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RunItemPending {
    Pack {
        kind: RunItemDeckKind,
        cards: Vec<RunOfferItem>,
        sources: Vec<RunItemDeckKind>,
        packs: usize,
        size: usize,
        minimum: usize,
        upgraded: bool,
    },
    Cards {
        op: RunOfferCardOp,
        candidates: Vec<String>,
        minimum: usize,
        maximum: usize,
    },
    Purchase {
        item: PurchaseItem,
    },
    PurchaseDeck {
        decks: Vec<PurchaseDeckKind>,
    },
    EventDie,
    Gold {
        amount: Quantity,
    },
    Rooms {
        targets: Vec<String>,
    },
}

/// Queued run-level effect in `RunItems.queue`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RunQueueItem {
    RunItemEffect(RunItemEffect),
    Effect(Effect),
    PotionReward(PotionReward),
    DiscardRelic { source: RelicSource, relic: Relic },
}

/// Legal/steppable run-level item actions (`RunItems.legal_actions` / `RunItems.step`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum RunItemAction {
    ClaimGold,
    SkipEncounterGold,
    SkipRunReward,
    BuyItem,
    SkipItemPurchase,
    LockEventDie,
    JumpRoom(String),
    ClaimRunReward(usize),
    ChooseRunCards(Vec<String>),
    SelectItemDeck(PurchaseDeckKind),
    RevealEncounterReward(EncounterRewardKind),
    SkipEncounterReward(EncounterRewardKind),
    Shared(CombatAction),
}

/// Configuration options for `RunItems::new`.
#[derive(Debug, Clone, Default)]
pub struct RunItemsOptions {
    pub decks: BTreeMap<String, Vec<DeckItem>>,
    pub relics: Vec<(Relic, Option<RelicSource>)>,
    pub potion_deck: Option<Vec<Potion>>,
    pub bottled: Vec<String>,
    pub room_targets: Vec<String>,
    pub relic_history: Option<BTreeSet<String>>,
}

/// Options passed to `RunItems::begin_combat` (`seed`, `temporary_cards`, `supply_cards`,
/// `supply`, `carry_event_die_uses`, plus `CombatOptions`).
#[derive(Debug, Clone, Default)]
pub struct BeginCombatOptions {
    pub seed: i64,
    pub supply: Vec<String>,
    pub temporary_cards: Vec<Card>,
    pub supply_cards: Vec<Card>,
    pub carry_event_die_uses: bool,
    pub combat: CombatOptions,
}

/// Encounter payload passed to `RunItems::begin_encounter`.
#[derive(Debug, Clone, PartialEq)]
pub struct RunEncounter {
    pub members: Vec<(EnemyDefinition, usize)>,
    pub boss_indices: Vec<usize>,
    pub reward: Option<EncounterReward>,
    pub ascension: u8,
    pub seed: i64,
    pub carry_event_die_uses: bool,
}

/// Out-of-combat player run inventory, relics, master deck, reward queue, and combat handoff
/// (`Spire.RunItems`, all 18 fields).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RunItems {
    pub owner: String,
    pub state: State,
    pub catalog: Catalog,
    pub deck: Vec<String>,
    pub bottled: Vec<String>,
    pub relics: BTreeMap<String, OwnedRelic>,
    pub relic_history: BTreeSet<String>,
    pub order: Vec<String>,
    pub decks: BTreeMap<String, Vec<DeckItem>>,
    pub queue: Vec<RunQueueItem>,
    pub pending: Option<RunItemPending>,
    pub combat_item: Option<RunItemHandoff>,
    pub active_encounter: Option<u64>,
    pub encounter_items: Vec<EncounterRewardKind>,
    pub encounter_gold: i64,
    pub encounter_sequence: u64,
    pub room_jump: Option<String>,
    pub room_targets: Vec<String>,
}

impl RunItemEffect {
    pub fn new(
        op: impl Into<String>,
        amount: Option<Quantity>,
        filter: Option<CardFilter>,
        minimum: i64,
    ) -> Self {
        Self {
            struct_tag: StructTag::default(),
            op: op.into(),
            amount,
            filter,
            minimum,
        }
    }
}

impl RunItems {
    /// Constructs and validates a `RunItems` shell matching `Spire.RunItems.new/4`.
    #[inline(never)]
    pub fn new(
        mut state: State,
        owner: impl Into<String>,
        catalog: Catalog,
        deck: Vec<String>,
        opts: RunItemsOptions,
    ) -> Result<Self, String> {
        let owner = owner.into();
        if state.actors.len() != 1
            || !state
                .actors
                .get(&owner)
                .is_some_and(|a| a.role == ActorRole::Player)
        {
            return Err("run requires a solo player state".to_owned());
        }
        Catalog::validate_instances(&state, Some(&catalog))?;
        for copy in &deck {
            let _ = catalog.card_in_state(&state, copy)?;
        }
        let mut uniq_deck = BTreeSet::new();
        for copy in &deck {
            if !uniq_deck.insert(copy.as_str()) {
                return Err("run deck copies must be unique".to_owned());
            }
        }

        if let Some(potion_deck) = opts.potion_deck {
            state = PotionInventoryOps::put_deck(state, potion_deck);
        }

        let decks = normalize_decks(opts.decks)?;
        let mut bottled = opts.bottled;
        validate_bottled(&bottled, &deck)?;
        bottled.sort();
        bottled.dedup();

        let room_targets = dedup_strings(opts.room_targets);

        let mut run_items = Self {
            owner,
            state,
            catalog,
            deck,
            bottled,
            relics: BTreeMap::new(),
            relic_history: opts.relic_history.unwrap_or_default(),
            order: Vec::new(),
            decks,
            queue: Vec::new(),
            pending: None,
            combat_item: None,
            active_encounter: None,
            encounter_items: Vec::new(),
            encounter_gold: 0,
            encounter_sequence: 0,
            room_jump: None,
            room_targets,
        };

        for (relic, source) in opts.relics {
            run_items.equip(relic, source)?;
        }

        Ok(run_items)
    }

    /// Validates deserialized or mutated `RunItems` invariants matching `RunItems.validate!`.
    #[inline(never)]
    pub fn validate(&self) -> Result<(), String> {
        if self.state.actors.len() != 1
            || !self
                .state
                .actors
                .get(&self.owner)
                .is_some_and(|a| a.role == ActorRole::Player)
        {
            return Err("run requires a solo player state".to_owned());
        }
        Catalog::validate_instances(&self.state, Some(&self.catalog))?;
        for copy in &self.deck {
            let _ = self.catalog.card_in_state(&self.state, copy)?;
        }
        let mut uniq = BTreeSet::new();
        for copy in &self.deck {
            if !uniq.insert(copy.as_str()) {
                return Err("run deck copies must be unique".to_owned());
            }
        }
        validate_bottled(&self.bottled, &self.deck)?;

        let relic_keys: BTreeSet<&str> = self.relics.keys().map(String::as_str).collect();
        let order_keys: BTreeSet<&str> = self.order.iter().map(String::as_str).collect();
        if order_keys.len() != self.order.len() || relic_keys != order_keys {
            return Err("run relic order must match owned relics".to_owned());
        }
        for key in &self.order {
            if !self.relic_history.contains(key) {
                return Err("owned relics must appear in relic_history".to_owned());
            }
        }
        for key in self.decks.keys() {
            let _ = RunItemDeckKind::from_str(key)?;
        }
        if let Some(active) = self.active_encounter {
            if active == 0 || active != self.encounter_sequence {
                return Err("active_encounter must match encounter_sequence".to_owned());
            }
        }
        if self.encounter_gold < 0 {
            return Err("encounter_gold must be non-negative".to_owned());
        }
        Ok(())
    }

    pub fn settled(&self) -> bool {
        self.pending.is_none()
            && self.queue.is_empty()
            && self.encounter_gold == 0
            && self.encounter_items.is_empty()
            && PotionInventoryOps::offers(&self.state, &self.owner).is_empty()
    }

    fn ensure_settled(&self) -> Result<(), String> {
        if self.settled() {
            Ok(())
        } else {
            Err("resolve pending item decisions first".to_owned())
        }
    }

    /// Equips a relic, storing charges, triggering `:equip` run hooks, and discarding if `consume_on: :equip`.
    #[inline(never)]
    pub fn equip(&mut self, relic: Relic, source: Option<RelicSource>) -> Result<(), String> {
        self.ensure_settled()?;
        self.acquire_relic(relic, source)?;
        self.advance()
    }

    /// Equips a relic directly onto the queue (`RunItems.acquire_relic/3`) without draining pending work first.
    #[inline(never)]
    pub fn acquire_relic(
        &mut self,
        relic: Relic,
        source: Option<RelicSource>,
    ) -> Result<(), String> {
        if relic.inventory_marker {
            return Ok(());
        }

        if self.relics.contains_key(&relic.key) {
            return Err(format!("duplicate owned relic: {}", relic.key));
        }

        self.relic_history.insert(relic.key.clone());

        let mut rules: Vec<RunQueueItem> = hooks(&relic, "equip")
            .into_iter()
            .chain(hooks(&relic, "after_relic_offers"))
            .map(rule_to_queue_item)
            .collect::<Result<Vec<_>, _>>()?;

        if relic.consume_on.as_deref() == Some("equip") {
            rules.extend(discard_rules(source, relic));
            rules.append(&mut self.queue);
            self.queue = rules;
            return Ok(());
        }

        let charges = match &relic.charges {
            Some(q) => Some(eval_quantity(q, &self.state, None, &m2b_host())?),
            None => None,
        };
        let key = relic.key.clone();
        let entry = OwnedRelic {
            relic: relic.clone(),
            charges,
            source,
        };

        let host = m2b_host();
        self.state = RelicOps::install(
            std::mem::replace(&mut self.state, placeholder_state()),
            &self.owner,
            &relic,
            &host,
        )?;
        self.relics.insert(key.clone(), entry);
        self.order.push(key);
        rules.append(&mut self.queue);
        self.queue = rules;
        Ok(())
    }

    /// Discards a relic into `decks[source]` if `source` is `Some`.
    pub fn discard_relic(&mut self, source: Option<RelicSource>, relic: Relic) {
        if let Some(src) = source {
            self.decks
                .entry(src.as_str().to_owned())
                .or_default()
                .push(DeckItem::Relic(relic));
        }
    }

    fn discard_owned(&mut self, key: &str) -> Result<(), String> {
        let entry = self
            .relics
            .get(key)
            .cloned()
            .ok_or_else(|| format!("unknown owned relic: {key}"))?;
        self.forget(key)?;
        self.discard_relic(entry.source, entry.relic);
        Ok(())
    }

    fn forget(&mut self, key: &str) -> Result<(), String> {
        let host = m2b_host();
        self.state = RelicOps::uninstall(
            std::mem::replace(&mut self.state, placeholder_state()),
            &self.owner,
            key,
            &host,
        )?;
        self.relics.remove(key);
        self.order.retain(|k| k != key);
        Ok(())
    }

    /// Queues room or run rewards after any already scheduled effects (`RunItems.resolve_effects/2`).
    #[inline(never)]
    pub fn resolve_effects(&mut self, effects: Vec<RunQueueItem>) -> Result<(), String> {
        self.queue.extend(effects);
        self.advance()
    }

    /// Constructs a fresh combat `State` and enters `Combat` without modifying `self` (`RunItems.begin_combat/4`).
    #[inline(never)]
    pub fn begin_combat(
        &self,
        enemies: BTreeMap<String, Actor>,
        enemy_order: Vec<String>,
        enemy_rules: BTreeMap<String, EnemyPattern>,
        opts: BeginCombatOptions,
    ) -> Result<Combat, String> {
        let mut combat_opts = opts.combat;
        let combat_state = self.build_combat_state(
            enemies,
            opts.seed,
            &opts.supply,
            &opts.temporary_cards,
            &opts.supply_cards,
            opts.carry_event_die_uses,
        )?;
        let mut installed: Vec<Relic> = self.owned_relics().into_iter().cloned().collect();
        installed.extend(combat_opts.relics);
        combat_opts.relics = installed;
        Combat::new(
            combat_state,
            self.catalog.clone(),
            self.owner.clone(),
            enemy_order,
            enemy_rules,
            combat_opts,
        )
    }

    /// Prepares and enters a solo combat encounter (`RunItems.begin_encounter/3`), incrementing
    /// `encounter_sequence` and installing owned relics + master deck.
    #[inline(never)]
    pub fn begin_encounter(mut self, encounter: RunEncounter) -> Result<(Self, Combat), String> {
        self.ensure_settled()?;
        if self.active_encounter.is_some() {
            return Err("finish the active run encounter first".to_owned());
        }
        self.encounter_sequence += 1;
        let seq = self.encounter_sequence;
        self.active_encounter = Some(seq);
        self.encounter_items.clear();
        self.encounter_gold = 0;

        let combat_state = self.build_combat_state(
            BTreeMap::new(),
            encounter.seed,
            &[],
            &[],
            &[],
            encounter.carry_event_die_uses,
        )?;
        let prepared = EncounterOps::prepare(
            combat_state,
            &self.owner,
            &encounter.members,
            &encounter.boss_indices,
            encounter.reward,
            encounter.ascension,
        )?;
        let mut combat_opts = CombatOptions {
            encounter_reward: prepared.encounter_reward.clone(),
            run_encounter: Some(
                i64::try_from(seq).map_err(|_| "encounter sequence overflow".to_owned())?,
            ),
            ..CombatOptions::default()
        };
        let mut installed: Vec<Relic> = self.owned_relics().into_iter().cloned().collect();
        installed.extend(combat_opts.relics);
        combat_opts.relics = installed;
        let combat = Combat::new(
            prepared.state,
            self.catalog.clone(),
            prepared.player,
            prepared.enemy_order,
            prepared.enemy_rules,
            combat_opts,
        )?;
        Ok((self, combat))
    }

    #[inline(never)]
    fn build_combat_state(
        &self,
        mut actors: BTreeMap<String, Actor>,
        seed: i64,
        supply: &[String],
        temporary_cards: &[Card],
        supply_cards: &[Card],
        carry_event_die_uses: bool,
    ) -> Result<State, String> {
        let player = self.state.actor(&self.owner)?.clone();
        actors.insert(self.owner.clone(), player);
        let mut state = State::new(actors, seed)?;
        let mut keep_instances: BTreeSet<&str> = self.deck.iter().map(String::as_str).collect();
        for copy in supply {
            keep_instances.insert(copy.as_str());
        }
        state.card_instances = self
            .state
            .card_instances
            .iter()
            .filter(|(k, _)| keep_instances.contains(k.as_str()))
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect();
        state.next_card_instance = self.state.next_card_instance;
        copy_player_resources(&mut state, &self.state, &self.owner)?;

        if carry_event_die_uses {
            let mut ids = BTreeSet::new();
            for relic in self.owned_relics() {
                if relic.die_control.is_some() {
                    ids.insert(PowerChangeOps::item_key("relic", &relic.key)?);
                }
            }
            state.die_control_uses = self
                .state
                .die_control_uses
                .iter()
                .filter(|(k, _)| ids.contains(k.as_str()))
                .map(|(k, v)| (k.clone(), *v))
                .collect();
        }

        let mut temporary = Vec::with_capacity(temporary_cards.len());
        for card in temporary_cards {
            temporary.push(self.catalog.instantiate(&mut state, card.clone())?);
        }
        let mut supplied = Vec::with_capacity(supply_cards.len());
        for card in supply_cards {
            supplied.push(self.catalog.instantiate(&mut state, card.clone())?);
        }

        let mut zones = Zones::new();
        let mut draw_pile: Vec<String> = self
            .deck
            .iter()
            .filter(|c| !self.bottled.contains(c))
            .cloned()
            .collect();
        draw_pile.extend(self.bottled.iter().cloned());
        draw_pile.extend(temporary);
        zones.draw = draw_pile;
        zones.supply = supply.iter().cloned().chain(supplied).collect();
        state.put_zones(&self.owner, zones)?;
        Ok(state)
    }

    /// Carries durable player HP/gold/potions/rng back out of a finished `Combat` into `RunItems`.
    #[inline(never)]
    pub fn finish_combat(self, combat: &Combat) -> Result<Self, String> {
        self.finish_combat_with_options(combat, false)
    }

    #[inline(never)]
    pub fn finish_combat_with_options(
        mut self,
        combat: &Combat,
        carry_potion_offers: bool,
    ) -> Result<Self, String> {
        self.ensure_settled()?;
        if !matches!(combat.phase, CombatPhase::Won | CombatPhase::Lost) {
            return Err("combat must be won or lost before finishing".to_owned());
        }
        if combat.player != self.owner
            || (!carry_potion_offers
                && !PotionInventoryOps::offers(&combat.state, &self.owner).is_empty())
        {
            return Err("resolve combat potion offers first".to_owned());
        }
        if self.active_encounter != combat.run_encounter.map(|s| s as u64) {
            return Err("combat does not match the active run encounter".to_owned());
        }
        if combat.encounter_reward.is_some() && combat.run_encounter.is_none() {
            return Err("start rewarded encounters through begin_encounter".to_owned());
        }

        copy_player_resources(&mut self.state, &combat.state, &self.owner)?;
        let mut actor = self.state.actor(&self.owner)?.clone();
        actor.block = 0;
        actor.energy = 0;
        actor.strength = 0;
        actor.weak = 0;
        actor.vulnerable = 0;
        actor.miracles = 0;
        actor.orbs.clear();
        actor.hp_lost_this_turn = 0;
        actor.hp_loss_cap_remaining = None;
        self.state.put_actor(&self.owner, actor)?;
        self.state.put_stance(&self.owner, Stance::Neutral)?;
        self.state.rng = combat.state.rng;
        self.active_encounter = None;

        if combat.phase == CombatPhase::Won {
            if let Some(reward) = &combat.encounter_reward {
                self.encounter_gold = reward.gold;
                self.encounter_items = EncounterRewardOps::items(reward)
                    .into_iter()
                    .map(EncounterRewardKind::from_str)
                    .collect::<Result<Vec<_>, _>>()?;
            }
        }
        Ok(self)
    }

    /// Opens a mid-combat `RunItemHandoff` (e.g. `BGTheCourier`) requested by `combat.state.run_item_request`.
    #[inline(never)]
    pub fn open_combat_item(mut self, combat: &Combat) -> Result<Self, String> {
        self.ensure_settled()?;
        let handoff = combat
            .state
            .run_item_request
            .as_ref()
            .ok_or_else(|| "combat has no pending run item request".to_owned())?
            .clone();
        if combat.player != self.owner
            || handoff.owner != Target::Id(self.owner.clone())
            || self.combat_item.is_some()
        {
            return Err("combat item is already open or has a different owner".to_owned());
        }
        copy_player_resources(&mut self.state, &combat.state, &self.owner)?;
        self.combat_item = Some(handoff.clone());
        self.apply_rule(RunQueueItem::RunItemEffect(handoff.effect))?;
        self.advance()?;
        Ok(self)
    }

    #[inline(never)]
    fn unsuspended_item_combat(
        &self,
        combat: &Combat,
    ) -> Result<(Combat, Vec<crate::types::ReactionContinuation>), String> {
        let Some(request) = &self.combat_item else {
            return Err("combat item request has not been opened".to_owned());
        };
        if combat.state.run_item_request.as_ref() != Some(request) {
            return Err("combat item request has not been opened".to_owned());
        }
        let mut unsuspended = combat.clone();
        copy_player_resources(&mut unsuspended.state, &self.state, &self.owner)?;
        let total = unsuspended.state.reaction_continuations.len();
        let suspended_count = usize::try_from(request.suspended_frames.max(0)).unwrap_or(0);
        let active = total.saturating_sub(suspended_count);
        let suspended = unsuspended.state.reaction_continuations.split_off(active);
        unsuspended.state.run_item_request = None;
        Ok((unsuspended, suspended))
    }

    /// Legal actions during an active `combat_item` handoff (`RunItems.combat_item_actions/2`).
    #[inline(never)]
    pub fn combat_item_actions(&self, combat: &Combat) -> Result<Vec<RunItemAction>, String> {
        let (unsuspended, _) = self.unsuspended_item_combat(combat)?;
        if unsuspended.state.pending_choice.is_some()
            || !unsuspended.state.reactions.pending.is_empty()
        {
            return Ok(unsuspended
                .legal_actions()?
                .into_iter()
                .map(RunItemAction::Shared)
                .collect());
        }
        let mut run_actions = self.legal_actions()?;
        if self.pending.is_some() || PotionInventoryOps::offers(&self.state, &self.owner).is_empty()
        {
            Ok(run_actions)
        } else {
            for ca in unsuspended.legal_actions()? {
                if matches!(ca, CombatAction::UsePotion(_)) {
                    let wrapped = RunItemAction::Shared(ca);
                    if !run_actions.contains(&wrapped) {
                        run_actions.push(wrapped);
                    }
                }
            }
            Ok(run_actions)
        }
    }

    /// Steps one action during a mid-combat `combat_item` handoff (`RunItems.step_combat_item/3`).
    #[inline(never)]
    pub fn step_combat_item(
        mut self,
        blocked_combat: Combat,
        action: &RunItemAction,
    ) -> Result<(Self, Combat, Vec<TraceEvent>), String> {
        let allowed = self.combat_item_actions(&blocked_combat)?;
        if !allowed.contains(action) {
            return Err("illegal action during combat item purchase".to_owned());
        }
        let (unsuspended, frames) = self.unsuspended_item_combat(&blocked_combat)?;
        let request = self.combat_item.clone();
        let combat_choice_active = unsuspended.state.pending_choice.is_some()
            || !unsuspended.state.reactions.pending.is_empty();
        let mid_offer_use_potion =
            if let RunItemAction::Shared(ca @ CombatAction::UsePotion(_)) = action {
                self.pending.is_none() && unsuspended.legal_actions()?.contains(ca)
            } else {
                false
            };

        if combat_choice_active || mid_offer_use_potion {
            let RunItemAction::Shared(ca) = action else {
                return Err(
                    "expected shared combat action while resolving combat choice".to_owned(),
                );
            };
            let (mut next_combat, trace) = unsuspended.step(ca)?;
            copy_player_resources(&mut self.state, &next_combat.state, &self.owner)?;
            next_combat.state.run_item_request = request;
            next_combat.state.reaction_continuations.extend(frames);
            Ok((self, next_combat, trace))
        } else {
            self = self.step(action)?;
            Ok((self, blocked_combat, Vec::new()))
        }
    }

    /// Resumes `Combat` after a `combat_item` handoff settles (`RunItems.resume_combat_item/2`).
    #[inline(never)]
    pub fn resume_combat_item(mut self, mut combat: Combat) -> Result<(Self, Combat), String> {
        self.ensure_settled()?;
        let Some(request) = combat.state.run_item_request.as_ref() else {
            return Err("combat item's run decision has to be opened and resolved".to_owned());
        };
        if combat.player != self.owner
            || request.owner != Target::Id(self.owner.clone())
            || self.combat_item.as_ref() != Some(request)
        {
            return Err("combat item's run decision has to be opened and resolved".to_owned());
        }

        copy_player_resources(&mut combat.state, &self.state, &self.owner)?;
        let installed: BTreeSet<String> = PowerChangeOps::sources(&combat.state, &self.owner)
            .into_iter()
            .map(|(k, _)| k.to_owned())
            .collect();
        let host = m2b_host();
        for relic in self.owned_relics() {
            let item_key = PowerChangeOps::item_key("relic", &relic.key)?;
            if !installed.contains(&item_key) {
                combat.state = RelicOps::install(
                    std::mem::replace(&mut combat.state, placeholder_state()),
                    &self.owner,
                    relic,
                    &host,
                )?;
            }
        }
        combat.state.run_item_request = None;
        let (resumed_combat, _) = combat.resume_run_item()?;
        self.combat_item = None;
        Ok((self, resumed_combat))
    }

    /// Rests at a campfire: heals `3` + `:rest` relic hooks (`Regal Pillow`, `Dream Catcher`, `Peace Pipe`, etc.).
    #[inline(never)]
    pub fn rest(&mut self) -> Result<(), String> {
        self.rest_with_recovery(Quantity::literal("hp", 3))
    }

    #[inline(never)]
    pub fn rest_with_recovery(&mut self, recovery: Quantity) -> Result<(), String> {
        self.ensure_settled()?;
        if self.has_policy("block_rest") {
            return Err("Rest is blocked".to_owned());
        }
        if recovery.unit != "hp" {
            return Err("rest recovery must have hp unit".to_owned());
        }
        self.apply_effect_rule(Effect {
            op: "heal".to_owned(),
            target: EffectTarget::Target(Target::Id(self.owner.clone())),
            amount: recovery,
            source: None,
        })?;
        self.dispatch("rest")
    }

    /// Smiths (upgrades) one owned master-deck copy (`RunItems.smith/2`).
    #[inline(never)]
    pub fn smith_copy(&mut self, copy: &str) -> Result<(), String> {
        self.ensure_settled()?;
        if self.has_policy("block_smith") {
            return Err("Smith is blocked".to_owned());
        }
        if !self.deck.iter().any(|c| c == copy) {
            return Err("Smith requires an owned card".to_owned());
        }
        self.upgrade(copy)
    }

    /// Opens an interactive smith choice for up to 1 card (if not blocked by `Fusion Hammer`).
    #[inline(never)]
    pub fn smith(&mut self) -> Result<(), String> {
        if self.has_policy("block_smith") {
            return Err("Smith is blocked".to_owned());
        }
        self.resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
            "upgrade_cards",
            Some(Quantity::literal("count", 1)),
            None,
            0,
        ))])
    }

    /// Enters an event room: clears shared die + uses and optionally triggers `:event_entered` hooks.
    #[inline(never)]
    pub fn enter_event(&mut self, ending_region: bool) -> Result<(), String> {
        self.ensure_settled()?;
        let die = Die::default();
        die.validate()?;
        self.state.die = die;
        self.state.die_control_uses.clear();
        if ending_region {
            Ok(())
        } else {
            self.dispatch("event_entered")
        }
    }

    /// Rolls the shared 6-sided die for an event and enables die-control potions/relics.
    #[inline(never)]
    pub fn roll_event_die(&mut self) -> Result<(), String> {
        self.ensure_settled()?;
        let (die, next_rng) = DieOps::roll(self.state.rng);
        self.state.rng = next_rng;
        self.state.die = die;
        self.state = PotionInventoryOps::register_die_controls(
            std::mem::replace(&mut self.state, placeholder_state()),
            &self.owner,
        )?;
        self.pending = Some(RunItemPending::EventDie);
        Ok(())
    }

    /// Dispatches all `RunItemHook` effects matching `event` in `self.order` order (`:rest` | `:event_entered`).
    #[inline(never)]
    pub fn dispatch(&mut self, event: &str) -> Result<(), String> {
        self.ensure_settled()?;
        let mut effects = Vec::new();
        for key in &self.order {
            let entry = &self.relics[key];
            for rule in hooks(&entry.relic, event) {
                effects.push(rule_to_queue_item(rule)?);
            }
        }
        self.queue = effects;
        self.advance()
    }

    /// Activates a relic's `:manual` hook (e.g. `Astrolabe`, `Empty Cage`, `Calling Bell`, `Orrery`, `Tiny House`, `Neow's Lament` etc.).
    #[inline(never)]
    pub fn activate(&mut self, key: &str) -> Result<(), String> {
        self.ensure_settled()?;
        let entry = self
            .relics
            .get(key)
            .cloned()
            .ok_or_else(|| format!("unknown owned relic: {key}"))?;
        let rules = hooks(&entry.relic, "manual");
        if rules.is_empty() {
            return Err(format!("relic {key} has no manual run action"));
        }
        let mut queue = rules
            .into_iter()
            .map(rule_to_queue_item)
            .collect::<Result<Vec<_>, _>>()?;
        if entry.relic.consume_on.as_deref() == Some("manual") {
            self.forget(key)?;
            queue.extend(discard_rules(entry.source, entry.relic));
        }
        self.queue = queue;
        self.advance()
    }

    pub fn active_relics(&self) -> Vec<String> {
        self.order
            .iter()
            .filter(|key| !hooks(&self.relics[*key].relic, "manual").is_empty())
            .cloned()
            .collect()
    }

    pub fn payable_relic(&self, key: &str) -> bool {
        match self.relics.get(key) {
            Some(entry) => entry.relic.payment && entry.charges.map_or(true, |charges| charges > 0),
            None => false,
        }
    }

    pub fn pay_relic(&mut self, key: &str) -> Result<(), String> {
        self.ensure_settled()?;
        if !self.payable_relic(key) {
            return Err("relic cannot be used as payment".to_owned());
        }
        self.discard_owned(key)
    }

    pub fn can_ignore_path(&self, key: &str) -> bool {
        match self.relics.get(key) {
            Some(entry) if entry.charges.is_some_and(|c| c > 0) => hooks(&entry.relic, "move")
                .into_iter()
                .any(|rule| matches!(rule, Rule::RunItemEffect(e) if e.op == "ignore_paths")),
            _ => false,
        }
    }

    pub fn spend_path_charge(&mut self, key: &str) -> Result<(), String> {
        self.ensure_settled()?;
        if !self.can_ignore_path(key) {
            return Err("no map movement charge".to_owned());
        }
        self.spend_charge(key)
    }

    pub fn room_targets(&mut self, targets: Vec<String>) {
        self.room_targets = dedup_strings(targets);
    }

    pub fn owned_relics(&self) -> Vec<&Relic> {
        self.order.iter().map(|k| &self.relics[k].relic).collect()
    }

    pub fn policy(&self, policy: &str) -> bool {
        self.owned_relics().into_iter().any(|relic| {
            hooks(relic, "passive")
                .into_iter()
                .any(|rule| matches!(rule, Rule::RunItemEffect(e) if e.op == policy))
        })
    }

    /// Convenience alias used across M2b/M3 (`policy?`).
    pub fn has_policy(&self, policy: &str) -> bool {
        self.policy(policy)
    }

    pub fn spend_gold(&mut self, amount: i64) -> Result<(), String> {
        if amount < 0 {
            return Err("gold spent cannot be negative".to_owned());
        }
        let actor = self.state.actor(&self.owner)?.clone();
        if actor.gold < amount {
            return Err("insufficient gold".to_owned());
        }
        let next_actor = Actor {
            gold: actor.gold - amount,
            ..actor
        };
        self.state.put_actor(&self.owner, next_actor)
    }

    pub fn gain_gold(&mut self, amount: i64) -> Result<(), String> {
        if amount < 0 {
            return Err("gold gained cannot be negative".to_owned());
        }
        self.apply_effect_rule(Effect {
            op: "gain_gold".to_owned(),
            target: EffectTarget::Target(Target::Id(self.owner.clone())),
            amount: Quantity::literal("gold", amount),
            source: None,
        })
    }

    pub fn heal(&mut self, amount: i64) -> Result<(), String> {
        if amount < 0 {
            return Err("heal amount cannot be negative".to_owned());
        }
        self.apply_effect_rule(Effect {
            op: "heal".to_owned(),
            target: EffectTarget::Target(Target::Id(self.owner.clone())),
            amount: Quantity::literal("hp", amount),
            source: None,
        })
    }

    pub fn lose_hp(&mut self, amount: i64) -> Result<(), String> {
        if amount < 0 {
            return Err("HP loss cannot be negative".to_owned());
        }
        self.apply_effect_rule(Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(Target::Id(self.owner.clone())),
            amount: Quantity::literal("hp", amount),
            source: None,
        })
    }

    pub fn max_hp_change(&mut self, delta: i64) -> Result<(), String> {
        let (op, amount) = if delta >= 0 {
            ("gain_max_hp", delta)
        } else {
            ("lose_max_hp", -delta)
        };
        self.apply_effect_rule(Effect {
            op: op.to_owned(),
            target: EffectTarget::Target(Target::Id(self.owner.clone())),
            amount: Quantity::literal("hp", amount),
            source: None,
        })
    }

    /// Previews a card with acquisition-upgrade relics (`Molten Egg` / `Toxic Egg` / `Frozen Egg`)
    /// or pack upgrade override applied (`RunItems.preview_card/3`).
    pub fn preview_card(card: &Card, items: Option<&RunItems>, upgraded: bool) -> Card {
        if let Some(up) = &card.upgrade {
            let should_upgrade = upgraded
                || items.is_some_and(|r| matches!(r.acquisition_upgrader(card), Ok(Some(_))));
            if should_upgrade {
                return up.as_ref().clone();
            }
        }
        card.clone()
    }

    /// Obtains a card into the master deck, respecting `:block_curses` and Egg acquisition upgrades.
    #[inline(never)]
    pub fn obtain_card(&mut self, card: Card) -> Result<Option<String>, String> {
        self.add_card(card)
    }

    /// Obtains an optional pre-upgraded card when settled (`RunItems.obtain_card/3`).
    #[inline(never)]
    pub fn obtain_card_when_settled(
        &mut self,
        mut card: Card,
        upgraded: bool,
    ) -> Result<Option<String>, String> {
        self.ensure_settled()?;
        if upgraded {
            if let Some(up) = card.upgrade.as_ref() {
                card = up.as_ref().clone();
            }
        }
        self.add_card(card)
    }

    #[inline(never)]
    fn add_card(&mut self, card: Card) -> Result<Option<String>, String> {
        if card.kind == "curse" && self.has_policy("block_curses") {
            return Ok(None);
        }
        let final_card = self.upgrade_reward(card)?;
        let copy = self.catalog.instantiate(&mut self.state, final_card)?;
        self.deck.push(copy.clone());
        Ok(Some(copy))
    }

    /// Obtains a card from an explicit deck source, granting `BGPrismaticShard` if from a foreign deck.
    #[inline(never)]
    pub fn acquire_card(
        &mut self,
        card: Card,
        source: Option<RunItemDeckKind>,
    ) -> Result<Option<String>, String> {
        let added = self.add_card(card.clone())?;
        if let Some(src) = source {
            self.grant_foreign_card_board(&card, src)?;
        }
        Ok(added)
    }

    /// Upgrades one master-deck physical copy in `state.card_instances` or `catalog`.
    #[inline(never)]
    pub fn upgrade(&mut self, copy: &str) -> Result<(), String> {
        if let Some(card) = self.state.card_instances.get(copy).cloned() {
            let upgraded = card
                .upgrade
                .as_ref()
                .ok_or_else(|| "card has no further upgrade".to_owned())?
                .as_ref()
                .clone();
            self.state.card_instances.insert(copy.to_owned(), upgraded);
            Ok(())
        } else {
            let upgraded = self
                .catalog
                .card(copy)?
                .upgrade
                .as_ref()
                .ok_or_else(|| "card has no further upgrade".to_owned())?
                .as_ref()
                .clone();
            match self.catalog.definitions.get(&upgraded.key) {
                Some(existing) if existing != &upgraded => {
                    return Err("registered upgrade differs from its definition".to_owned());
                }
                Some(_) => {}
                None => {
                    self.catalog
                        .definitions
                        .insert(upgraded.key.clone(), upgraded);
                }
            }
            self.catalog.upgrade_copy(copy)
        }
    }

    /// Removes a copy from the master deck after asserting settled + `removable` (`RunItems.remove_card/2`).
    #[inline(never)]
    pub fn remove_card(&mut self, copy: &str) -> Result<(), String> {
        self.ensure_settled()?;
        if !self.removable(copy)? {
            return Err("card cannot be removed".to_owned());
        }
        self.remove_copy_internal(copy)
    }

    #[inline(never)]
    fn remove_copy_internal(&mut self, copy: &str) -> Result<(), String> {
        let pos = self
            .deck
            .iter()
            .position(|c| c == copy)
            .ok_or_else(|| format!("card {copy} is not in master deck"))?;
        let card = self.catalog.card_in_state(&self.state, copy)?.clone();
        self.deck.remove(pos);
        self.bottled.retain(|c| c != copy);
        if let Some(rule) = card.on_master_deck_remove {
            let bound = bind_rule_targets(
                &RuntimeRule::Ast(*rule),
                &Bindings {
                    self_actor: Some(self.owner.clone()),
                    target: Some(self.owner.clone()),
                    ..Bindings::default()
                },
            )?;
            let host = m2b_host();
            let next_state = std::mem::replace(&mut self.state, placeholder_state());
            let TransitionResult::Ok { state, .. } = run(
                next_state,
                &bound,
                RunOptions {
                    combat: false,
                    catalog: Some(&self.catalog),
                },
                &host,
            )?
            else {
                return Err("master deck remove callback unexpectedly blocked on chance".to_owned());
            };
            self.state = state;
        }
        Ok(())
    }

    pub fn removable(&self, copy: &str) -> Result<bool, String> {
        if !self.deck.iter().any(|c| c == copy) || self.bottled.iter().any(|c| c == copy) {
            return Ok(false);
        }
        let card = self.catalog.card_in_state(&self.state, copy)?;
        Ok(card.purgeable)
    }

    pub fn transformable(&self, copy: &str) -> Result<bool, String> {
        if !self.removable(copy)? {
            return Ok(false);
        }
        let card = self.catalog.card_in_state(&self.state, copy)?;
        Ok(card.kind != "curse")
    }

    pub fn transform_capacity(&self) -> usize {
        let normal = self.deck_len(RunItemDeckKind::Normal);
        if normal == 0 {
            0
        } else {
            normal + self.deck_len(RunItemDeckKind::Rare)
        }
    }

    pub fn deck_len(&self, kind: RunItemDeckKind) -> usize {
        self.decks.get(kind.as_str()).map_or(0, Vec::len)
    }

    /// Reveals `size` items from `kind` resolving any `GoldenTicket` via `rare_deck`.
    #[inline(never)]
    pub fn take_pack(
        &mut self,
        kind: RunItemDeckKind,
        size: usize,
        rare_deck: RunItemDeckKind,
    ) -> Result<Vec<(RunItemDeckKind, RunOfferItem)>, String> {
        let raw = self.take_raw(kind, size);
        let mut out = Vec::with_capacity(raw.len());
        for entry in raw {
            match entry {
                DeckItem::GoldenTicket => {
                    let popped = self.take_raw(rare_deck, 1);
                    self.decks
                        .entry(kind.as_str().to_owned())
                        .or_default()
                        .push(DeckItem::GoldenTicket);
                    for item in popped {
                        out.push((rare_deck, deck_item_to_offer(item)?));
                    }
                }
                DeckItem::Card(c) => out.push((kind, RunOfferItem::Card(c))),
                DeckItem::Relic(r) => out.push((kind, RunOfferItem::Relic(r))),
            }
        }
        Ok(out)
    }

    /// Draws one transform replacement from `normal` (resolving Golden Tickets).
    pub fn take_transform_card(&mut self, mut remaining: usize) -> Result<Option<Card>, String> {
        while remaining > 0 {
            let items = self.take_pack(RunItemDeckKind::Normal, 1, RunItemDeckKind::Rare)?;
            if let Some((_, RunOfferItem::Card(c))) = items.into_iter().next() {
                return Ok(Some(c));
            }
            remaining -= 1;
        }
        Ok(None)
    }

    /// Returns unchosen `(source, item)` entries to the tails of their source supply decks.
    pub fn return_reward_cards(&mut self, skipped: Vec<(RunItemDeckKind, RunOfferItem)>) {
        for (source, item) in skipped {
            let deck_item = match item {
                RunOfferItem::Card(c) => DeckItem::Card(c),
                RunOfferItem::Relic(r) => DeckItem::Relic(r),
            };
            self.decks
                .entry(source.as_str().to_owned())
                .or_default()
                .push(deck_item);
        }
    }

    /// Reveals `size` reward cards from `normal`, `rare`, or `colorless` (`RunItems.reveal_reward_cards/3`).
    #[inline(never)]
    pub fn reveal_reward_cards(
        &mut self,
        kind: RunItemDeckKind,
        size: usize,
    ) -> Result<Vec<(RunItemDeckKind, RunOfferItem)>, String> {
        if !matches!(
            kind,
            RunItemDeckKind::Normal | RunItemDeckKind::Rare | RunItemDeckKind::Colorless
        ) {
            return Err(format!(
                "reveal_reward_cards requires normal, rare, or colorless deck, got {}",
                kind.as_str()
            ));
        }
        self.take_pack(kind, size, RunItemDeckKind::Rare)
    }

    /// Opens `packs` sequential 3-card normal packs (`RunItems.open_card_packs/2`).
    #[inline(never)]
    pub fn open_card_packs(&mut self, packs: usize) -> Result<(), String> {
        if packs > 0 {
            self.offer_pack(RunItemDeckKind::Normal, packs, 3, 0)?;
        }
        Ok(())
    }

    /// Opens a single card offer from a normal/rare/colorless or foreign character deck (`RunItems.open_card_offer/4`).
    #[inline(never)]
    pub fn open_card_offer(
        &mut self,
        kind: RunItemDeckKind,
        amount: usize,
        character: Option<Character>,
    ) -> Result<(), String> {
        match character {
            None => {
                if !matches!(
                    kind,
                    RunItemDeckKind::Normal | RunItemDeckKind::Rare | RunItemDeckKind::Colorless
                ) {
                    return Err(format!("unsupported card offer deck: {}", kind.as_str()));
                }
                self.offer_pack(kind, 1, amount, 0)
            }
            Some(ch) => {
                let (normal, rare) = RunItemDeckKind::for_character(ch);
                let source = match kind {
                    RunItemDeckKind::Normal => normal,
                    RunItemDeckKind::Rare => rare,
                    other => {
                        return Err(format!(
                            "foreign card offer requires normal or rare, got {}",
                            other.as_str()
                        ));
                    }
                };
                self.take_offer(kind, 1, amount, 0, source, rare)
            }
        }
    }

    /// Grants immediate physical rewards (`:normal`, `:rare`, `:boss`, `:colorless`) matching `RunItems.gain_rewards/3`.
    #[inline(never)]
    pub fn gain_rewards(&mut self, kind: RunItemDeckKind, count: usize) -> Result<(), String> {
        match kind {
            RunItemDeckKind::Normal => {
                let revealed =
                    self.take_pack(RunItemDeckKind::Normal, count, RunItemDeckKind::Rare)?;
                for (_, item) in revealed {
                    if let RunOfferItem::Card(card) = item {
                        let _ = self.add_card(card)?;
                    }
                }
                Ok(())
            }
            RunItemDeckKind::Rare | RunItemDeckKind::Colorless => {
                let raw = self.take_raw(kind, count);
                for item in raw {
                    if let DeckItem::Card(card) = item {
                        let _ = self.add_card(card)?;
                    }
                }
                Ok(())
            }
            RunItemDeckKind::Boss => self.offer_pack(RunItemDeckKind::Boss, count, 1, 1),
            other => Err(format!("unsupported gain_rewards kind: {}", other.as_str())),
        }
    }

    /// Upgrades the given list of deck copies (`RunItems.upgrade_random/2`).
    #[inline(never)]
    pub fn upgrade_random(&mut self, copies: &[String]) -> Result<(), String> {
        for copy in copies {
            self.upgrade(copy)?;
        }
        Ok(())
    }

    /// Whether a relic revealed for purchase should be redrawn (`RunItems.redraw_for_purchase?/1`).
    pub fn redraw_for_purchase(relic: &Relic) -> bool {
        hooks(relic, "passive")
            .into_iter()
            .any(|rule| matches!(rule, Rule::RunItemEffect(e) if e.op == "redraw_for_purchase"))
    }

    /// Whether a `Relic` reward/purchase can currently be claimed (`RunItems.reward_claimable?/2`).
    pub fn reward_claimable(&self, relic: &Relic) -> bool {
        !self.relics.contains_key(&relic.key)
    }

    pub fn upgrade_reward(&mut self, card: Card) -> Result<Card, String> {
        let Some(upgraded) = card.upgrade.as_ref().map(|u| u.as_ref().clone()) else {
            return Ok(card);
        };
        if let Some(key) = self.acquisition_upgrader(&card)? {
            self.spend_charge(&key)?;
            Ok(upgraded)
        } else {
            Ok(card)
        }
    }

    pub fn acquisition_upgrader(&self, card: &Card) -> Result<Option<String>, String> {
        for key in &self.order {
            let entry = &self.relics[key];
            if entry.charges.is_some_and(|c| c > 0) {
                for rule in hooks(&entry.relic, "passive") {
                    if let Rule::RunItemEffect(eff) = rule {
                        if eff.op == "upgrade_obtained" {
                            let matched = match &eff.filter {
                                Some(filter) => eval_card_filter(filter, card)?,
                                None => true,
                            };
                            if matched {
                                return Ok(Some(key.clone()));
                            }
                        }
                    }
                }
            }
        }
        Ok(None)
    }

    fn spend_charge(&mut self, key: &str) -> Result<(), String> {
        let (remaining, consume_on_depletion) = {
            let entry = self
                .relics
                .get_mut(key)
                .ok_or_else(|| format!("unknown owned relic: {key}"))?;
            let charges = entry
                .charges
                .ok_or_else(|| format!("relic {key} has no charges"))?;
            let remaining = charges - 1;
            entry.charges = Some(remaining);
            (
                remaining,
                entry.relic.consume_on.as_deref() == Some("depletion"),
            )
        };
        if remaining == 0 && consume_on_depletion {
            self.discard_owned(key)?;
        }
        Ok(())
    }

    #[inline(never)]
    fn grant_foreign_card_board(
        &mut self,
        card: &Card,
        source: RunItemDeckKind,
    ) -> Result<(), String> {
        if source.is_foreign()
            && !self.relics.contains_key("BGPrismaticShard")
            && card_uses_foreign_board(card)
        {
            self.acquire_relic(prismatic_shard_relic(), None)?;
        }
        Ok(())
    }

    /// All legal `RunItemAction`s in the exact canonical order produced by `Spire.RunItems.legal_actions/1`.
    #[inline(never)]
    pub fn legal_actions(&self) -> Result<Vec<RunItemAction>, String> {
        let mut actions = Vec::new();
        if self.encounter_gold > 0 {
            actions.push(RunItemAction::ClaimGold);
            actions.push(RunItemAction::SkipEncounterGold);
        }
        if self.pending.is_none()
            && self.queue.is_empty()
            && PotionInventoryOps::offers(&self.state, &self.owner).is_empty()
        {
            for &kind in &self.encounter_items {
                actions.push(RunItemAction::RevealEncounterReward(kind));
                actions.push(RunItemAction::SkipEncounterReward(kind));
            }
        }
        actions.extend(self.ordinary_actions()?);
        Ok(actions)
    }

    #[inline(never)]
    fn ordinary_actions(&self) -> Result<Vec<RunItemAction>, String> {
        match &self.pending {
            None => {
                let offers = PotionInventoryOps::offers(&self.state, &self.owner);
                let mut out = Vec::new();
                if !offers.is_empty() {
                    out.extend(
                        PotionInventoryOps::reward_actions(&self.state, &self.owner)
                            .into_iter()
                            .map(RunItemAction::Shared),
                    );
                }
                out.extend(
                    PotionInventoryOps::available(&self.state, &self.owner, true)
                        .into_iter()
                        .map(RunItemAction::Shared),
                );
                Ok(out)
            }
            Some(RunItemPending::Cards {
                candidates,
                minimum,
                maximum,
                ..
            }) => {
                let mut out = Vec::new();
                for k in *minimum..=*maximum {
                    for combo in selections(candidates, k) {
                        out.push(RunItemAction::ChooseRunCards(combo));
                    }
                }
                Ok(out)
            }
            Some(RunItemPending::Pack { cards, minimum, .. }) => {
                let mut out = Vec::new();
                for (index, item) in cards.iter().enumerate() {
                    let claimable = match item {
                        RunOfferItem::Card(_) => true,
                        RunOfferItem::Relic(r) => self.reward_claimable(r),
                    };
                    if claimable {
                        out.push(RunItemAction::ClaimRunReward(index));
                    }
                }
                if *minimum == 0 || out.is_empty() {
                    out.push(RunItemAction::SkipRunReward);
                }
                Ok(out)
            }
            Some(RunItemPending::Gold { .. }) => {
                Ok(vec![RunItemAction::ClaimGold, RunItemAction::SkipRunReward])
            }
            Some(RunItemPending::Rooms { targets }) => Ok(targets
                .iter()
                .cloned()
                .map(RunItemAction::JumpRoom)
                .collect()),
            Some(RunItemPending::EventDie) => {
                let host = m2b_host();
                let mut out: Vec<RunItemAction> = DieControlOps::choices(&self.state, &host)?
                    .into_iter()
                    .map(RunItemAction::Shared)
                    .collect();
                out.push(RunItemAction::LockEventDie);
                Ok(out)
            }
            Some(RunItemPending::PurchaseDeck { decks }) => Ok(decks
                .iter()
                .copied()
                .map(RunItemAction::SelectItemDeck)
                .collect()),
            Some(RunItemPending::Purchase { item }) => {
                let host = m2b_host();
                let (price_q, claimable) = match item {
                    PurchaseItem::Relic(r) => (&r.price, self.reward_claimable(r)),
                    PurchaseItem::Potion(p) => (&p.price, true),
                };
                let gold = self.state.actor(&self.owner)?.gold;
                let affordable = match price_q {
                    Some(q) => eval_quantity(q, &self.state, None, &host)? <= gold,
                    None => false,
                };
                if affordable && claimable {
                    Ok(vec![
                        RunItemAction::BuyItem,
                        RunItemAction::SkipItemPurchase,
                    ])
                } else {
                    Ok(vec![RunItemAction::SkipItemPurchase])
                }
            }
        }
    }

    pub fn is_legal_action(&self, action: &RunItemAction) -> Result<bool, String> {
        Ok(self.legal_actions()?.iter().any(|a| a == action))
    }

    /// Executes one legal `RunItemAction` and advances the queue until settled or next prompt.
    #[inline(never)]
    pub fn step(mut self, action: &RunItemAction) -> Result<Self, String> {
        if !self.is_legal_action(action)? {
            return Err("illegal run item action".to_owned());
        }
        self.resolve_action(action)?;
        self.advance()?;
        Ok(self)
    }

    #[inline(never)]
    fn resolve_action(&mut self, action: &RunItemAction) -> Result<(), String> {
        match action {
            RunItemAction::Shared(CombatAction::DieControl { id, choice }) => {
                let host = m2b_host();
                let res = DieControlOps::use_control(
                    std::mem::replace(&mut self.state, placeholder_state()),
                    &self.owner,
                    id,
                    *choice,
                    false,
                    &host,
                )?;
                let TransitionResult::Ok { state, .. } = res else {
                    return Err("die control unexpectedly blocked on chance".to_owned());
                };
                self.state = state;
            }
            RunItemAction::LockEventDie => {
                let (s1, _) =
                    DieControlOps::commit(std::mem::replace(&mut self.state, placeholder_state()))?;
                let (mut s2, _) = PotionInventoryOps::commit_die_control(s1, &self.owner)?;
                s2.die = DieOps::lock(&s2.die)?;
                self.state = s2;
                self.pending = None;
            }
            RunItemAction::SelectItemDeck(PurchaseDeckKind::Potion) => {
                let (potion, s1) = PotionInventoryOps::reveal_for_purchase(std::mem::replace(
                    &mut self.state,
                    placeholder_state(),
                ));
                self.state = s1;
                match potion {
                    Some(p) => {
                        self.pending = Some(RunItemPending::Purchase {
                            item: PurchaseItem::Potion(p),
                        });
                    }
                    None => self.pending = None,
                }
            }
            RunItemAction::SelectItemDeck(PurchaseDeckKind::Relic) => {
                let count = self.deck_len(RunItemDeckKind::Relic);
                self.pending = None;
                self.reveal_relic_purchase(count)?;
            }
            RunItemAction::SkipItemPurchase => {
                let Some(RunItemPending::Purchase { item }) = self.pending.take() else {
                    return Err("no pending item purchase".to_owned());
                };
                match item {
                    PurchaseItem::Potion(p) => {
                        self.state = PotionInventoryOps::return_to_deck(
                            std::mem::replace(&mut self.state, placeholder_state()),
                            p,
                        );
                    }
                    PurchaseItem::Relic(r) => {
                        self.decks
                            .entry(RunItemDeckKind::Relic.as_str().to_owned())
                            .or_default()
                            .push(DeckItem::Relic(r));
                    }
                }
            }
            RunItemAction::BuyItem => {
                let Some(RunItemPending::Purchase { item }) = self.pending.take() else {
                    return Err("no pending item purchase".to_owned());
                };
                let host = m2b_host();
                let price_q = match &item {
                    PurchaseItem::Relic(r) => r.price.as_ref(),
                    PurchaseItem::Potion(p) => p.price.as_ref(),
                }
                .ok_or_else(|| "purchase item has no price".to_owned())?;
                let price = eval_quantity(price_q, &self.state, None, &host)?;
                self.spend_gold(price)?;
                match item {
                    PurchaseItem::Potion(p) => {
                        let (status, next_state) = PotionInventoryOps::gain(
                            std::mem::replace(&mut self.state, placeholder_state()),
                            &self.owner,
                            p.clone(),
                        )?;
                        if status == "ok" {
                            self.state = next_state;
                        } else {
                            let mut next_state = next_state;
                            next_state
                                .potion_offers
                                .entry(self.owner.clone())
                                .or_default()
                                .push(p);
                            self.state = next_state;
                        }
                    }
                    PurchaseItem::Relic(r) => {
                        self.acquire_relic(r, Some(RelicSource::Relic))?;
                    }
                }
            }
            RunItemAction::Shared(CombatAction::UsePotion(index)) => {
                let host = m2b_host();
                let res = PotionInventoryOps::use_potion(
                    std::mem::replace(&mut self.state, placeholder_state()),
                    &self.owner,
                    *index,
                    false,
                    RunOptions {
                        combat: false,
                        catalog: Some(&self.catalog),
                    },
                    &host,
                )?;
                let TransitionResult::Ok { state, .. } = res else {
                    return Err("outside-combat potion unexpectedly blocked on chance".to_owned());
                };
                self.state = state;
            }
            RunItemAction::Shared(
                action @ (CombatAction::ClaimPotionOffer(_)
                | CombatAction::SkipPotionOffer(_)
                | CombatAction::DiscardPotion(_)),
            ) => {
                let (next_state, _) = PotionInventoryOps::resolve_reward(
                    std::mem::replace(&mut self.state, placeholder_state()),
                    &self.owner,
                    action,
                )?;
                self.state = next_state;
            }
            RunItemAction::Shared(other) => {
                return Err(format!(
                    "unsupported shared combat action in RunItems: {other:?}"
                ));
            }
            RunItemAction::ChooseRunCards(copies) => {
                let Some(RunItemPending::Cards { op, .. }) = self.pending.take() else {
                    return Err("no pending card choice".to_owned());
                };
                for copy in copies {
                    match op {
                        RunOfferCardOp::RemoveCards => self.remove_copy_internal(copy)?,
                        RunOfferCardOp::UpgradeCards => self.upgrade(copy)?,
                        RunOfferCardOp::TransformCards => self.transform(copy)?,
                    }
                }
            }
            RunItemAction::ClaimGold => {
                if let Some(RunItemPending::Gold { amount }) = self.pending.take() {
                    let eff = Effect {
                        op: "gain_gold".to_owned(),
                        target: EffectTarget::Target(Target::Id(self.owner.clone())),
                        amount,
                        source: None,
                    };
                    self.apply_effect_rule(eff)?;
                } else {
                    let gold = self.encounter_gold;
                    self.encounter_gold = 0;
                    self.gain_gold(gold)?;
                }
            }
            RunItemAction::SkipEncounterGold => {
                self.encounter_gold = 0;
            }
            RunItemAction::RevealEncounterReward(kind) => {
                self.remove_encounter_item(*kind)?;
                let rule = kind.reveal_rule(&self.owner);
                self.apply_rule(rule)?;
            }
            RunItemAction::SkipEncounterReward(kind) => {
                self.remove_encounter_item(*kind)?;
            }
            RunItemAction::SkipRunReward => {
                if matches!(self.pending, Some(RunItemPending::Gold { .. })) {
                    self.pending = None;
                } else {
                    self.close_pack(None)?;
                }
            }
            RunItemAction::JumpRoom(room) => {
                self.pending = None;
                self.room_jump = Some(room.clone());
            }
            RunItemAction::ClaimRunReward(index) => {
                self.close_pack(Some(*index))?;
            }
        }
        Ok(())
    }

    fn remove_encounter_item(&mut self, kind: EncounterRewardKind) -> Result<(), String> {
        let pos = self
            .encounter_items
            .iter()
            .position(|k| *k == kind)
            .ok_or_else(|| format!("encounter reward {} not available", kind.as_str()))?;
        self.encounter_items.remove(pos);
        Ok(())
    }

    fn reveal_relic_purchase(&mut self, mut remaining: usize) -> Result<(), String> {
        while remaining > 0 {
            let popped = self.take_raw(RunItemDeckKind::Relic, 1);
            let Some(DeckItem::Relic(relic)) = popped.into_iter().next() else {
                break;
            };
            if Self::redraw_for_purchase(&relic) {
                self.decks
                    .entry(RunItemDeckKind::Relic.as_str().to_owned())
                    .or_default()
                    .push(DeckItem::Relic(relic));
                remaining -= 1;
            } else {
                self.pending = Some(RunItemPending::Purchase {
                    item: PurchaseItem::Relic(relic),
                });
                return Ok(());
            }
        }
        Ok(())
    }

    #[inline(never)]
    fn close_pack(&mut self, selected_index: Option<usize>) -> Result<(), String> {
        let Some(RunItemPending::Pack {
            kind,
            cards,
            sources,
            packs,
            upgraded,
            ..
        }) = self.pending.take()
        else {
            return Err("no pending reward pack".to_owned());
        };

        let mut pairs: Vec<(RunItemDeckKind, RunOfferItem)> =
            sources.into_iter().zip(cards).collect();
        let selected = match selected_index {
            Some(idx) => {
                if idx >= pairs.len() {
                    return Err("reward pack index out of bounds".to_owned());
                }
                Some(pairs.remove(idx))
            }
            None => None,
        };

        self.return_reward_cards(pairs);
        self.continue_card_packs(kind, packs)?;

        if let Some((source, item)) = selected {
            match item {
                RunOfferItem::Relic(relic) => {
                    let relic_src = RelicSource::from_str(source.as_str()).ok();
                    self.acquire_relic(relic, relic_src)?;
                }
                RunOfferItem::Card(mut card) => {
                    if upgraded {
                        if let Some(u) = card.upgrade.as_ref() {
                            card = u.as_ref().clone();
                        }
                    }
                    let _ = self.acquire_card(card, Some(source))?;
                }
            }
        }
        Ok(())
    }

    #[inline(never)]
    fn advance(&mut self) -> Result<(), String> {
        while self.pending.is_none()
            && !self.queue.is_empty()
            && PotionInventoryOps::offers(&self.state, &self.owner).is_empty()
        {
            let rule = self.queue.remove(0);
            self.apply_rule(rule)?;
        }
        Ok(())
    }

    #[inline(never)]
    fn apply_rule(&mut self, item: RunQueueItem) -> Result<(), String> {
        match item {
            RunQueueItem::DiscardRelic { source, relic } => {
                self.discard_relic(Some(source), relic);
                Ok(())
            }
            RunQueueItem::Effect(eff) => self.apply_effect_rule(eff),
            RunQueueItem::PotionReward(pr) => {
                self.apply_runtime_rule(RuntimeRule::Ast(Rule::PotionReward(pr)))
            }
            RunQueueItem::RunItemEffect(eff) => self.apply_run_item_effect(eff),
        }
    }

    #[inline(never)]
    fn apply_effect_rule(&mut self, eff: Effect) -> Result<(), String> {
        self.apply_runtime_rule(RuntimeRule::Ast(Rule::Effect(eff)))
    }

    #[inline(never)]
    fn apply_runtime_rule(&mut self, rule: RuntimeRule) -> Result<(), String> {
        let bound = bind_rule_targets(
            &rule,
            &Bindings {
                self_actor: Some(self.owner.clone()),
                target: Some(self.owner.clone()),
                ..Bindings::default()
            },
        )?;
        let host = m2b_host();
        let next_state = std::mem::replace(&mut self.state, placeholder_state());
        let TransitionResult::Ok { state, .. } = run(
            next_state,
            &bound,
            RunOptions {
                combat: false,
                catalog: Some(&self.catalog),
            },
            &host,
        )?
        else {
            return Err("run effect unexpectedly blocked on chance".to_owned());
        };
        self.state = state;
        Ok(())
    }

    #[inline(never)]
    fn apply_run_item_effect(&mut self, rule: RunItemEffect) -> Result<(), String> {
        let host = m2b_host();
        match rule.op.as_str() {
            "set_max_hp" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "set_max_hp requires amount".to_owned())?;
                let max_hp = eval_quantity(amount_q, &self.state, None, &host)?;
                let mut actor = self.state.actor(&self.owner)?.clone();
                actor.max_hp = max_hp;
                actor.hp = actor.hp.min(max_hp);
                self.state.put_actor(&self.owner, actor)?;
            }
            "gain_curses" => {
                if !self.has_policy("block_curses") {
                    let amount_q = rule
                        .amount
                        .as_ref()
                        .ok_or_else(|| "gain_curses requires amount".to_owned())?;
                    let count =
                        usize::try_from(eval_quantity(amount_q, &self.state, None, &host)?.max(0))
                            .unwrap_or(0);
                    let cards = self.take_raw(RunItemDeckKind::Curse, count);
                    for item in cards {
                        if let DeckItem::Card(c) = item {
                            let _ = self.obtain_card(c)?;
                        }
                    }
                }
            }
            op @ ("remove_cards" | "upgrade_cards" | "transform_cards" | "upgrade_first") => {
                let mut candidates = Vec::new();
                for copy in &self.deck {
                    if self.eligible(copy, &rule)? {
                        candidates.push(copy.clone());
                    }
                }
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| format!("{op} requires amount"))?;
                let count =
                    usize::try_from(eval_quantity(amount_q, &self.state, None, &host)?.max(0))
                        .unwrap_or(0);
                let mut maximum = candidates.len().min(count);
                if op == "transform_cards" {
                    maximum = maximum.min(self.transform_capacity());
                }
                if maximum > 0 {
                    if op == "upgrade_first" {
                        self.upgrade(&candidates[0])?;
                    } else {
                        let min = usize::try_from(rule.minimum.max(0))
                            .unwrap_or(0)
                            .min(maximum);
                        self.pending = Some(RunItemPending::Cards {
                            op: RunOfferCardOp::from_str(op)?,
                            candidates,
                            minimum: min,
                            maximum,
                        });
                    }
                }
            }
            "normal_packs" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "normal_packs requires amount".to_owned())?;
                let packs = eval_quantity(amount_q, &self.state, None, &host)?;
                if packs > 0 {
                    self.offer_pack(
                        RunItemDeckKind::Normal,
                        packs as usize,
                        3,
                        rule.minimum.max(0) as usize,
                    )?;
                }
            }
            "rare_offer" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "rare_offer requires amount".to_owned())?;
                let size = eval_quantity(amount_q, &self.state, None, &host)?.max(0) as usize;
                self.offer_pack(RunItemDeckKind::Rare, 1, size, rule.minimum.max(0) as usize)?;
            }
            "relic_offer" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "relic_offer requires amount".to_owned())?;
                let packs = eval_quantity(amount_q, &self.state, None, &host)?.max(0) as usize;
                self.offer_pack(
                    RunItemDeckKind::Relic,
                    packs,
                    1,
                    rule.minimum.max(0) as usize,
                )?;
            }
            "colorless_offer" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "colorless_offer requires amount".to_owned())?;
                let size = eval_quantity(amount_q, &self.state, None, &host)?.max(0) as usize;
                self.offer_pack(
                    RunItemDeckKind::Colorless,
                    1,
                    size,
                    rule.minimum.max(0) as usize,
                )?;
            }
            "boss_offer" => {
                let amount_q = rule
                    .amount
                    .as_ref()
                    .ok_or_else(|| "boss_offer requires amount".to_owned())?;
                let packs = eval_quantity(amount_q, &self.state, None, &host)?.max(0) as usize;
                self.offer_pack(
                    RunItemDeckKind::Boss,
                    packs,
                    3,
                    rule.minimum.max(0) as usize,
                )?;
            }
            "gold_offer" => {
                let amount = rule
                    .amount
                    .ok_or_else(|| "gold_offer requires amount".to_owned())?;
                self.pending = Some(RunItemPending::Gold { amount });
            }
            "jump_rooms" => {
                if !self.room_targets.is_empty() {
                    self.pending = Some(RunItemPending::Rooms {
                        targets: self.room_targets.clone(),
                    });
                }
            }
            "courier" => {
                let has_relic = self.deck_len(RunItemDeckKind::Relic) > 0;
                let has_potion = !matches!(&self.state.potion_deck, None)
                    && !self.state.potion_deck.as_ref().unwrap().is_empty()
                    && !PowerOps::blocks_gain(&self.state, &self.owner, "potions");
                let mut decks = Vec::new();
                if has_potion {
                    decks.push(PurchaseDeckKind::Potion);
                }
                if has_relic {
                    decks.push(PurchaseDeckKind::Relic);
                }
                if !decks.is_empty() {
                    self.pending = Some(RunItemPending::PurchaseDeck { decks });
                }
            }
            other => return Err(format!("unsupported run item effect op: {other}")),
        }
        Ok(())
    }

    fn eligible(&self, copy: &str, rule: &RunItemEffect) -> Result<bool, String> {
        let card = self.catalog.card_in_state(&self.state, copy)?;
        let matches = match &rule.filter {
            Some(filter) => eval_card_filter(filter, card)?,
            None => true,
        };
        Ok(match rule.op.as_str() {
            "remove_cards" => matches && card.purgeable && !self.bottled.iter().any(|c| c == copy),
            "transform_cards" => {
                matches
                    && card.purgeable
                    && card.kind != "curse"
                    && !self.bottled.iter().any(|c| c == copy)
            }
            _ => matches && card.upgrade.is_some(),
        })
    }

    fn continue_card_packs(&mut self, kind: RunItemDeckKind, packs: usize) -> Result<(), String> {
        if packs > 1 {
            let op = match kind {
                RunItemDeckKind::Normal => "normal_packs",
                RunItemDeckKind::Relic => "relic_offer",
                RunItemDeckKind::Boss => "boss_offer",
                other => return Err(format!("unsupported multi-pack kind: {}", other.as_str())),
            };
            let rule = RunQueueItem::RunItemEffect(RunItemEffect::new(
                op,
                Some(Quantity::literal("count", (packs - 1) as i64)),
                None,
                0,
            ));
            self.queue.insert(0, rule);
        }
        Ok(())
    }

    fn transform(&mut self, copy: &str) -> Result<(), String> {
        let remaining = self.deck_len(RunItemDeckKind::Normal);
        if let Some(card) = self.take_transform_card(remaining)? {
            self.remove_copy_internal(copy)?;
            let _ = self.add_card(card)?;
        }
        Ok(())
    }

    fn take_raw(&mut self, kind: RunItemDeckKind, amount: usize) -> Vec<DeckItem> {
        let Some(pile) = self.decks.get_mut(kind.as_str()) else {
            return Vec::new();
        };
        let n = amount.min(pile.len());
        pile.drain(..n).collect()
    }

    fn offer_pack(
        &mut self,
        kind: RunItemDeckKind,
        packs: usize,
        size: usize,
        minimum: usize,
    ) -> Result<(), String> {
        if packs == 0 {
            return Ok(());
        }
        self.take_offer(kind, packs, size, minimum, kind, RunItemDeckKind::Rare)
    }

    fn take_offer(
        &mut self,
        kind: RunItemDeckKind,
        packs: usize,
        size: usize,
        minimum: usize,
        source: RunItemDeckKind,
        rare_deck: RunItemDeckKind,
    ) -> Result<(), String> {
        let revealed = self.take_pack(source, size, rare_deck)?;
        if revealed.is_empty() {
            return Ok(());
        }
        let mut sources = Vec::with_capacity(revealed.len());
        let mut cards = Vec::with_capacity(revealed.len());
        for (src, item) in revealed {
            sources.push(src);
            cards.push(item);
        }
        self.pending = Some(RunItemPending::Pack {
            kind,
            cards,
            sources,
            packs,
            size,
            minimum,
            upgraded: false,
        });
        Ok(())
    }

    /// Produces canonical structured JSON observation matching `Spire.RunItems.observe/1`.
    #[inline(never)]
    pub fn observe(&self) -> Result<Value, String> {
        let relics: Vec<Value> = self
            .order
            .iter()
            .map(|key| {
                let entry = &self.relics[key];
                let charges = entry
                    .charges
                    .map(|c| quantity_mechanics(&Quantity::literal("count", c)));
                json!({
                    "definition": relic_mechanics(&entry.relic),
                    "charges": charges,
                })
            })
            .collect();

        let mut deck = Vec::with_capacity(self.deck.len());
        for copy in &self.deck {
            let card = self.catalog.card_in_state(&self.state, copy)?;
            deck.push(json!([copy, card_mechanics(card)]));
        }

        let mut deck_counts = Map::new();
        for (kind, items) in &self.decks {
            deck_counts.insert(kind.clone(), json!(items.len()));
        }

        let unrevealed: Vec<&str> = self.encounter_items.iter().map(|k| k.as_str()).collect();
        let legal: Vec<Value> = self
            .legal_actions()?
            .iter()
            .map(run_item_action_observe)
            .collect::<Result<Vec<_>, _>>()?;

        Ok(json!({
            "state": state_observe(&self.state),
            "relics": relics,
            "deck": deck,
            "bottled": self.bottled,
            "deck_counts": deck_counts,
            "encounter_rewards": {
                "gold": quantity_mechanics(&Quantity::literal("gold", self.encounter_gold)),
                "unrevealed": unrevealed,
            },
            "pending": observe_offer(self.pending.as_ref(), Some(self)),
            "legal_actions": legal,
        }))
    }
}

/// Canonical `observe_offer/2` helper matching `Spire.RunItems.observe_offer/2` (used by `RunItems` and `RunRewards`).
#[inline(never)]
pub fn observe_offer(offer: Option<&RunItemPending>, run: Option<&RunItems>) -> Value {
    match offer {
        None => Value::Null,
        Some(RunItemPending::Pack {
            kind,
            cards,
            sources,
            packs,
            size,
            minimum,
            upgraded,
        }) => {
            let observed_cards: Vec<Value> = cards
                .iter()
                .map(|item| match item {
                    RunOfferItem::Card(c) => {
                        let preview = RunItems::preview_card(c, run, *upgraded);
                        card_mechanics(&preview)
                    }
                    RunOfferItem::Relic(r) => relic_mechanics(r),
                })
                .collect();
            let mut obj = Map::new();
            obj.insert("kind".to_owned(), json!(kind.as_str()));
            obj.insert("cards".to_owned(), Value::Array(observed_cards));
            obj.insert(
                "sources".to_owned(),
                json!(sources.iter().map(|s| s.as_str()).collect::<Vec<_>>()),
            );
            obj.insert("packs".to_owned(), json!(packs));
            obj.insert("size".to_owned(), json!(size));
            obj.insert("minimum".to_owned(), json!(minimum));
            if *upgraded {
                obj.insert("upgraded".to_owned(), json!(true));
            }
            Value::Object(obj)
        }
        Some(RunItemPending::Cards {
            op,
            candidates,
            minimum,
            maximum,
        }) => json!({
            "kind": "cards",
            "op": op.as_str(),
            "candidates": candidates,
            "minimum": minimum,
            "maximum": maximum,
        }),
        Some(RunItemPending::Purchase { item }) => {
            let item_json = match item {
                PurchaseItem::Relic(r) => relic_mechanics(r),
                PurchaseItem::Potion(p) => potion_mechanics(p),
            };
            json!({
                "kind": "purchase",
                "item": item_json,
            })
        }
        Some(RunItemPending::PurchaseDeck { decks }) => json!({
            "kind": "purchase_deck",
            "decks": decks.iter().map(|d| d.as_str()).collect::<Vec<_>>(),
        }),
        Some(RunItemPending::EventDie) => json!({ "kind": "event_die" }),
        Some(RunItemPending::Gold { amount }) => json!({
            "kind": "gold",
            "amount": quantity_mechanics(amount),
        }),
        Some(RunItemPending::Rooms { targets }) => json!({
            "kind": "rooms",
            "targets": targets,
        }),
    }
}

/// Canonical `BGPrismaticShard` definition matching `Spire.Content.BoardGame.Relics.prismatic_shard`.
pub fn prismatic_shard_relic() -> Relic {
    Relic {
        struct_tag: StructTag::default(),
        key: "BGPrismaticShard".to_owned(),
        abilities: Power {
            struct_tag: StructTag::default(),
            key: "BGPrismaticShard".to_owned(),
            triggers: Vec::new(),
            max_stacks: None,
            card_rules: Vec::new(),
            card_bonuses: Vec::new(),
            hit_bonuses: Vec::new(),
            orb_modifiers: Vec::new(),
            card_block_bonus: None,
            active: None,
            hp_loss_cap: None,
            hp_floor: None,
            incoming_hit_cap: None,
            outgoing_damage_cap: None,
            incoming_hit_bonus: None,
            block_after_damage: None,
            reset_retention: Vec::new(),
            turn_bonuses: Vec::new(),
            blocked_gains: Vec::new(),
            skip_end_turn_discard: false,
            lethal_revival: None,
            stacking: "add".to_owned(),
            trigger_resolution: "scaled".to_owned(),
            duration: "combat".to_owned(),
            expiry: None,
            death_arrival: Vec::new(),
            enemy_recovery: None,
            regrowth: None,
            escape_gold_cost: None,
            attack_retaliation: None,
            facing_role: None,
            restriction: None,
        },
        die_control: None,
        orb_board: Some("prismatic".to_owned()),
        stored_resource: None,
        price: None,
        charges: None,
        consume_on: None,
        payment: false,
        run_hooks: Vec::new(),
        inventory_marker: false,
    }
}

/// Checks whether a card grants `BGPrismaticShard` when acquired from a foreign character deck
/// (`RunItems.uses_foreign_board?/1` on `[card.body, card.intrinsic, card.on_draw, card.on_scry_discard]`).
pub fn card_uses_foreign_board(card: &Card) -> bool {
    rule_uses_foreign_board(&card.body)
        || card.intrinsic.iter().any(trigger_uses_foreign_board)
        || card.on_draw.as_deref().is_some_and(rule_uses_foreign_board)
        || card
            .on_scry_discard
            .as_deref()
            .is_some_and(rule_uses_foreign_board)
}

fn rule_uses_foreign_board(rule: &Rule) -> bool {
    match rule {
        Rule::StanceChange(s) => s.stance != "neutral",
        Rule::Orbs(_) => true,
        Rule::Program(Program::Sequence(rules)) => rules.iter().any(rule_uses_foreign_board),
        Rule::Program(Program::Conditional { yes, no, .. }) => {
            rule_uses_foreign_board(yes) || rule_uses_foreign_board(no)
        }
        Rule::Program(Program::EachEnemy { body, .. })
        | Rule::Program(Program::Repeat { body, .. })
        | Rule::Program(Program::Snapshot { body, .. }) => rule_uses_foreign_board(body),
        Rule::Autoplay(a) => a.body.as_deref().is_some_and(rule_uses_foreign_board),
        Rule::ChooseCards(c) => {
            rule_uses_foreign_board(&c.body)
                || c.after_selection
                    .as_deref()
                    .is_some_and(rule_uses_foreign_board)
        }
        Rule::ChooseEnemy(c) => {
            rule_uses_foreign_board(&c.body) || rule_uses_foreign_board(&c.if_none)
        }
        Rule::ChooseOption(c) => c.options.iter().any(rule_uses_foreign_board),
        Rule::ChoosePlayer(c) => rule_uses_foreign_board(&c.body),
        Rule::DefeatBonus(d) => {
            rule_uses_foreign_board(&d.hit) || rule_uses_foreign_board(&d.bonus)
        }
        Rule::Deferred(d) => trigger_uses_foreign_board(&d.trigger),
        Rule::DieAbilityCopy(d) => rule_uses_foreign_board(&d.fallback),
        Rule::DrawBranch(d) => {
            rule_uses_foreign_board(&d.matched) || rule_uses_foreign_board(&d.unmatched)
        }
        Rule::TimedPower(t) => {
            power_uses_foreign_board(&t.power)
                || t.expiry.as_deref().is_some_and(rule_uses_foreign_board)
        }
        Rule::VirtualAttack(v) => rule_uses_foreign_board(&v.body),
        Rule::CardAttachment(a) => a.power.as_deref().is_some_and(power_uses_foreign_board),
        Rule::CardEconomy(e) => {
            e.body.as_deref().is_some_and(rule_uses_foreign_board)
                || e.otherwise.as_deref().is_some_and(rule_uses_foreign_board)
        }
        Rule::PowerChange(p) => power_uses_foreign_board(&p.power),
        Rule::Runtime(r) => runtime_rule_uses_foreign_board(r),
        _ => false,
    }
}

fn runtime_rule_uses_foreign_board(rule: &RuntimeRule) -> bool {
    match rule {
        RuntimeRule::Ast(r) => rule_uses_foreign_board(r),
        _ => false,
    }
}

fn trigger_uses_foreign_board(trigger: &Trigger) -> bool {
    rule_uses_foreign_board(&trigger.body)
}

fn power_uses_foreign_board(power: &Power) -> bool {
    !power.orb_modifiers.is_empty()
        || power.triggers.iter().any(trigger_uses_foreign_board)
        || power
            .active
            .as_ref()
            .is_some_and(trigger_uses_foreign_board)
        || power.expiry.as_deref().is_some_and(rule_uses_foreign_board)
        || power.death_arrival.iter().any(rule_uses_foreign_board)
}

// --- Internal helpers ---

fn placeholder_state() -> State {
    State::new(BTreeMap::new(), 0).expect("empty placeholder state")
}

fn dedup_strings(items: Vec<String>) -> Vec<String> {
    let mut seen = BTreeSet::new();
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        if seen.insert(item.clone()) {
            out.push(item);
        }
    }
    out
}

fn validate_bottled(bottled: &[String], deck: &[String]) -> Result<(), String> {
    let deck_set: BTreeSet<&str> = deck.iter().map(String::as_str).collect();
    for copy in bottled {
        if !deck_set.contains(copy.as_str()) {
            return Err("bottled card copies must belong to the master deck".to_owned());
        }
    }
    Ok(())
}

fn normalize_decks(
    raw: BTreeMap<String, Vec<DeckItem>>,
) -> Result<BTreeMap<String, Vec<DeckItem>>, String> {
    for key in raw.keys() {
        let _ = RunItemDeckKind::from_str(key)?;
    }
    Ok(raw)
}

fn deck_item_to_offer(item: DeckItem) -> Result<RunOfferItem, String> {
    match item {
        DeckItem::Card(c) => Ok(RunOfferItem::Card(c)),
        DeckItem::Relic(r) => Ok(RunOfferItem::Relic(r)),
        DeckItem::GoldenTicket => Err("unexpected golden ticket after pack resolution".to_owned()),
    }
}

fn hooks(relic: &Relic, event: &str) -> Vec<Rule> {
    relic
        .run_hooks
        .iter()
        .filter(|h| h.event == event)
        .flat_map(|h| h.effects.iter().cloned())
        .collect()
}

fn rule_to_queue_item(rule: Rule) -> Result<RunQueueItem, String> {
    match rule {
        Rule::RunItemEffect(e) => Ok(RunQueueItem::RunItemEffect(e)),
        Rule::Effect(e) => Ok(RunQueueItem::Effect(e)),
        Rule::PotionReward(p) => Ok(RunQueueItem::PotionReward(p)),
        other => Err(format!("unsupported run hook rule: {other:?}")),
    }
}

fn discard_rules(source: Option<RelicSource>, relic: Relic) -> Vec<RunQueueItem> {
    match source {
        None => Vec::new(),
        Some(src) => vec![RunQueueItem::DiscardRelic { source: src, relic }],
    }
}

fn selections(choices: &[String], count: usize) -> Vec<Vec<String>> {
    if count == 0 {
        return vec![Vec::new()];
    }
    if choices.is_empty() {
        return Vec::new();
    }
    let first = &choices[0];
    let rest = &choices[1..];
    let mut out = Vec::new();
    for mut tail in selections(rest, count - 1) {
        let mut head = Vec::with_capacity(1 + tail.len());
        head.push(first.clone());
        head.append(&mut tail);
        out.push(head);
    }
    out.extend(selections(rest, count));
    out
}

fn copy_player_resources(dest: &mut State, source: &State, owner: &str) -> Result<(), String> {
    let before = dest.actor(owner)?.clone();
    let after = source.actor(owner)?;
    let mut updated = before;
    updated.hp = after.hp.min(after.max_hp);
    updated.max_hp = after.max_hp;
    updated.gold = after.gold;
    updated.orb_board = after.orb_board;
    updated.orb_slots = after.orb_slots;
    dest.put_actor(owner, updated)?;

    dest.potion_deck = source.potion_deck.clone();
    if let Some(inv) = source.potions.get(owner) {
        dest.potions.insert(owner.to_owned(), inv.clone());
    } else {
        dest.potions.remove(owner);
    }
    if let Some(offers) = source.potion_offers.get(owner) {
        if offers.is_empty() {
            dest.potion_offers.remove(owner);
        } else {
            dest.potion_offers.insert(owner.to_owned(), offers.clone());
        }
    } else {
        dest.potion_offers.remove(owner);
    }
    Ok(())
}

// --- Mechanics / State observation projection for `RunItems::observe` & `observe_offer` ---

fn run_item_action_observe(action: &RunItemAction) -> Result<Value, String> {
    Ok(match action {
        RunItemAction::ClaimGold => json!("claim_gold"),
        RunItemAction::SkipEncounterGold => json!("skip_encounter_gold"),
        RunItemAction::SkipRunReward => json!("skip_run_reward"),
        RunItemAction::BuyItem => json!("buy_item"),
        RunItemAction::SkipItemPurchase => json!("skip_item_purchase"),
        RunItemAction::LockEventDie => json!("lock_event_die"),
        RunItemAction::JumpRoom(r) => json!(["jump_room", r]),
        RunItemAction::ClaimRunReward(i) => json!(["claim_run_reward", i]),
        RunItemAction::ChooseRunCards(cs) => json!(["choose_run_cards", cs]),
        RunItemAction::SelectItemDeck(d) => json!(["select_item_deck", d.as_str()]),
        RunItemAction::RevealEncounterReward(k) => json!(["reveal_encounter_reward", k.as_str()]),
        RunItemAction::SkipEncounterReward(k) => json!(["skip_encounter_reward", k.as_str()]),
        RunItemAction::Shared(ca) => {
            let encoded = encode_combat_action(ca)?;
            let doc: Value = serde_json::from_str(&encoded)
                .map_err(|e| format!("failed to parse encoded combat action: {e}"))?;
            doc["payload"].clone()
        }
    })
}

fn state_observe(state: &State) -> Value {
    let mut actors = Map::new();
    for (id, a) in &state.actors {
        actors.insert(
            id.clone(),
            json!({
                "role": a.role,
                "hp": a.hp,
                "max_hp": a.max_hp,
                "enemy_traits": a.enemy_traits,
                "block": a.block,
                "energy": a.energy,
                "gold": a.gold,
                "strength": a.strength,
                "weak": a.weak,
                "vulnerable": a.vulnerable,
                "miracles": a.miracles,
                "orb_board": a.orb_board,
                "orb_slots": a.orb_slots,
                "orbs": a.orbs,
                "hp_lost_this_turn": a.hp_lost_this_turn,
                "hp_loss_cap_remaining": a.hp_loss_cap_remaining,
            }),
        );
    }

    let mut powers = Map::new();
    for (actor, map) in &state.powers {
        let mut pmap = Map::new();
        for (key, entry) in map {
            pmap.insert(
                key.clone(),
                json!({
                    "definition": power_mechanics(&entry.definition),
                    "stacks": quantity_mechanics(&Quantity::literal("count", entry.stacks)),
                }),
            );
        }
        powers.insert(actor.clone(), Value::Object(pmap));
    }

    let mut potions = Map::new();
    for (actor, inv) in &state.potions {
        potions.insert(
            actor.clone(),
            json!({
                "limit": inv.limit,
                "items": inv.items.iter().map(potion_mechanics).collect::<Vec<_>>(),
            }),
        );
    }

    let mut potion_offers = Map::new();
    for (actor, offers) in &state.potion_offers {
        potion_offers.insert(
            actor.clone(),
            Value::Array(offers.iter().map(potion_mechanics).collect()),
        );
    }

    json!({
        "actors": actors,
        "die": {
            "face": state.die.face,
            "initial": state.die.initial,
            "locked": state.die.locked,
            "pending": state.die.pending,
        },
        "powers": powers,
        "stances": state.stances,
        "shivs": state.shivs,
        "poison": state.poison,
        "potions": potions,
        "potion_deck_count": state.potion_deck.as_ref().map_or(0, Vec::len),
        "potion_offers": potion_offers,
    })
}

fn card_mechanics(card: &Card) -> Value {
    let mut obj = serde_json::to_value(card).unwrap_or(Value::Null);
    if let Value::Object(ref mut m) = obj {
        strip_struct_tags(m);
    }
    obj
}

fn relic_mechanics(relic: &Relic) -> Value {
    let mut obj = serde_json::to_value(relic).unwrap_or(Value::Null);
    if let Value::Object(ref mut m) = obj {
        strip_struct_tags(m);
    }
    obj
}

fn potion_mechanics(potion: &Potion) -> Value {
    let mut obj = serde_json::to_value(potion).unwrap_or(Value::Null);
    if let Value::Object(ref mut m) = obj {
        strip_struct_tags(m);
    }
    obj
}

fn power_mechanics(power: &Power) -> Value {
    let mut obj = serde_json::to_value(power).unwrap_or(Value::Null);
    if let Value::Object(ref mut m) = obj {
        strip_struct_tags(m);
    }
    obj
}

fn quantity_mechanics(quantity: &Quantity) -> Value {
    let mut obj = serde_json::to_value(quantity).unwrap_or(Value::Null);
    if let Value::Object(ref mut m) = obj {
        strip_struct_tags(m);
    }
    obj
}

fn strip_struct_tags(map: &mut Map<String, Value>) {
    map.remove("$struct");
    for val in map.values_mut() {
        strip_value_struct_tags(val);
    }
}

fn strip_value_struct_tags(val: &mut Value) {
    match val {
        Value::Object(m) => strip_struct_tags(m),
        Value::Array(arr) => {
            for item in arr {
                strip_value_struct_tags(item);
            }
        }
        _ => {}
    }
}

// Keep unused imports silent if types are only referenced indirectly in tests or projections.
const _: fn() = || {
    let _ = (
        std::any::type_name::<CardBonus>(),
        std::any::type_name::<CardCostSpec>(),
        std::any::type_name::<CardFilter>(),
        std::any::type_name::<CardPlayRule>(),
        std::any::type_name::<CardPlayRuleConsume>(),
        std::any::type_name::<CardPlayRuleCost>(),
        std::any::type_name::<Condition>(),
        std::any::type_name::<DieControl>(),
        std::any::type_name::<EnemyRecovery>(),
        std::any::type_name::<EnemyRegrowth>(),
        std::any::type_name::<HitBonus>(),
        std::any::type_name::<HpLossCap>(),
        std::any::type_name::<OrbBoard>(),
        std::any::type_name::<OrbModifier>(),
        std::any::type_name::<PowerRestriction>(),
        std::any::type_name::<QuantityExpr>(),
        std::any::type_name::<ResetRetention>(),
        std::any::type_name::<RunItemHook>(),
    );
};

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use crate::types::{CombatPhase, PotionInventory};

    fn bg() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    fn base_player_state(hp: i64, max_hp: i64, gold: i64) -> State {
        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, hp, max_hp).unwrap();
        p.gold = gold;
        actors.insert("p".to_owned(), p);
        State::new(actors, 42).unwrap()
    }

    fn make_deck_catalog(bg: &BoardGameCatalog, keys: &[&str]) -> (Catalog, Vec<String>) {
        let mut defs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut copies = BTreeMap::new();
        let mut deck = Vec::new();
        for (idx, key) in keys.iter().enumerate() {
            let card = bg.card(key).unwrap().clone();
            if seen.insert(card.key.clone()) {
                defs.push(card);
            }
            let copy = format!("c{}", idx + 1);
            copies.insert(copy.clone(), (*key).to_owned());
            deck.push(copy);
        }
        (Catalog::new(defs, copies).unwrap(), deck)
    }

    fn single_hook_relic(key: &str, event: &str, rule: Rule, consume_on: Option<&str>) -> Relic {
        let mut relic = prismatic_shard_relic();
        relic.key = key.to_owned();
        relic.orb_board = None;
        relic.abilities.key = key.to_owned();
        relic.consume_on = consume_on.map(str::to_owned);
        relic.run_hooks = vec![RunItemHook {
            struct_tag: StructTag::default(),
            event: event.to_owned(),
            effects: vec![rule],
        }];
        relic
    }

    #[test]
    fn prismatic_shard_matches_board_game_catalog() {
        let catalog = bg();
        assert_eq!(
            prismatic_shard_relic(),
            catalog.relic("BGPrismaticShard").unwrap().clone()
        );
    }

    #[test]
    fn equip_hooks_consume_on_equip_and_acquisition_egg_depletion() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R", "BGDefend_R"]);
        let state = base_player_state(8, 10, 0);

        let strike = catalog_bg.card("BGStrike_R").unwrap().clone();
        let defend = catalog_bg.card("BGDefend_R").unwrap().clone();
        let potion = catalog_bg.potion("BGFire Potion").unwrap().clone();

        let mut decks = BTreeMap::new();
        decks.insert(
            "normal".to_owned(),
            vec![
                DeckItem::Card(strike),
                DeckItem::Card(defend),
                DeckItem::Card(catalog_bg.card("BGBash").unwrap().clone()),
            ],
        );
        decks.insert("relic".to_owned(), Vec::new());

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            deck,
            RunItemsOptions {
                decks,
                potion_deck: Some(vec![potion]),
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        // Equip Old Coin (+10 gold), consumed on equip and returned to relic deck.
        let old_coin = catalog_bg.relic("BGOld Coin").unwrap().clone();
        assert!(RunItems::redraw_for_purchase(&old_coin));
        items
            .equip(old_coin.clone(), Some(RelicSource::Relic))
            .unwrap();
        assert_eq!(items.state.actor("p").unwrap().gold, 10);
        assert!(!items.relics.contains_key("BGOld Coin"));
        assert!(items.relic_history.contains("BGOld Coin"));
        assert_eq!(items.deck_len(RunItemDeckKind::Relic), 1);

        // Equip Molten Egg (3 charges, upgrade_obtained on attacks, consume_on: depletion).
        let molten_egg = catalog_bg.relic("BGMolten Egg 2").unwrap().clone();
        items.equip(molten_egg, Some(RelicSource::Relic)).unwrap();
        assert_eq!(items.relics["BGMolten Egg 2"].charges, Some(3));

        // Preview shows upgraded attack while Egg is charged.
        let bash = catalog_bg.card("BGBash").unwrap();
        let preview = RunItems::preview_card(bash, Some(&items), false);
        assert_eq!(preview.key, "BGBash+");

        // Claim 1 attack card from normal pack: Egg upgrades it and decrements charge to 2.
        items
            .resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                "normal_packs",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            ))])
            .unwrap();
        assert!(matches!(items.pending, Some(RunItemPending::Pack { .. })));
        items = items.step(&RunItemAction::ClaimRunReward(0)).unwrap();
        assert!(items.settled());
        assert_eq!(items.relics["BGMolten Egg 2"].charges, Some(2));
        let new_copy = items.deck.last().unwrap();
        assert_eq!(
            items
                .catalog
                .card_in_state(&items.state, new_copy)
                .unwrap()
                .key,
            "BGStrike_R+"
        );

        // Gain two more attacks to deplete Molten Egg (2 -> 1 -> 0 -> discarded to relic deck).
        let bash_card = bash.clone();
        items.obtain_card(bash_card.clone()).unwrap();
        items.obtain_card(bash_card).unwrap();
        assert!(!items.relics.contains_key("BGMolten Egg 2"));
        assert_eq!(items.deck_len(RunItemDeckKind::Relic), 2);
    }

    #[test]
    fn golden_tickets_pull_from_rare_and_return_to_normal_deck() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R"]);
        let state = base_player_state(10, 10, 0);

        let strike = catalog_bg.card("BGStrike_R").unwrap().clone();
        let bash = catalog_bg.card("BGBash").unwrap().clone();
        let bludgeon = catalog_bg.card("BGBludgeon").unwrap().clone();
        let immolate = catalog_bg.card("BGImmolate").unwrap().clone();

        let mut decks = BTreeMap::new();
        decks.insert(
            "normal".to_owned(),
            vec![
                DeckItem::GoldenTicket,
                DeckItem::Card(strike),
                DeckItem::Card(bash),
            ],
        );
        decks.insert(
            "rare".to_owned(),
            vec![DeckItem::Card(bludgeon), DeckItem::Card(immolate)],
        );

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            deck,
            RunItemsOptions {
                decks,
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        items
            .resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                "normal_packs",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            ))])
            .unwrap();

        let Some(RunItemPending::Pack { cards, sources, .. }) = &items.pending else {
            panic!("expected pack offer");
        };
        assert_eq!(
            sources,
            &[
                RunItemDeckKind::Rare,
                RunItemDeckKind::Normal,
                RunItemDeckKind::Normal
            ]
        );
        assert!(matches!(&cards[0], RunOfferItem::Card(c) if c.key == "BGBludgeon"));

        // Golden Ticket already returned to tail of normal deck; skip returns rare card to rare & normals to normal.
        assert_eq!(items.decks["normal"], vec![DeckItem::GoldenTicket]);
        items = items.step(&RunItemAction::SkipRunReward).unwrap();
        assert!(items.settled());
        assert_eq!(items.deck_len(RunItemDeckKind::Normal), 3);
        assert_eq!(items.deck_len(RunItemDeckKind::Rare), 2);
        assert!(matches!(
            &items.decks["rare"][1],
            DeckItem::Card(c) if c.key == "BGBludgeon"
        ));
    }

    #[test]
    fn prismatic_shard_granted_only_on_foreign_board_cards() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R"]);
        let state = base_player_state(10, 10, 0);

        let ball_lightning = catalog_bg.card("BGBallLightning").unwrap().clone();
        let claw = catalog_bg.card("BGClaw").unwrap().clone();
        let eruption = catalog_bg.card("BGEruption").unwrap().clone();

        let mut items =
            RunItems::new(state, "p", catalog, deck, RunItemsOptions::default()).unwrap();

        // Non-foreign source never grants Prismatic Shard even if card channels orbs.
        items
            .acquire_card(ball_lightning.clone(), Some(RunItemDeckKind::Normal))
            .unwrap();
        assert!(!items.relics.contains_key("BGPrismaticShard"));

        // Foreign source with card without orbs/stances does not grant Prismatic Shard.
        items
            .acquire_card(claw, Some(RunItemDeckKind::NormalDefect))
            .unwrap();
        assert!(!items.relics.contains_key("BGPrismaticShard"));

        // Foreign source with orb card grants BGPrismaticShard and unlocks prismatic orb board!
        items
            .acquire_card(ball_lightning, Some(RunItemDeckKind::NormalDefect))
            .unwrap();
        assert!(items.relics.contains_key("BGPrismaticShard"));
        assert_eq!(
            items.state.actor("p").unwrap().orb_board,
            Some(OrbBoard::Prismatic)
        );
        assert_eq!(items.state.actor("p").unwrap().orb_slots, 2);
        assert!(card_uses_foreign_board(&eruption));
    }

    #[test]
    fn upgrades_card_instances_and_catalog_and_master_deck_remove_runs() {
        let catalog_bg = bg();
        let strike = catalog_bg.card("BGStrike_R").unwrap().clone();
        let mut curse = catalog_bg.card("BGInjury").unwrap().clone();
        curse.key = "TestRemoveCurse".to_owned();
        curse.purgeable = true;
        curse.on_master_deck_remove = Some(Box::new(Rule::Effect(Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(Target::Binding("self".to_owned())),
            amount: Quantity::literal("hp", 2),
            source: None,
        })));

        let mut copies = BTreeMap::new();
        copies.insert("c_cat".to_owned(), strike.key.clone());
        let catalog = Catalog::new(vec![strike.clone()], copies).unwrap();

        let mut state = base_player_state(10, 10, 0);
        state.card_instances.insert("c_inst".to_owned(), strike);
        state.card_instances.insert("c_curse".to_owned(), curse);

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            vec![
                "c_cat".to_owned(),
                "c_inst".to_owned(),
                "c_curse".to_owned(),
            ],
            RunItemsOptions::default(),
        )
        .unwrap();

        // Upgrade both catalog-backed and state.card_instances-backed copies.
        items.upgrade("c_cat").unwrap();
        items.upgrade("c_inst").unwrap();
        assert_eq!(items.catalog.card("c_cat").unwrap().key, "BGStrike_R+");
        assert_eq!(items.state.card_instances["c_inst"].key, "BGStrike_R+");

        // Remove card executes on_master_deck_remove (losing 2 HP).
        items.remove_card("c_curse").unwrap();
        assert_eq!(items.state.actor("p").unwrap().hp, 8);
        assert_eq!(items.deck, vec!["c_cat".to_owned(), "c_inst".to_owned()]);
    }

    #[test]
    fn omamori_policy_wing_boots_peace_pipe_and_calling_bell() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R", "BGDefend_R"]);
        let state = base_player_state(10, 10, 0);

        let injury = catalog_bg.card("BGInjury").unwrap().clone();
        let vajra = catalog_bg.relic("BGVajra").unwrap().clone();
        let anchor = catalog_bg.relic("BGAnchor").unwrap().clone();
        let stone = catalog_bg.relic("BGOddly Smooth Stone").unwrap().clone();
        let mut decks = BTreeMap::new();
        decks.insert("curse".to_owned(), vec![DeckItem::Card(injury)]);
        decks.insert(
            "relic".to_owned(),
            vec![
                DeckItem::Relic(vajra),
                DeckItem::Relic(anchor),
                DeckItem::Relic(stone),
            ],
        );

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            deck,
            RunItemsOptions {
                decks,
                room_targets: vec!["r2_1".to_owned(), "r2_3".to_owned()],
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        // Equip Omamori (block_curses passive policy) and Wing Boots (3 map charges).
        let omamori = catalog_bg.relic("BGOmamori").unwrap().clone();
        let wing_boots = catalog_bg.relic("BGWingedGreaves").unwrap().clone();
        items.equip(omamori, Some(RelicSource::Relic)).unwrap();
        items.equip(wing_boots, Some(RelicSource::Relic)).unwrap();
        assert!(items.has_policy("block_curses"));
        assert!(items.can_ignore_path("BGWingedGreaves"));
        items.spend_path_charge("BGWingedGreaves").unwrap();
        assert_eq!(items.relics["BGWingedGreaves"].charges, Some(2));

        // Equip Calling Bell (boss relic, consume_on: equip, equip: relic_offer 3, after_relic_offers: gain_curses 1).
        let calling_bell = catalog_bg.relic("BGCalling Bell").unwrap().clone();
        items.equip(calling_bell, Some(RelicSource::Boss)).unwrap();
        assert!(!items.relics.contains_key("BGCalling Bell"));
        for _ in 0..3 {
            assert!(matches!(items.pending, Some(RunItemPending::Pack { .. })));
            items = items.step(&RunItemAction::ClaimRunReward(0)).unwrap();
        }
        // Curse blocked by Omamori, so deck count remains 2.
        assert!(items.settled());
        assert_eq!(items.deck.len(), 2);
        assert!(items.relics.contains_key("BGVajra"));
        assert!(items.relics.contains_key("BGAnchor"));
        assert!(items.relics.contains_key("BGOddly Smooth Stone"));

        // Bottled card cannot be removed by Peace Pipe rest hook.
        items.bottled = vec!["c1".to_owned()];
        let peace_pipe = catalog_bg.relic("BGPeace Pipe").unwrap().clone();
        items.equip(peace_pipe, Some(RelicSource::Relic)).unwrap();
        items.rest().unwrap();
        let Some(RunItemPending::Cards { candidates, .. }) = &items.pending else {
            panic!("expected Peace Pipe remove choice");
        };
        assert_eq!(candidates, &vec!["c2".to_owned()]);
    }

    #[test]
    fn outside_combat_potion_use_and_full_potion_offer_reward() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R"]);
        let mut state = base_player_state(5, 10, 0);
        let blood_potion = catalog_bg.potion("BGBloodPotion").unwrap().clone();
        let fire_potion = catalog_bg.potion("BGFire Potion").unwrap().clone();
        let block_potion = catalog_bg.potion("BGBlock Potion").unwrap().clone();
        state = PotionInventoryOps::put(
            state,
            "p",
            PotionInventory::new(vec![blood_potion, fire_potion], 2).unwrap(),
        )
        .unwrap();

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            deck,
            RunItemsOptions {
                potion_deck: Some(vec![block_potion]),
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        // Only BloodPotion has outside_combat = true.
        let legal = items.legal_actions().unwrap();
        assert_eq!(
            legal,
            vec![RunItemAction::Shared(CombatAction::UsePotion(0))]
        );

        items = items
            .step(&RunItemAction::Shared(CombatAction::UsePotion(0)))
            .unwrap();
        assert_eq!(items.state.actor("p").unwrap().hp, 7);
        assert_eq!(PotionInventoryOps::get(&items.state, "p").items.len(), 1);

        // Reveal potion reward while full forces discard or skip before accepting.
        items
            .resolve_effects(vec![RunQueueItem::PotionReward(PotionReward {
                owner: Target::Id("p".to_owned()),
                count: Quantity::literal("count", 1),
            })])
            .unwrap();
        assert!(!items.settled());
        let offer_legal = items.legal_actions().unwrap();
        assert!(offer_legal.contains(&RunItemAction::Shared(CombatAction::ClaimPotionOffer(0))));
        items = items
            .step(&RunItemAction::Shared(CombatAction::ClaimPotionOffer(0)))
            .unwrap();
        assert!(items.settled());
        assert_eq!(PotionInventoryOps::get(&items.state, "p").items.len(), 2);
    }

    #[test]
    fn combat_item_courier_handoff_roundtrip_with_full_potion_belt() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R"]);

        let courier = catalog_bg.relic("BGTheCourier").unwrap().clone();
        let vajra = catalog_bg.relic("BGVajra").unwrap().clone();
        let anchor = catalog_bg.relic("BGAnchor").unwrap().clone();
        let fire_potion = catalog_bg.potion("BGFire Potion").unwrap().clone();
        let block_potion = catalog_bg.potion("BGBlock Potion").unwrap().clone();
        let swift_potion = catalog_bg.potion("BGSwift Potion").unwrap().clone();

        let mut run_state = base_player_state(10, 10, 20);
        run_state = PotionInventoryOps::put(
            run_state,
            "p",
            PotionInventory::new(vec![fire_potion, block_potion.clone()], 2).unwrap(),
        )
        .unwrap();

        let mut decks = BTreeMap::new();
        decks.insert(
            "relic".to_owned(),
            vec![DeckItem::Relic(vajra), DeckItem::Relic(anchor)],
        );

        let mut items = RunItems::new(
            run_state,
            "p",
            catalog.clone(),
            deck,
            RunItemsOptions {
                decks,
                relics: vec![(courier.clone(), Some(RelicSource::Relic))],
                potion_deck: Some(vec![swift_potion]),
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        let (next_items, combat) = items
            .begin_encounter(RunEncounter {
                members: vec![(
                    catalog_bg
                        .monster("BGAcidSlime_L_hard_4SW")
                        .unwrap()
                        .clone(),
                    0,
                )],
                boss_indices: Vec::new(),
                reward: None,
                ascension: 0,
                seed: 7,
                carry_event_die_uses: false,
            })
            .unwrap();
        items = next_items;

        let mut combat = combat;
        // Put combat into Play phase with a locked die for immediate UseRelic test.
        combat.phase = CombatPhase::Play;
        combat.turn = 1;
        combat.state.die = Die {
            initial: Some(1),
            face: Some(1),
            locked: true,
            pending: None,
        };
        let mut z = combat.state.zones("p").unwrap().clone();
        z.hand = vec!["c1".to_owned()];
        z.draw.clear();
        combat.state.put_zones("p", z).unwrap();

        let use_courier =
            CombatAction::UseRelic(PowerChangeOps::item_key("relic", "BGTheCourier").unwrap());
        let (combat, _) = combat.step(&use_courier).unwrap();
        assert!(combat.state.run_item_request.is_some());

        items = items.open_combat_item(&combat).unwrap();
        let deck_actions = items.combat_item_actions(&combat).unwrap();
        assert!(deck_actions.contains(&RunItemAction::SelectItemDeck(PurchaseDeckKind::Potion)));
        assert!(deck_actions.contains(&RunItemAction::SelectItemDeck(PurchaseDeckKind::Relic)));

        // Choose potion deck -> Swift Potion offered -> Buy -> belt full -> use combat-only Fire Potion (0) -> ChooseEnemy -> claim Swift Potion -> resume_combat_item!
        let (items, combat, _) = items
            .step_combat_item(
                combat,
                &RunItemAction::SelectItemDeck(PurchaseDeckKind::Potion),
            )
            .unwrap();
        let (items, combat, _) = items
            .step_combat_item(combat, &RunItemAction::BuyItem)
            .unwrap();
        let mid_actions = items.combat_item_actions(&combat).unwrap();
        assert!(mid_actions.contains(&RunItemAction::Shared(CombatAction::UsePotion(0))));

        let (items, combat, _) = items
            .step_combat_item(combat, &RunItemAction::Shared(CombatAction::UsePotion(0)))
            .unwrap();
        let enemy_id = combat.enemy_order[0].clone();
        let (items, combat, _) = items
            .step_combat_item(
                combat,
                &RunItemAction::Shared(CombatAction::ChooseEnemy(
                    crate::types::ChooseEnemyTarget::Single(enemy_id.clone()),
                )),
            )
            .unwrap();
        assert!(combat.state.actor(&enemy_id).unwrap().hp < 12);
        let (items, combat, _) = items
            .step_combat_item(
                combat,
                &RunItemAction::Shared(CombatAction::ClaimPotionOffer(0)),
            )
            .unwrap();
        assert!(items.settled());
        let (items, combat) = items.resume_combat_item(combat).unwrap();

        assert!(items.combat_item.is_none());
        assert!(combat.state.run_item_request.is_none());
        assert_eq!(combat.phase, CombatPhase::Play);
        assert_eq!(
            PotionInventoryOps::get(&combat.state, "p")
                .items
                .iter()
                .map(|p| p.key.as_str())
                .collect::<Vec<_>>(),
            vec!["BGBlock Potion", "BGSwift Potion"]
        );

        // Observe outputs cleanly without panicking and matches expected keys.
        let obs = items.observe().unwrap();
        assert!(obs.get("state").is_some());
        assert!(obs.get("legal_actions").is_some());
    }

    #[test]
    fn event_die_control_and_secret_portal_room_jump() {
        let catalog_bg = bg();
        let (catalog, deck) = make_deck_catalog(&catalog_bg, &["BGStrike_R"]);
        let mut state = base_player_state(10, 10, 0);
        let gamb = catalog_bg.potion("BGGamblersBrew").unwrap().clone();
        state = PotionInventoryOps::put(state, "p", PotionInventory::new(vec![gamb], 3).unwrap())
            .unwrap();

        let mut items = RunItems::new(
            state,
            "p",
            catalog,
            deck,
            RunItemsOptions {
                room_targets: vec!["r11_2".to_owned(), "boss".to_owned()],
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        items.roll_event_die().unwrap();
        let legal = items.legal_actions().unwrap();
        assert!(legal.contains(&RunItemAction::LockEventDie));
        items = items.step(&RunItemAction::LockEventDie).unwrap();
        assert!(items.state.die.locked);
        assert!(items.settled());

        // Secret Portal / manual jump_rooms rule
        let portal = single_hook_relic(
            "TestPortal",
            "manual",
            Rule::RunItemEffect(RunItemEffect::new("jump_rooms", None, None, 0)),
            Some("manual"),
        );
        items.equip(portal, Some(RelicSource::Relic)).unwrap();
        items.activate("TestPortal").unwrap();
        assert_eq!(
            items.legal_actions().unwrap(),
            vec![
                RunItemAction::JumpRoom("r11_2".to_owned()),
                RunItemAction::JumpRoom("boss".to_owned()),
            ]
        );
        items = items
            .step(&RunItemAction::JumpRoom("boss".to_owned()))
            .unwrap();
        assert_eq!(items.room_jump.as_deref(), Some("boss"));
        assert!(items.settled());
    }
}
