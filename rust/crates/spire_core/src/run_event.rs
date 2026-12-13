//! Ordered staged Event resolution, die rolls, payments, and Neow blessing execution
//! (`Spire.RunEvent` + `Spire.RunEventDefinition`).

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::{
    CardFilter, Effect, EffectTarget, PotionReward, Quantity, QuantityExpr, Rule, RunItemEffect,
    StructTag, Target,
};
use crate::catalog::{
    BoardGameCatalog, EncounterReward, OptionEncounter, Power, Relic, RunEventDefinition,
    RunEventOption, RunEventRule,
};
use crate::enemies::m2b_host;
use crate::eval::{eval_card_filter, eval_quantity};
use crate::run_decks::Character;
use crate::run_items::{RunItemDeckKind, RunItems, RunQueueItem};
use crate::subsystems::PotionInventoryOps;

/// Payment supplied when choosing an Event option (`{:relic, key} | {:potion, index} | {:card, copy}`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum EventPayment {
    Relic(String),
    Potion(usize),
    Card(String),
}

/// Encounter category available for Event combat options (`:combat | :elite`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EncounterCategoryShort {
    Combat,
    Elite,
}

impl EncounterCategoryShort {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Combat => "combat",
            Self::Elite => "elite",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "combat" => Ok(Self::Combat),
            "elite" => Ok(Self::Elite),
            other => Err(format!("unknown short encounter category: {other}")),
        }
    }
}

/// Legal choice produced by `RunEventState::actions` (maps to `RunAction::Event`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct EventAction {
    pub key: String,
    pub payment: Option<EventPayment>,
}

/// Result of advancing an active `RunEventState` (`{:waiting, event, items, rng} | {:done, event, items, rng}`).
#[derive(Debug, Clone, PartialEq)]
pub enum EventAdvance {
    Waiting {
        event: RunEventState,
        items: RunItems,
        rng: Rng,
    },
    Done {
        event: RunEventState,
        items: RunItems,
        rng: Rng,
    },
}

use crate::rng::Rng;

/// Active staged Event runtime state (`Spire.RunEvent`, all 12 fields).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RunEventState {
    pub definition: RunEventDefinition,
    pub option: Option<RunEventOption>,
    pub roll: Option<i64>,
    pub revealed_relic: Option<String>,
    pub hidden_relic: Option<String>,
    pub payment: Option<EventPayment>,
    pub payment_rarity: Option<String>,
    pub skip_option: Option<String>,
    pub available_encounters: Vec<EncounterCategoryShort>,
    pub stage: Option<String>,
    pub effects: Vec<RunEventRule>,
    pub revealed_cards: Vec<String>,
}

impl RunEventState {
    /// Constructs a synthetic single-option Event script (matching `RunEvent.script/2`).
    pub fn script(key: impl Into<String>, effects: Vec<RunEventRule>) -> Self {
        let option = RunEventOption {
            struct_tag: StructTag::default(),
            key: "resolve".to_owned(),
            effects: effects.clone(),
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
            die_faces: Vec::new(),
            no_removable_revealed: false,
            encounter_room: false,
            opens_shop: false,
        };
        let definition = RunEventDefinition {
            struct_tag: StructTag::default(),
            key: key.into(),
            options: vec![option.clone()],
            first_skip_option: None,
            reveal_cards: 0,
            select_relic: None,
            locks_relic_activation: false,
            first_floor_skip: false,
        };
        Self {
            definition,
            option: Some(option),
            roll: None,
            revealed_relic: None,
            hidden_relic: None,
            payment: None,
            payment_rarity: None,
            skip_option: None,
            available_encounters: vec![
                EncounterCategoryShort::Combat,
                EncounterCategoryShort::Elite,
            ],
            stage: Some("intro".to_owned()),
            effects,
            revealed_cards: Vec::new(),
        }
    }

    /// Reveals an Event definition, drawing any hidden/visible cards or relics (`RunEvent.reveal/4`).
    #[inline(never)]
    pub fn reveal(
        definition: RunEventDefinition,
        items: &RunItems,
        mut rng: Rng,
        skip_option: Option<String>,
    ) -> Result<(Self, Rng), String> {
        let revealed_cards = if definition.reveal_cards > 0 {
            let mut deck = items.deck.clone();
            rng.shuffle(&mut deck);
            deck.truncate(definition.reveal_cards as usize);
            deck
        } else {
            Vec::new()
        };

        let relics = if definition.select_relic.is_some() {
            let mut payable: Vec<String> = items
                .order
                .iter()
                .filter(|k| items.payable_relic(k))
                .cloned()
                .collect();
            rng.shuffle(&mut payable);
            payable
        } else {
            Vec::new()
        };

        let revealed_relic = if definition.select_relic.as_deref() == Some("visible") {
            relics.first().cloned()
        } else {
            None
        };
        let hidden_relic = if definition.select_relic.as_deref() == Some("hidden") {
            relics.first().cloned()
        } else {
            None
        };

        Ok((
            Self {
                definition,
                option: None,
                roll: None,
                revealed_relic,
                hidden_relic,
                payment: None,
                payment_rarity: None,
                skip_option,
                available_encounters: vec![
                    EncounterCategoryShort::Combat,
                    EncounterCategoryShort::Elite,
                ],
                stage: Some("intro".to_owned()),
                effects: Vec::new(),
                revealed_cards,
            },
            rng,
        ))
    }

    /// Public Event projection matching `Spire.RunEvent.observe/3`.
    #[inline(never)]
    pub fn observe(&self, items: &RunItems, character: Option<Character>) -> Result<Value, String> {
        let options = if self.option.is_none() {
            let visible = if self.definition.key == "neow" {
                self.definition.options.iter().collect::<Vec<_>>()
            } else {
                self.options(items, character)?
            };
            visible.into_iter().map(observe_option).collect()
        } else {
            Vec::new()
        };

        Ok(json!({
            "key": self.definition.key,
            "stage": self.stage,
            "revealed_relic": self.revealed_relic,
            "revealed_cards": self.revealed_cards,
            "options": options,
        }))
    }

    /// Legal Event option choices (`RunEvent.actions/3`).
    #[inline(never)]
    pub fn actions(
        &self,
        items: &RunItems,
        character: Option<Character>,
    ) -> Result<Vec<EventAction>, String> {
        if self.option.is_some() {
            return Ok(Vec::new());
        }
        let mut out = Vec::new();
        for option in self.options(items, character)? {
            match self.payments(option, items)? {
                None => out.push(EventAction {
                    key: option.key.clone(),
                    payment: None,
                }),
                Some(payments) => {
                    for payment in payments {
                        out.push(EventAction {
                            key: option.key.clone(),
                            payment: Some(payment),
                        });
                    }
                }
            }
        }
        Ok(out)
    }

    /// Selects an Event option and optional payment (`RunEvent.choose/3`).
    pub fn choose(mut self, key: &str, payment: Option<EventPayment>) -> Result<Self, String> {
        let option = self
            .definition
            .options
            .iter()
            .find(|o| o.key == key && Some(o.stage.as_str()) == self.stage.as_deref())
            .cloned()
            .ok_or_else(|| format!("unknown event option {key} at stage {:?}", self.stage))?;
        self.effects = option.effects.clone();
        self.option = Some(option);
        self.payment = payment;
        self.payment_rarity = None;
        Ok(self)
    }

    /// Executes queued Event rules until waiting on `RunItems`/next stage or done (`RunEvent.advance/3`).
    #[inline(never)]
    pub fn advance(self, items: RunItems, rng: Rng) -> Result<EventAdvance, String> {
        self.advance_with_catalog(items, rng, None)
    }

    /// Like `advance`, optionally consulting `BoardGameCatalog` for `"equip"` relic keys.
    #[inline(never)]
    pub fn advance_with_catalog(
        mut self,
        mut items: RunItems,
        mut rng: Rng,
        catalog: Option<&BoardGameCatalog>,
    ) -> Result<EventAdvance, String> {
        loop {
            if !items.settled() || self.option.is_none() {
                return Ok(EventAdvance::Waiting {
                    event: self,
                    items,
                    rng,
                });
            }
            if items.state.actor(&items.owner)?.hp == 0 {
                return Ok(EventAdvance::Done {
                    event: self,
                    items,
                    rng,
                });
            }
            if !self.effects.is_empty() {
                let rule = self.effects.remove(0);
                let (next_event, next_items, next_rng) =
                    self.apply_rule(rule, items, rng, catalog)?;
                self = next_event;
                items = next_items;
                rng = next_rng;
                continue;
            }
            if let Some(next_stage) = self.option.as_ref().and_then(|o| o.next_stage.clone()) {
                self.option = None;
                self.stage = Some(next_stage);
                return Ok(EventAdvance::Waiting {
                    event: self,
                    items,
                    rng,
                });
            }
            return Ok(EventAdvance::Done {
                event: self,
                items,
                rng,
            });
        }
    }

    #[inline(never)]
    fn options(
        &self,
        items: &RunItems,
        character: Option<Character>,
    ) -> Result<Vec<&RunEventOption>, String> {
        let Some(stage) = self.stage.as_deref() else {
            return Ok(Vec::new());
        };
        let inventory = PotionInventoryOps::get(&items.state, &items.owner);
        let mut removals: Vec<&str> = Vec::new();
        let mut transforms: usize = 0;
        let mut upgrades: usize = 0;

        for copy in &items.deck {
            if items.removable(copy)? {
                removals.push(copy.as_str());
                if items.transformable(copy)? {
                    transforms += 1;
                }
            }
            if items
                .catalog
                .card_in_state(&items.state, copy)?
                .upgrade
                .is_some()
            {
                upgrades += 1;
            }
        }

        let relics = items
            .order
            .iter()
            .filter(|k| items.payable_relic(k))
            .count();
        let actor = items.state.actor(&items.owner)?;
        let die = &items.state.die;
        let capacity = items.transform_capacity();

        let mut out = Vec::new();
        for option in &self.definition.options {
            if option.stage != stage {
                continue;
            }
            if self
                .skip_option
                .as_deref()
                .is_some_and(|skip| skip != option.key)
            {
                continue;
            }
            if option
                .required_relic
                .as_deref()
                .is_some_and(|req| !items.relics.contains_key(req))
            {
                continue;
            }
            if option
                .required_potion
                .as_deref()
                .is_some_and(|req| !inventory.items.iter().any(|p| p.key == req))
            {
                continue;
            }
            if option
                .excluded_character
                .as_deref()
                .is_some_and(|exc| character.map(|c| c.as_str()) == Some(exc))
            {
                continue;
            }
            let encounter_ok = match &option.encounter {
                Some(OptionEncounter::Kind(kind)) => match kind.as_str() {
                    "combat" => self
                        .available_encounters
                        .contains(&EncounterCategoryShort::Combat),
                    "elite" => self
                        .available_encounters
                        .contains(&EncounterCategoryShort::Elite),
                    _ => true,
                },
                _ => true,
            };
            if !encounter_ok {
                continue;
            }
            if option
                .die_success
                .is_some_and(|expected| Some(expected) != self.success(items))
            {
                continue;
            }
            if !option.die_faces.is_empty()
                && !die.face.is_some_and(|f| option.die_faces.contains(&f))
            {
                continue;
            }
            if let Some(slot) = option.revealed_card_slot {
                let valid = slot >= 0
                    && self
                        .revealed_cards
                        .get(slot as usize)
                        .is_some_and(|c| removals.contains(&c.as_str()));
                if !valid {
                    continue;
                }
            }
            if option.no_removable_revealed
                && self
                    .revealed_cards
                    .iter()
                    .any(|c| removals.contains(&c.as_str()))
            {
                continue;
            }
            if option.min_gold > actor.gold
                || option.min_potions > inventory.items.len() as i64
                || option.min_relics > relics as i64
                || option.min_cards > items.deck.len() as i64
                || option.min_upgrades > upgrades as i64
                || option.min_transforms > transforms.min(capacity) as i64
            {
                continue;
            }
            if !self.payable_services(option, items, &removals, transforms, upgrades)? {
                continue;
            }
            if matches!(self.payments(option, items)?, Some(ref list) if list.is_empty()) {
                continue;
            }
            out.push(option);
        }
        Ok(out)
    }

    fn payable_services(
        &self,
        option: &RunEventOption,
        items: &RunItems,
        removals: &[&str],
        transforms: usize,
        upgrades: usize,
    ) -> Result<bool, String> {
        let host = m2b_host();
        for rule in &option.effects {
            let amount = eval_quantity(&rule.amount, &items.state, None, &host)?;
            let ok = match rule.op.as_str() {
                "take_revealed_relic" => self
                    .revealed_relic
                    .as_deref()
                    .is_some_and(|k| items.payable_relic(k)),
                "take_hidden_relic" => self
                    .hidden_relic
                    .as_deref()
                    .is_some_and(|k| items.payable_relic(k)),
                "upgrade_cards" if option.min_gold > 0 => (upgrades as i64) >= amount,
                "remove_cards" if option.min_gold > 0 || !rule.rarities.is_empty() => {
                    let mut matching = 0i64;
                    for &copy in removals {
                        if rule.rarities.is_empty() {
                            matching += 1;
                        } else {
                            let c = items.catalog.card_in_state(&items.state, copy)?;
                            if c.rarity
                                .as_deref()
                                .is_some_and(|r| rule.rarities.iter().any(|x| x == r))
                            {
                                matching += 1;
                            }
                        }
                    }
                    matching >= amount
                }
                "transform_cards" => {
                    let count = (transforms as i64).min(amount);
                    count <= items.transform_capacity() as i64
                }
                "gain_normal" => amount <= items.transform_capacity() as i64,
                _ => true,
            };
            if !ok {
                return Ok(false);
            }
        }
        Ok(true)
    }

    fn payments(
        &self,
        option: &RunEventOption,
        items: &RunItems,
    ) -> Result<Option<Vec<EventPayment>>, String> {
        if option
            .effects
            .iter()
            .any(|r| r.op == "pay_relic" || r.op == "trade_relic")
        {
            let list = items
                .order
                .iter()
                .filter(|k| items.payable_relic(k))
                .cloned()
                .map(EventPayment::Relic)
                .collect();
            return Ok(Some(list));
        }

        if option.effects.iter().any(|r| r.op == "pay_potion") {
            let inv = PotionInventoryOps::get(&items.state, &items.owner);
            let list = inv
                .items
                .iter()
                .enumerate()
                .filter(|(_, p)| {
                    option
                        .required_potion
                        .as_deref()
                        .is_none_or(|req| req == p.key)
                })
                .map(|(index, _)| EventPayment::Potion(index))
                .collect();
            return Ok(Some(list));
        }

        let rnu = remove_and_upgrade(option);
        if option.effects.iter().any(|r| r.card_rarity.is_some()) || rnu {
            let mut list = Vec::new();
            for copy in &items.deck {
                if items.removable(copy)? && (!rnu || can_upgrade_after(items, copy)?) {
                    list.push(EventPayment::Card(copy.clone()));
                }
            }
            return Ok(Some(list));
        }

        if option.effects.iter().any(|r| r.op == "remove_revealed") {
            let present = option
                .revealed_card_slot
                .is_some_and(|slot| slot >= 0 && (slot as usize) < self.revealed_cards.len());
            return if present {
                Ok(None)
            } else {
                Ok(Some(Vec::new()))
            };
        }

        Ok(None)
    }

    fn success(&self, items: &RunItems) -> Option<bool> {
        if items.state.die.locked {
            if let (Some(face), Some(roll)) = (items.state.die.face, self.roll) {
                return Some(face >= roll);
            }
        }
        None
    }

    #[inline(never)]
    fn apply_rule(
        mut self,
        rule: RunEventRule,
        items: RunItems,
        rng: Rng,
        catalog: Option<&BoardGameCatalog>,
    ) -> Result<(Self, RunItems, Rng), String> {
        let rarity = match &self.payment_rarity {
            Some(r) => Some(r.clone()),
            None => match &self.payment {
                Some(EventPayment::Card(copy)) => {
                    let card = items.catalog.card_in_state(&items.state, copy)?;
                    if card.kind == "curse" {
                        Some("curse".to_owned())
                    } else {
                        card.rarity.clone()
                    }
                }
                _ => None,
            },
        };

        let rarity_ok = rule.card_rarity.is_none() || rule.card_rarity == rarity;
        let die_ok = rule.die_success.is_none() || rule.die_success == self.success(&items);
        if rarity_ok && die_ok {
            let amount = eval_quantity(&rule.amount, &items.state, None, &m2b_host())?;
            self.payment_rarity = rarity;
            self.resolve(&rule, amount, items, rng, catalog)
        } else {
            Ok((self, items, rng))
        }
    }

    #[inline(never)]
    fn resolve(
        mut self,
        rule: &RunEventRule,
        amount: i64,
        mut items: RunItems,
        mut rng: Rng,
        catalog: Option<&BoardGameCatalog>,
    ) -> Result<(Self, RunItems, Rng), String> {
        match rule.op.as_str() {
            "damage" | "heal" | "lose_hp" | "gain_gold" | "lose_gold" | "lose_all_gold"
            | "heal_full" | "gain_max_hp" | "lose_max_hp" => {
                let actor = items.state.actor(&items.owner)?.clone();
                let owner = items.owner.clone();
                let target = EffectTarget::Target(Target::Id(owner));
                let effects = match rule.op.as_str() {
                    "heal_full" => vec![RunQueueItem::Effect(Effect {
                        op: "heal".to_owned(),
                        target,
                        amount: Quantity::literal("hp", actor.max_hp),
                        source: None,
                    })],
                    "lose_all_gold" => vec![RunQueueItem::Effect(Effect {
                        op: "lose_gold".to_owned(),
                        target,
                        amount: Quantity::literal("gold", actor.gold),
                        source: None,
                    })],
                    "gain_max_hp" => vec![
                        RunQueueItem::RunItemEffect(RunItemEffect::new(
                            "set_max_hp",
                            Some(Quantity::literal("hp", actor.max_hp + amount)),
                            None,
                            0,
                        )),
                        RunQueueItem::Effect(Effect {
                            op: "heal".to_owned(),
                            target,
                            amount: rule.amount.clone(),
                            source: None,
                        }),
                    ],
                    "lose_max_hp" => vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                        "set_max_hp",
                        Some(Quantity::literal("hp", (actor.max_hp - amount).max(1))),
                        None,
                        0,
                    ))],
                    other => vec![RunQueueItem::Effect(Effect {
                        op: other.to_owned(),
                        target,
                        amount: rule.amount.clone(),
                        source: None,
                    })],
                };
                items.resolve_effects(effects)?;
                Ok((self, items, rng))
            }
            "roll" => {
                self.roll = Some(amount);
                items.roll_event_die()?;
                Ok((self, items, rng))
            }
            "gain_potions" => {
                let pr = PotionReward {
                    owner: Target::Id(items.owner.clone()),
                    count: rule.amount.clone(),
                };
                items.resolve_effects(vec![RunQueueItem::PotionReward(pr)])?;
                Ok((self, items, rng))
            }
            "equip" => {
                let key = rule
                    .relic
                    .as_deref()
                    .ok_or_else(|| "event equip rule missing relic key".to_owned())?;
                if !items.relics.contains_key(key) {
                    let relic = resolve_event_relic(key, catalog)?;
                    items.equip(relic, None)?;
                }
                Ok((self, items, rng))
            }
            op @ ("gain_normal" | "gain_rare" | "gain_colorless") => {
                let kind = match op {
                    "gain_normal" => RunItemDeckKind::Normal,
                    "gain_rare" => RunItemDeckKind::Rare,
                    "gain_colorless" => RunItemDeckKind::Colorless,
                    _ => unreachable!(),
                };
                items.gain_rewards(kind, amount.max(0) as usize)?;
                Ok((self, items, rng))
            }
            op @ ("normal_offer" | "rare_offer") => {
                let kind = if op == "normal_offer" {
                    RunItemDeckKind::Normal
                } else {
                    RunItemDeckKind::Rare
                };
                let character = rule
                    .character
                    .as_deref()
                    .map(Character::from_str)
                    .transpose()?;
                items.open_card_offer(kind, amount.max(0) as usize, character)?;
                Ok((self, items, rng))
            }
            "normal_packs" => {
                items.resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                    "normal_packs",
                    Some(rule.amount.clone()),
                    None,
                    0,
                ))])?;
                Ok((self, items, rng))
            }
            "colorless_packs" => {
                let packs = amount.max(0) as usize;
                let effects = (0..packs)
                    .map(|_| {
                        RunQueueItem::RunItemEffect(RunItemEffect::new(
                            "colorless_offer",
                            Some(Quantity::literal("count", 3)),
                            None,
                            0,
                        ))
                    })
                    .collect();
                items.resolve_effects(effects)?;
                Ok((self, items, rng))
            }
            op @ ("gain_curses" | "relic_offer" | "gain_relic" | "boss_offer") => {
                let kind = if op == "gain_relic" {
                    "relic_offer"
                } else {
                    op
                };
                let minimum = if op == "gain_relic" { 1 } else { 0 };
                items.resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                    kind,
                    Some(rule.amount.clone()),
                    None,
                    minimum,
                ))])?;
                Ok((self, items, rng))
            }
            "random_upgrade" => {
                let mut upgradeable = Vec::new();
                for copy in &items.deck {
                    if items
                        .catalog
                        .card_in_state(&items.state, copy)?
                        .upgrade
                        .is_some()
                    {
                        upgradeable.push(copy.clone());
                    }
                }
                rng.shuffle(&mut upgradeable);
                let take = (amount.max(0) as usize).min(upgradeable.len());
                items.upgrade_random(&upgradeable[..take])?;
                Ok((self, items, rng))
            }
            "remove_cards" if matches!(self.payment, Some(EventPayment::Card(_))) => {
                let Some(EventPayment::Card(copy)) = self.payment.take() else {
                    unreachable!()
                };
                items.remove_card(&copy)?;
                Ok((self, items, rng))
            }
            op @ ("remove_revealed" | "remove_curses") => {
                let copies: Vec<String> = if op == "remove_revealed" {
                    let slot = self
                        .option
                        .as_ref()
                        .and_then(|o| o.revealed_card_slot)
                        .ok_or_else(|| "remove_revealed missing revealed_card_slot".to_owned())?;
                    if slot >= 0 {
                        self.revealed_cards
                            .get(slot as usize)
                            .cloned()
                            .into_iter()
                            .collect()
                    } else {
                        Vec::new()
                    }
                } else {
                    let mut curses = Vec::new();
                    for copy in &items.deck {
                        if items.catalog.card_in_state(&items.state, copy)?.kind == "curse" {
                            curses.push(copy.clone());
                        }
                    }
                    curses
                };
                for copy in copies {
                    if items.removable(&copy)? {
                        items.remove_card(&copy)?;
                    }
                }
                Ok((self, items, rng))
            }
            op @ ("remove_cards" | "remove_tag" | "upgrade_cards" | "upgrade_first"
            | "transform_cards") => {
                let mut filters = Vec::new();
                if let Some(tag) = &rule.card_tag {
                    filters.push(CardFilter::Tag(tag.clone()));
                }
                if !rule.rarities.is_empty() {
                    filters.push(CardFilter::Any(
                        rule.rarities
                            .iter()
                            .map(|r| CardFilter::Rarity(r.clone()))
                            .collect(),
                    ));
                }
                let filter = if filters.is_empty() {
                    None
                } else {
                    Some(CardFilter::All(filters))
                };

                if op == "remove_tag" {
                    let mut candidates: Vec<(String, bool)> = Vec::new();
                    for copy in &items.deck {
                        if items.removable(copy)? {
                            let card = items.catalog.card_in_state(&items.state, copy)?;
                            let matched = match &filter {
                                Some(f) => eval_card_filter(f, card)?,
                                None => true,
                            };
                            if matched {
                                candidates.push((copy.clone(), card.upgrade.is_some()));
                            }
                        }
                    }
                    let chosen = candidates
                        .iter()
                        .find(|(_, up)| *up)
                        .or_else(|| candidates.first())
                        .map(|(copy, _)| copy.clone());
                    if let Some(copy) = chosen {
                        items.remove_card(&copy)?;
                    }
                } else {
                    items.resolve_effects(vec![RunQueueItem::RunItemEffect(
                        RunItemEffect::new(op, Some(rule.amount.clone()), filter, amount),
                    )])?;
                }
                Ok((self, items, rng))
            }
            "pay_potion" => {
                let Some(EventPayment::Potion(index)) = self.payment else {
                    return Err("pay_potion requires a potion payment".to_owned());
                };
                let (next_state, _) =
                    PotionInventoryOps::discard(items.state, &items.owner, index)?;
                items.state = next_state;
                Ok((self, items, rng))
            }
            op @ ("pay_relic" | "take_hidden_relic" | "take_revealed_relic" | "trade_relic") => {
                let key = match op {
                    "take_hidden_relic" => self.hidden_relic.clone(),
                    "take_revealed_relic" => self.revealed_relic.clone(),
                    _ => match &self.payment {
                        Some(EventPayment::Relic(k)) => Some(k.clone()),
                        _ => return Err(format!("{op} requires a relic payment")),
                    },
                };
                if let Some(key) = key {
                    let price = items
                        .relics
                        .get(&key)
                        .ok_or_else(|| format!("unknown owned relic: {key}"))?
                        .relic
                        .price
                        .clone();
                    items.pay_relic(&key)?;
                    if op == "trade_relic" {
                        let price_q =
                            price.ok_or_else(|| format!("traded relic {key} has no price"))?;
                        let eff = Effect {
                            op: "gain_gold".to_owned(),
                            target: EffectTarget::Target(Target::Id(items.owner.clone())),
                            amount: price_q,
                            source: None,
                        };
                        items.resolve_effects(vec![RunQueueItem::Effect(eff)])?;
                    }
                }
                Ok((self, items, rng))
            }
            other => Err(format!("unsupported run event rule op: {other}")),
        }
    }
}

fn remove_and_upgrade(option: &RunEventOption) -> bool {
    option.effects.iter().any(|r| r.op == "remove_cards")
        && option.effects.iter().any(|r| r.op == "upgrade_cards")
}

fn can_upgrade_after(items: &RunItems, excluded: &str) -> Result<bool, String> {
    for copy in &items.deck {
        if copy != excluded
            && items
                .catalog
                .card_in_state(&items.state, copy)?
                .upgrade
                .is_some()
        {
            return Ok(true);
        }
    }
    Ok(false)
}

fn resolve_event_relic(key: &str, catalog: Option<&BoardGameCatalog>) -> Result<Relic, String> {
    if let Some(cat) = catalog {
        if let Some(relic) = cat.relic(key) {
            return Ok(relic.clone());
        }
    }
    if key == "BGSecretPortalRelic" {
        return Ok(secret_portal_relic());
    }
    Err(format!("unknown event relic key: {key}"))
}

/// Canonical `BGSecretPortalRelic` definition matching `Spire.Content.BoardGame.Relics.SecretPortal`.
pub fn secret_portal_relic() -> Relic {
    Relic {
        struct_tag: StructTag::default(),
        key: "BGSecretPortalRelic".to_owned(),
        abilities: Power {
            struct_tag: StructTag::default(),
            key: "BGSecretPortalRelic".to_owned(),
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
        orb_board: None,
        stored_resource: None,
        price: None,
        charges: None,
        consume_on: Some("equip".to_owned()),
        payment: false,
        run_hooks: vec![crate::ast::RunItemHook {
            struct_tag: StructTag::default(),
            event: "equip".to_owned(),
            effects: vec![Rule::RunItemEffect(RunItemEffect::new(
                "jump_rooms",
                Some(Quantity::literal("count", 1)),
                None,
                0,
            ))],
        }],
        inventory_marker: false,
    }
}

fn literal_q(unit: &str, value: i64) -> Value {
    json!({
        "op": "literal",
        "unit": unit,
        "value": value,
    })
}

fn quantity_mechanics(q: &Quantity) -> Value {
    match &q.expression {
        QuantityExpr::Literal(v) => literal_q(&q.unit, *v),
        _ => {
            let mut val = serde_json::to_value(q).unwrap_or(Value::Null);
            if let Value::Object(ref mut m) = val {
                m.remove("$struct");
            }
            val
        }
    }
}

fn encounter_reward_mechanics(reward: &EncounterReward) -> Value {
    let mut map = Map::new();
    map.insert("gold".to_owned(), literal_q("gold", reward.gold));
    map.insert("potion".to_owned(), json!(reward.potion));
    map.insert("relic".to_owned(), json!(reward.relic));
    map.insert("upgrade".to_owned(), json!(reward.upgrade));
    if reward.card_reward {
        map.insert("card_reward".to_owned(), json!(true));
    }
    Value::Object(map)
}

fn observe_rule(rule: &RunEventRule) -> Value {
    json!({
        "op": rule.op,
        "amount": quantity_mechanics(&rule.amount),
        "card_tag": rule.card_tag,
        "card_rarity": rule.card_rarity,
        "die_success": rule.die_success,
        "relic": rule.relic,
        "character": rule.character,
        "rarities": rule.rarities,
    })
}

fn observe_option(option: &RunEventOption) -> Value {
    let encounter_kind = match &option.encounter {
        None => Value::Null,
        Some(OptionEncounter::Explicit(_)) => json!("boss"),
        Some(OptionEncounter::Kind(k)) => json!(k),
    };
    let die_faces: Vec<Value> = option
        .die_faces
        .iter()
        .map(|f| literal_q("die_face", *f))
        .collect();

    json!({
        "key": option.key,
        "stage": option.stage,
        "next_stage": option.next_stage,
        "effects": option.effects.iter().map(observe_rule).collect::<Vec<_>>(),
        "min_gold": literal_q("gold", option.min_gold),
        "requirements": {
            "cards": literal_q("count", option.min_cards),
            "upgrades": literal_q("count", option.min_upgrades),
            "transforms": literal_q("count", option.min_transforms),
            "relics": literal_q("count", option.min_relics),
            "potions": literal_q("count", option.min_potions),
            "die_faces": die_faces,
            "die_success": option.die_success,
            "revealed_card_slot": option.revealed_card_slot,
            "no_removable_revealed": option.no_removable_revealed,
        },
        "encounter": option.encounter.is_some(),
        "encounter_kind": encounter_kind,
        "encounter_room": option.encounter_room,
        "combat_reward": option.combat_reward.as_ref().map(encounter_reward_mechanics),
        "opens_shop": option.opens_shop,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{BoardGameCatalog, Catalog};
    use crate::run_decks::DeckItem;
    use crate::run_items::{RelicSource, RunItemAction, RunItemPending, RunItemsOptions};
    use crate::state::State;
    use crate::types::{Actor, ActorRole, PotionInventory};
    use std::collections::{BTreeMap, BTreeSet};

    fn bg() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    fn make_items(
        catalog_bg: &BoardGameCatalog,
        keys: &[&str],
        decks: BTreeMap<String, Vec<DeckItem>>,
        bottled: Vec<String>,
    ) -> RunItems {
        let mut defs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut copies = BTreeMap::new();
        let mut deck = Vec::new();
        for (idx, key) in keys.iter().enumerate() {
            let card = catalog_bg.card(key).unwrap().clone();
            if seen.insert(card.key.clone()) {
                defs.push(card);
            }
            let copy = format!("c{}", idx + 1);
            copies.insert(copy.clone(), (*key).to_owned());
            deck.push(copy);
        }
        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 12, 12).unwrap();
        p.gold = 8;
        actors.insert("p".to_owned(), p);
        let state = State::new(actors, 0).unwrap();
        RunItems::new(
            state,
            "p",
            Catalog::new(defs, copies).unwrap(),
            deck,
            RunItemsOptions {
                decks,
                bottled,
                room_targets: vec!["r1_1".to_owned(), "boss".to_owned()],
                ..RunItemsOptions::default()
            },
        )
        .unwrap()
    }

    #[test]
    fn secret_portal_relic_matches_board_game_catalog() {
        let catalog_bg = bg();
        assert_eq!(
            secret_portal_relic(),
            catalog_bg.relic("BGSecretPortalRelic").unwrap().clone()
        );
    }

    #[test]
    fn bonfire_elementals_card_payment_applies_rarity_conditional_rules() {
        let catalog_bg = bg();
        let mut items = make_items(
            &catalog_bg,
            &["BGStrike_R", "BGFeed", "BGInjury"],
            BTreeMap::new(),
            Vec::new(),
        );
        items.state.actor_mut("p").unwrap().hp = 4;
        let def = catalog_bg.events["BGBonfire Elementals"].clone();
        let (event, rng) = RunEventState::reveal(def, &items, Rng::new(1), None).unwrap();

        let acts = event.actions(&items, None).unwrap();
        assert_eq!(acts.len(), 3);

        // Paying rare card ("c2") heals full (to 12) and removes c2.
        let chosen = event
            .clone()
            .choose("offer_card", Some(EventPayment::Card("c2".to_owned())))
            .unwrap();
        let EventAdvance::Done {
            items: rare_items, ..
        } = chosen.advance(items.clone(), rng).unwrap()
        else {
            panic!("expected Done");
        };
        assert_eq!(rare_items.state.actor("p").unwrap().hp, 12);
        assert_eq!(rare_items.deck, vec!["c1".to_owned(), "c3".to_owned()]);

        // Paying curse ("c3") removes c3 and loses 1 HP (4 -> 3).
        let chosen_curse = event
            .choose("offer_card", Some(EventPayment::Card("c3".to_owned())))
            .unwrap();
        let EventAdvance::Done {
            items: curse_items, ..
        } = chosen_curse.advance(items, rng).unwrap()
        else {
            panic!("expected Done");
        };
        assert_eq!(curse_items.state.actor("p").unwrap().hp, 3);
        assert_eq!(curse_items.deck, vec!["c1".to_owned(), "c2".to_owned()]);
    }

    #[test]
    fn falling_reveals_cards_and_respects_bottled_slot_eligibility() {
        let catalog_bg = bg();
        let items = make_items(
            &catalog_bg,
            &["BGStrike_R", "BGFeed", "BGInjury"],
            BTreeMap::new(),
            vec!["c2".to_owned()],
        );
        let def = catalog_bg.events["BGFalling"].clone();
        let (event, _) = RunEventState::reveal(def, &items, Rng::new(7), None).unwrap();
        assert_eq!(event.revealed_cards.len(), 3);
        let bottled_slot = event.revealed_cards.iter().position(|c| c == "c2").unwrap();
        let slot_keys = ["lose_first", "lose_second", "lose_third"];
        let acts = event.actions(&items, None).unwrap();
        assert!(!acts.iter().any(|a| a.key == slot_keys[bottled_slot]));
        assert_eq!(acts.len(), 2);
    }

    #[test]
    fn wheel_of_change_uses_items_state_rng_and_stage_transitions() {
        let catalog_bg = bg();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();
        let parasite = catalog_bg.card("BGParasite").unwrap().clone();
        let mut decks = BTreeMap::new();
        decks.insert("relic".to_owned(), vec![DeckItem::Relic(pillow)]);
        decks.insert("curse".to_owned(), vec![DeckItem::Card(parasite)]);

        let mut items = make_items(&catalog_bg, &["BGStrike_R", "BGFeed"], decks, Vec::new());
        items.state.rng = Rng::new(11);
        let def = catalog_bg.events["BGWheel of Change"].clone();
        let (event, rng) = RunEventState::reveal(def, &items, Rng::new(0), None).unwrap();

        let event = event.choose("spin", None).unwrap();
        let EventAdvance::Waiting { event, items, rng } = event.advance(items, rng).unwrap() else {
            panic!("expected Waiting on EventDie");
        };
        assert_eq!(rng.state(), 0); // Event RNG untouched by roll_event_die!
        assert_ne!(items.state.rng.state(), 11); // items.state.rng advanced!
        assert!(matches!(items.pending, Some(RunItemPending::EventDie)));

        let items = items.step(&RunItemAction::LockEventDie).unwrap();
        let EventAdvance::Waiting { event, items, rng } = event.advance(items, rng).unwrap() else {
            panic!("expected Waiting on result stage");
        };
        assert_eq!(event.stage.as_deref(), Some("result"));
        let face = items.state.die.face.unwrap();
        let acts = event.actions(&items, None).unwrap();
        assert_eq!(acts.len(), 1);
        assert_eq!(acts[0].key, format!("take_{face}"));
        let _ = (items, rng);
    }

    #[test]
    fn nloth_hidden_relic_face_trader_and_colosseum_encounter_filtering() {
        let catalog_bg = bg();
        let anchor = catalog_bg.relic("BGAnchor").unwrap().clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();
        let rare = catalog_bg.card("BGFeed").unwrap().clone();
        let mut decks = BTreeMap::new();
        decks.insert("rare".to_owned(), vec![DeckItem::Card(rare)]);

        let mut items = make_items(&catalog_bg, &["BGStrike_R"], decks, Vec::new());
        items
            .equip(anchor.clone(), Some(RelicSource::Relic))
            .unwrap();
        items
            .equip(pillow.clone(), Some(RelicSource::Relic))
            .unwrap();

        let nloth_def = catalog_bg.events["BGNloth"].clone();
        let (event, rng) = RunEventState::reveal(nloth_def, &items, Rng::new(5), None).unwrap();
        assert!(event.hidden_relic.is_some());
        let hidden = event.hidden_relic.clone().unwrap();
        let obs = event.observe(&items, None).unwrap();
        assert_eq!(obs["revealed_relic"], Value::Null);

        let items_for_col = make_items(&catalog_bg, &["BGStrike_R"], BTreeMap::new(), Vec::new());

        let event = event.choose("give_relic", None).unwrap();
        let EventAdvance::Waiting {
            event: _,
            items,
            rng: _,
        } = event.advance(items, rng).unwrap()
        else {
            panic!("expected Waiting on rare_offer");
        };
        assert!(!items.relics.contains_key(&hidden));

        // Colosseum filters out elite when only Combat is available
        let col_def = catalog_bg.events["BGColosseum"].clone();
        let (mut col, col_rng) =
            RunEventState::reveal(col_def, &items_for_col, Rng::new(1), None).unwrap();
        col.available_encounters = vec![EncounterCategoryShort::Combat];
        let col = col.choose("continue", None).unwrap();
        let EventAdvance::Waiting {
            event: col,
            items: col_items,
            ..
        } = col.advance(items_for_col, col_rng).unwrap()
        else {
            panic!("expected Waiting on fight stage");
        };
        let col_acts = col.actions(&col_items, None).unwrap();
        assert_eq!(
            col_acts,
            vec![EventAction {
                key: "warm_up".to_owned(),
                payment: None
            }]
        );
    }

    #[test]
    fn neow_observe_includes_unpayable_options_and_secret_portal_equips() {
        let catalog_bg = bg();
        // Find a Neow blessing with a min_gold: 3 option ('G' cost)
        let key_with_gold = catalog_bg
            .neow
            .pool_colorless
            .iter()
            .find(|k| k.contains('G'))
            .unwrap();
        let neow_def = catalog_bg.neow.definitions[key_with_gold].clone();
        let mut items = make_items(&catalog_bg, &["BGStrike_R"], BTreeMap::new(), Vec::new());
        items.state.actor_mut("p").unwrap().gold = 0;

        let (neow, _) = RunEventState::reveal(neow_def, &items, Rng::new(3), None).unwrap();
        // actions() filters out unpayable min_gold: 3 option, while observe() shows all 3!
        let acts = neow.actions(&items, Some(Character::Ironclad)).unwrap();
        assert_eq!(acts.len(), 2);
        let obs = neow.observe(&items, Some(Character::Ironclad)).unwrap();
        assert_eq!(obs["options"].as_array().unwrap().len(), 3);

        // SecretPortal equips BGSecretPortalRelic and sets pending Rooms
        let portal_def = catalog_bg.events["BGSecretPortal"].clone();
        let (portal, rng) = RunEventState::reveal(portal_def, &items, Rng::new(1), None).unwrap();
        let portal = portal.choose("take_portal", None).unwrap();
        let EventAdvance::Waiting { mut items, .. } = portal.advance(items, rng).unwrap() else {
            panic!("expected Waiting on Rooms jump");
        };
        assert!(matches!(items.pending, Some(RunItemPending::Rooms { .. })));

        // MindBloom war option has list encounter -> observe reports encounter_kind == "boss"
        let mind_def = catalog_bg.events["BGMindBloom"].clone();
        let (mind, _) = RunEventState::reveal(mind_def, &items, Rng::new(1), None).unwrap();
        let mind_obs = mind.observe(&items, None).unwrap();
        let war = mind_obs["options"]
            .as_array()
            .unwrap()
            .iter()
            .find(|o| o["key"] == "war")
            .unwrap();
        assert_eq!(war["encounter"], json!(true));
        assert_eq!(war["encounter_kind"], json!("boss"));
        assert_eq!(war["combat_reward"]["card_reward"], json!(true));

        // Check potion payment priority & remove_and_upgrade eligibility
        let brew = catalog_bg.potion("BGGamblersBrew").unwrap().clone();
        items.state = PotionInventoryOps::put(
            items.state,
            "p",
            PotionInventory::new(vec![brew], 3).unwrap(),
        )
        .unwrap();
        let mut opt = RunEventOption {
            struct_tag: StructTag::default(),
            key: "rnu".to_owned(),
            effects: vec![
                RunEventRule {
                    struct_tag: StructTag::default(),
                    op: "remove_cards".to_owned(),
                    amount: Quantity::literal("count", 1),
                    card_tag: None,
                    card_rarity: None,
                    die_success: None,
                    relic: None,
                    character: None,
                    rarities: Vec::new(),
                },
                RunEventRule {
                    struct_tag: StructTag::default(),
                    op: "upgrade_cards".to_owned(),
                    amount: Quantity::literal("count", 1),
                    card_tag: None,
                    card_rarity: None,
                    die_success: None,
                    relic: None,
                    character: None,
                    rarities: Vec::new(),
                },
            ],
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
            die_faces: Vec::new(),
            no_removable_revealed: false,
            encounter_room: false,
            opens_shop: false,
        };
        let mut fake = RunEventState::script("test", Vec::new());
        fake.option = None;
        fake.definition.options = vec![opt.clone()];
        // With only 1 upgradeable card ("c1"), remove_and_upgrade cannot leave an upgradeable card!
        assert!(fake.actions(&items, None).unwrap().is_empty());
        // With 2 cards where c2 is upgradeable (not c1), removing c1 leaves c2 upgradeable.
        opt.stage = "intro".to_owned();
        let items2 = make_items(
            &catalog_bg,
            &["BGInjury", "BGStrike_R"],
            BTreeMap::new(),
            Vec::new(),
        );
        assert_eq!(
            fake.actions(&items2, None).unwrap(),
            vec![EventAction {
                key: "rnu".to_owned(),
                payment: Some(EventPayment::Card("c1".to_owned())),
            }]
        );
    }

    #[test]
    fn all_41_board_game_events_can_reveal_and_offer_legal_actions() {
        let catalog_bg = bg();
        assert_eq!(catalog_bg.events.len(), 41);

        let anger = catalog_bg.card("BGAnger").unwrap().clone();
        let feed = catalog_bg.card("BGFeed").unwrap().clone();
        let injury = catalog_bg.card("BGInjury").unwrap().clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();
        let anchor = catalog_bg.relic("BGAnchor").unwrap().clone();
        let potion = catalog_bg.potion("BGBloodPotion").unwrap().clone();

        let mut decks = BTreeMap::new();
        decks.insert("normal".to_owned(), vec![DeckItem::Card(anger); 6]);
        decks.insert("rare".to_owned(), vec![DeckItem::Card(feed); 3]);
        decks.insert("curse".to_owned(), vec![DeckItem::Card(injury); 2]);
        decks.insert(
            "relic".to_owned(),
            vec![DeckItem::Relic(pillow), DeckItem::Relic(anchor.clone())],
        );

        let mut items = make_items(
            &catalog_bg,
            &["BGStrike_R", "BGFeed", "BGInjury"],
            decks,
            Vec::new(),
        );
        items.equip(anchor, Some(RelicSource::Relic)).unwrap();
        items.state = PotionInventoryOps::put(
            items.state,
            "p",
            PotionInventory::new(vec![potion], 3).unwrap(),
        )
        .unwrap();

        for (key, def) in &catalog_bg.events {
            let (event, rng) = RunEventState::reveal(def.clone(), &items, Rng::new(7), None)
                .unwrap_or_else(|e| panic!("reveal failed for {key}: {e}"));
            let acts = event
                .actions(&items, Some(Character::Ironclad))
                .unwrap_or_else(|e| panic!("actions failed for {key}: {e}"));
            assert!(!acts.is_empty(), "no legal actions for event {key}");
            let obs = event.observe(&items, Some(Character::Ironclad)).unwrap();
            assert_eq!(obs["key"], json!(key));

            // Step first action through advance_with_catalog to verify no runtime errors
            let first = &acts[0];
            let chosen = event.choose(&first.key, first.payment.clone()).unwrap();
            let _ = chosen
                .advance_with_catalog(items.clone(), rng, Some(&catalog_bg))
                .unwrap_or_else(|e| panic!("advance failed for {key}/{}: {e}", first.key));
        }
    }
}
