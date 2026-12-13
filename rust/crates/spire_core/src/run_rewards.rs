//! Room rewards that can be independently revealed, inspected, claimed, or skipped
//! before choices are finalized (`Spire.RunRewards`).

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

use crate::ast::{Effect, EffectTarget, Quantity, RunItemEffect, Target};
use crate::catalog::Potion;
use crate::powers::PowerOps;
use crate::run_items::{
    observe_offer, EncounterRewardKind, RunItemAction, RunItemDeckKind, RunItemPending, RunItems,
    RunOfferCardOp, RunOfferItem, RunQueueItem,
};
use crate::run_map::{ActRegion, RoomKind};
use crate::subsystems::PotionInventoryOps;

/// Reward slot category (`@run_rewards` in `Spire.Codec`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RewardKind {
    Boss,
    Gold,
    Normal,
    Potion,
    Rare,
    Relic,
    Upgrade,
    UpgradedNormal,
}

impl RewardKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Boss => "boss",
            Self::Gold => "gold",
            Self::Normal => "normal",
            Self::Potion => "potion",
            Self::Rare => "rare",
            Self::Relic => "relic",
            Self::Upgrade => "upgrade",
            Self::UpgradedNormal => "upgraded_normal",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "boss" => Ok(Self::Boss),
            "gold" => Ok(Self::Gold),
            "normal" => Ok(Self::Normal),
            "potion" => Ok(Self::Potion),
            "rare" => Ok(Self::Rare),
            "relic" => Ok(Self::Relic),
            "upgrade" => Ok(Self::Upgrade),
            "upgraded_normal" => Ok(Self::UpgradedNormal),
            other => Err(format!("unknown reward kind: {other}")),
        }
    }

    pub const fn from_encounter_item(kind: EncounterRewardKind) -> Self {
        match kind {
            EncounterRewardKind::Potion => Self::Potion,
            EncounterRewardKind::Relic => Self::Relic,
            EncounterRewardKind::Upgrade => Self::Upgrade,
            EncounterRewardKind::Normal => Self::Normal,
        }
    }
}

/// Revealed payload held in `RunRewards.revealed`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum RevealedReward {
    Potion(Potion),
    Offer(RunItemPending),
}

/// Payload passed when claiming a revealed reward (`:take` for potions, or a `RunItemAction`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum RewardClaim {
    Take,
    Item(RunItemAction),
}

/// Action emitted by `RunRewards::legal_actions` and consumed by `RunRewards::step` / `Run::step`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum RewardAction {
    RevealReward(RewardKind),
    SkipReward(RewardKind),
    ClaimGoldReward,
    ClaimReward(RewardKind, RewardClaim),
    DiscardForReward(usize),
    ClaimBonusPotion(usize),
    SkipBonusPotion(usize),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PotionStatus {
    Blocked,
    Available,
    Full,
}

/// Pending, revealed, and bonus potion room rewards (`Spire.RunRewards`).
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct RunRewards {
    pub hidden: BTreeMap<RewardKind, usize>,
    pub revealed: BTreeMap<RewardKind, RevealedReward>,
    pub bonus_potions: Vec<Potion>,
}

impl RunRewards {
    /// Constructs a `RunRewards` with unrevealed hidden slots (`RunRewards.new/1`).
    pub fn new(rewards: Vec<(RewardKind, usize)>) -> Self {
        let mut hidden = BTreeMap::new();
        for (kind, amount) in rewards {
            hidden.insert(kind, amount);
        }
        Self {
            hidden,
            revealed: BTreeMap::new(),
            bonus_potions: Vec::new(),
        }
    }

    /// Consumes encounter gold, printed items, and combat potion offers from `items`
    /// and constructs room rewards (`RunRewards.encounter/3`).
    #[inline(never)]
    pub fn encounter(
        items: RunItems,
        room: RoomKind,
        region: ActRegion,
    ) -> Result<(RunItems, Self), String> {
        let mut rewards = Vec::new();
        if items.encounter_gold > 0 {
            let gold = usize::try_from(items.encounter_gold)
                .map_err(|_| "negative encounter gold".to_owned())?;
            rewards.push((RewardKind::Gold, gold));
        }
        for &kind in &items.encounter_items {
            rewards.push((RewardKind::from_encounter_item(kind), 1));
        }
        match (room, region) {
            (RoomKind::Boss, ActRegion::Exordium | ActRegion::City) => {
                rewards.push((RewardKind::Boss, 1));
                rewards.push((RewardKind::Rare, 3));
            }
            (RoomKind::Combat | RoomKind::Elite, _) => {
                if room == RoomKind::Elite && region != ActRegion::Exordium {
                    rewards.push((RewardKind::UpgradedNormal, 1));
                } else {
                    rewards.push((RewardKind::Normal, 1));
                }
            }
            _ => {}
        }

        let (items, bonus) = take_encounter(items);
        let mut out = Self::new(rewards);
        out.bonus_potions = bonus;
        Ok((items, out))
    }

    /// Discards uncollected bonus/combat potion offers back to the potion deck (`RunRewards.discard_encounter/2`).
    #[inline(never)]
    pub fn discard_encounter(items: RunItems, bonus_potions: Vec<Potion>) -> RunItems {
        let (mut items, potions) = take_encounter(items);
        let mut state = items.state;
        for potion in bonus_potions.into_iter().chain(potions) {
            state = PotionInventoryOps::return_to_deck(state, potion);
        }
        items.state = state;
        items
    }

    pub fn empty(&self) -> bool {
        self.hidden.is_empty() && self.revealed.is_empty() && self.bonus_potions.is_empty()
    }

    pub fn available(&self, kind: RewardKind) -> bool {
        self.hidden.contains_key(&kind) || self.revealed.contains_key(&kind)
    }

    /// Recomputes live upgrade candidates when an `:upgrade` reward is revealed (`RunRewards.upgrade_candidates/2`).
    pub fn upgrade_candidates(&self, items: &RunItems) -> Result<Vec<String>, String> {
        let Some(RevealedReward::Offer(offer)) = self.revealed.get(&RewardKind::Upgrade) else {
            return Ok(Vec::new());
        };
        match available_offer(offer.clone(), Some(items))? {
            RunItemPending::Cards {
                op: RunOfferCardOp::UpgradeCards,
                candidates,
                ..
            } => Ok(candidates),
            _ => Ok(Vec::new()),
        }
    }

    /// All legal reward actions in canonical Elixir order (`RunRewards.legal_actions/2`).
    #[inline(never)]
    pub fn legal_actions(&self, items: &RunItems) -> Result<Vec<RewardAction>, String> {
        let mut unseen = Vec::new();
        let mut hidden_keys: Vec<RewardKind> = self.hidden.keys().copied().collect();
        hidden_keys.sort_by_key(|k| k.as_str());
        for kind in hidden_keys {
            if kind == RewardKind::Gold {
                unseen.push(RewardAction::ClaimGoldReward);
                unseen.push(RewardAction::SkipReward(RewardKind::Gold));
            } else {
                unseen.push(RewardAction::RevealReward(kind));
                unseen.push(RewardAction::SkipReward(kind));
            }
        }

        let mut in_hand = Vec::new();
        let mut revealed_keys: Vec<RewardKind> = self.revealed.keys().copied().collect();
        revealed_keys.sort_by_key(|k| k.as_str());
        for kind in revealed_keys {
            let reward = &self.revealed[&kind];
            revealed_actions(kind, reward, items, &mut in_hand)?;
        }

        let mut bonus = Vec::new();
        bonus_potion_actions(&self.bonus_potions, items, &mut bonus);

        let mut combined = Vec::with_capacity(unseen.len() + in_hand.len() + bonus.len());
        for action in unseen.into_iter().chain(in_hand).chain(bonus) {
            if !combined.contains(&action) {
                combined.push(action);
            }
        }
        Ok(combined)
    }

    /// Executes one reward action (`RunRewards.step/3`).
    #[inline(never)]
    pub fn step(
        mut self,
        mut items: RunItems,
        action: &RewardAction,
    ) -> Result<(Self, RunItems), String> {
        match action {
            RewardAction::RevealReward(kind) => {
                let Some(amount) = self.hidden.remove(kind) else {
                    return Err(format!("reward {} is not hidden", kind.as_str()));
                };
                let (next_items, revealed) = reveal(items, *kind, amount)?;
                items = next_items;
                if let Some(offer) = revealed {
                    self.revealed.insert(*kind, offer);
                }
                Ok((self, items))
            }
            RewardAction::ClaimGoldReward => {
                let Some(amount) = self.hidden.remove(&RewardKind::Gold) else {
                    return Err("gold reward is not available".to_owned());
                };
                let eff = Effect {
                    op: "gain_gold".to_owned(),
                    target: EffectTarget::Target(Target::Id(items.owner.clone())),
                    amount: Quantity::literal("gold", amount as i64),
                    source: None,
                };
                items.resolve_effects(vec![RunQueueItem::Effect(eff)])?;
                Ok((self, items))
            }
            RewardAction::ClaimReward(kind, claim) => self.settle(items, *kind, claim),
            RewardAction::SkipReward(kind) => {
                if self.revealed.contains_key(kind) {
                    self.settle(
                        items,
                        *kind,
                        &RewardClaim::Item(RunItemAction::SkipRunReward),
                    )
                } else if self.hidden.remove(kind).is_some() {
                    Ok((self, items))
                } else {
                    Err(format!("reward {} is not available", kind.as_str()))
                }
            }
            RewardAction::ClaimBonusPotion(index) | RewardAction::SkipBonusPotion(index) => {
                if *index >= self.bonus_potions.len() {
                    return Err("bonus potion index out of bounds".to_owned());
                }
                let potion = self.bonus_potions.remove(*index);
                let claim = matches!(action, RewardAction::ClaimBonusPotion(_));
                items = settle_potion(items, potion, claim)?;
                Ok((self, items))
            }
            RewardAction::DiscardForReward(_) => {
                Err("discard_for_reward must be resolved via PotionInventory".to_owned())
            }
        }
    }

    #[inline(never)]
    fn settle(
        mut self,
        mut items: RunItems,
        kind: RewardKind,
        claim: &RewardClaim,
    ) -> Result<(Self, RunItems), String> {
        let Some(reward) = self.revealed.remove(&kind) else {
            return Err(format!("reward {} is not revealed", kind.as_str()));
        };
        match (kind, reward) {
            (RewardKind::Potion, RevealedReward::Potion(potion)) => {
                let take = match claim {
                    RewardClaim::Take => true,
                    RewardClaim::Item(RunItemAction::SkipRunReward) => false,
                    _ => return Err("invalid claim action for potion reward".to_owned()),
                };
                items = settle_potion(items, potion, take)?;
                Ok((self, items))
            }
            (_, RevealedReward::Offer(offer)) => {
                let offer = available_offer(offer, Some(&items))?;
                let item_action = match claim {
                    RewardClaim::Item(a) => a.clone(),
                    RewardClaim::Take => {
                        return Err("take claim is only valid for potion rewards".to_owned());
                    }
                };
                let item_action =
                    if kind == RewardKind::Upgrade && item_action == RunItemAction::SkipRunReward {
                        RunItemAction::ChooseRunCards(Vec::new())
                    } else {
                        item_action
                    };
                items.pending = Some(offer);
                items = items.step(&item_action)?;
                Ok((self, items))
            }
            _ => Err("mismatched revealed reward payload".to_owned()),
        }
    }

    /// Public reward projection matching `Spire.RunRewards.observe/2`.
    #[inline(never)]
    pub fn observe(&self, items: Option<&RunItems>) -> Result<Value, String> {
        let mut unrevealed: Vec<&str> = self.hidden.keys().map(|k| k.as_str()).collect();
        unrevealed.sort_unstable();

        let bonus_potions: Vec<Value> = self.bonus_potions.iter().map(potion_value).collect();
        let gold_amount = self.hidden.get(&RewardKind::Gold).copied().unwrap_or(0);
        let gold = json!({
            "op": "literal",
            "unit": "gold",
            "value": gold_amount,
        });

        let mut revealed = Map::new();
        for (kind, entry) in &self.revealed {
            let val = match (kind, entry) {
                (RewardKind::Potion, RevealedReward::Potion(p)) => potion_value(p),
                (_, RevealedReward::Offer(offer)) => {
                    let avail = available_offer(offer.clone(), items)?;
                    observe_offer(Some(&avail), items)
                }
                (_, RevealedReward::Potion(p)) => potion_value(p),
            };
            revealed.insert(kind.as_str().to_owned(), val);
        }

        Ok(json!({
            "unrevealed": unrevealed,
            "bonus_potions": bonus_potions,
            "gold": gold,
            "revealed": revealed,
        }))
    }
}

fn take_encounter(mut items: RunItems) -> (RunItems, Vec<Potion>) {
    let bonus = items
        .state
        .potion_offers
        .remove(&items.owner)
        .unwrap_or_default();
    items.encounter_gold = 0;
    items.encounter_items.clear();
    (items, bonus)
}

fn reveal(
    mut items: RunItems,
    kind: RewardKind,
    amount: usize,
) -> Result<(RunItems, Option<RevealedReward>), String> {
    match kind {
        RewardKind::Potion => {
            let (potion, next_state) = PotionInventoryOps::reveal_for_purchase(items.state);
            items.state = next_state;
            Ok((items, potion.map(RevealedReward::Potion)))
        }
        RewardKind::Normal | RewardKind::UpgradedNormal => {
            items.open_card_packs(amount)?;
            let offer = items.pending.take().map(|mut p| {
                if kind == RewardKind::UpgradedNormal {
                    if let RunItemPending::Pack {
                        ref mut upgraded, ..
                    } = p
                    {
                        *upgraded = true;
                    }
                }
                RevealedReward::Offer(p)
            });
            Ok((items, offer))
        }
        RewardKind::Rare => {
            items.open_card_offer(RunItemDeckKind::Rare, amount, None)?;
            let offer = items.pending.take().map(RevealedReward::Offer);
            Ok((items, offer))
        }
        RewardKind::Relic | RewardKind::Boss | RewardKind::Upgrade => {
            let op = match kind {
                RewardKind::Relic => "relic_offer",
                RewardKind::Boss => "boss_offer",
                RewardKind::Upgrade => "upgrade_cards",
                _ => unreachable!(),
            };
            items.resolve_effects(vec![RunQueueItem::RunItemEffect(RunItemEffect::new(
                op,
                Some(Quantity::literal("count", amount as i64)),
                None,
                0,
            ))])?;
            let offer = items.pending.take().map(RevealedReward::Offer);
            Ok((items, offer))
        }
        RewardKind::Gold => Err("gold reward cannot be revealed".to_owned()),
    }
}

fn revealed_actions(
    kind: RewardKind,
    reward: &RevealedReward,
    items: &RunItems,
    out: &mut Vec<RewardAction>,
) -> Result<(), String> {
    match (kind, reward) {
        (RewardKind::Potion, RevealedReward::Potion(_)) => {
            let status = potion_status(items);
            if status == PotionStatus::Available {
                out.push(RewardAction::ClaimReward(
                    RewardKind::Potion,
                    RewardClaim::Take,
                ));
            }
            potion_discards(items, status, out);
            out.push(RewardAction::SkipReward(RewardKind::Potion));
            Ok(())
        }
        (_, RevealedReward::Offer(offer)) => {
            let avail = available_offer(offer.clone(), Some(items))?;
            let item_actions = offer_legal_actions(&avail, items)?;
            for act in item_actions {
                match act {
                    RunItemAction::SkipRunReward => out.push(RewardAction::SkipReward(kind)),
                    RunItemAction::ChooseRunCards(cs) if cs.is_empty() => {
                        out.push(RewardAction::SkipReward(kind))
                    }
                    other => out.push(RewardAction::ClaimReward(kind, RewardClaim::Item(other))),
                }
            }
            Ok(())
        }
        _ => Err("mismatched revealed reward payload".to_owned()),
    }
}

fn offer_legal_actions(
    offer: &RunItemPending,
    items: &RunItems,
) -> Result<Vec<RunItemAction>, String> {
    match offer {
        RunItemPending::Cards {
            candidates,
            minimum,
            maximum,
            ..
        } => {
            let mut out = Vec::new();
            for k in *minimum..=*maximum {
                for combo in selections(candidates, k) {
                    out.push(RunItemAction::ChooseRunCards(combo));
                }
            }
            Ok(out)
        }
        RunItemPending::Pack { cards, minimum, .. } => {
            let mut out = Vec::new();
            for (index, item) in cards.iter().enumerate() {
                let claimable = match item {
                    RunOfferItem::Card(_) => true,
                    RunOfferItem::Relic(r) => items.reward_claimable(r),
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
        other => {
            let mut tmp = items.clone();
            tmp.pending = Some(other.clone());
            tmp.legal_actions()
        }
    }
}

fn bonus_potion_actions(potions: &[Potion], items: &RunItems, out: &mut Vec<RewardAction>) {
    if potions.is_empty() {
        return;
    }
    let status = potion_status(items);
    if status == PotionStatus::Available {
        for index in 0..potions.len() {
            out.push(RewardAction::ClaimBonusPotion(index));
        }
    }
    potion_discards(items, status, out);
    for index in 0..potions.len() {
        out.push(RewardAction::SkipBonusPotion(index));
    }
}

fn potion_status(items: &RunItems) -> PotionStatus {
    let inv = PotionInventoryOps::get(&items.state, &items.owner);
    if PowerOps::blocks_gain(&items.state, &items.owner, "potions") {
        PotionStatus::Blocked
    } else if inv.items.len() < inv.limit {
        PotionStatus::Available
    } else {
        PotionStatus::Full
    }
}

fn potion_discards(items: &RunItems, status: PotionStatus, out: &mut Vec<RewardAction>) {
    if status == PotionStatus::Full {
        let inv = PotionInventoryOps::get(&items.state, &items.owner);
        for index in 0..inv.items.len() {
            out.push(RewardAction::DiscardForReward(index));
        }
    }
}

fn available_offer(
    offer: RunItemPending,
    items: Option<&RunItems>,
) -> Result<RunItemPending, String> {
    match (offer, items) {
        (
            RunItemPending::Cards {
                op: RunOfferCardOp::UpgradeCards,
                maximum,
                minimum,
                ..
            },
            Some(items),
        ) => {
            let mut candidates = Vec::new();
            for copy in &items.deck {
                if items
                    .catalog
                    .card_in_state(&items.state, copy)?
                    .upgrade
                    .is_some()
                {
                    candidates.push(copy.clone());
                }
            }
            let max = maximum.min(candidates.len());
            let min = minimum.min(max);
            Ok(RunItemPending::Cards {
                op: RunOfferCardOp::UpgradeCards,
                candidates,
                minimum: min,
                maximum: max,
            })
        }
        (other, _) => Ok(other),
    }
}

fn settle_potion(mut items: RunItems, potion: Potion, take: bool) -> Result<RunItems, String> {
    if take {
        let (status, next_state) = PotionInventoryOps::gain(items.state, &items.owner, potion)?;
        if status != "ok" {
            return Err("cannot claim potion reward when full or blocked".to_owned());
        }
        items.state = next_state;
    } else {
        items.state = PotionInventoryOps::return_to_deck(items.state, potion);
    }
    Ok(items)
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

fn potion_value(potion: &Potion) -> Value {
    let mut obj = serde_json::to_value(potion).unwrap_or(Value::Null);
    strip_value_struct_tags(&mut obj);
    obj
}

fn strip_value_struct_tags(val: &mut Value) {
    match val {
        Value::Object(m) => {
            m.remove("$struct");
            for v in m.values_mut() {
                strip_value_struct_tags(v);
            }
        }
        Value::Array(arr) => {
            for item in arr {
                strip_value_struct_tags(item);
            }
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{BoardGameCatalog, Catalog};
    use crate::run_decks::{DealOptions, DeckItem, RunDecks};
    use crate::run_items::{RelicSource, RunItemsOptions};
    use crate::state::State;
    use crate::types::{Actor, ActorRole, PotionInventory};
    use std::collections::BTreeSet;

    fn bg() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    fn base_items(
        catalog_bg: &BoardGameCatalog,
        deck_keys: &[&str],
        decks: BTreeMap<String, Vec<DeckItem>>,
        potions: Vec<Potion>,
    ) -> RunItems {
        let mut defs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut copies = BTreeMap::new();
        let mut deck = Vec::new();
        for (idx, key) in deck_keys.iter().enumerate() {
            let card = catalog_bg.card(key).unwrap().clone();
            if seen.insert(card.key.clone()) {
                defs.push(card);
            }
            let copy = format!("c{}", idx + 1);
            copies.insert(copy.clone(), (*key).to_owned());
            deck.push(copy);
        }
        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 12, 12).unwrap(),
        );
        let state = State::new(actors, 9).unwrap();
        RunItems::new(
            state,
            "p",
            Catalog::new(defs, copies).unwrap(),
            deck,
            RunItemsOptions {
                decks,
                potion_deck: Some(potions),
                ..RunItemsOptions::default()
            },
        )
        .unwrap()
    }

    #[test]
    fn encounter_rewards_for_acts_and_bosses_match_elixir() {
        let catalog_bg = bg();
        let items = base_items(&catalog_bg, &[], BTreeMap::new(), Vec::new());

        // Act I boss: Boss(1) + Rare(3)
        let (items, act1_boss) =
            RunRewards::encounter(items, RoomKind::Boss, ActRegion::Exordium).unwrap();
        assert_eq!(act1_boss.hidden.get(&RewardKind::Boss), Some(&1));
        assert_eq!(act1_boss.hidden.get(&RewardKind::Rare), Some(&3));

        // Act II boss: Boss(1) + Rare(3)
        let (items, act2_boss) =
            RunRewards::encounter(items, RoomKind::Boss, ActRegion::City).unwrap();
        assert_eq!(act2_boss.hidden.get(&RewardKind::Boss), Some(&1));
        assert_eq!(act2_boss.hidden.get(&RewardKind::Rare), Some(&3));

        // Act III boss: neither Boss nor Rare
        let (items, act3_boss) =
            RunRewards::encounter(items, RoomKind::Boss, ActRegion::Beyond).unwrap();
        assert!(act3_boss.empty());

        // Act I elite: Normal(1); Act II/III elites: UpgradedNormal(1)
        let (items, act1_elite) =
            RunRewards::encounter(items, RoomKind::Elite, ActRegion::Exordium).unwrap();
        assert_eq!(act1_elite.hidden.get(&RewardKind::Normal), Some(&1));
        let (items, act2_elite) =
            RunRewards::encounter(items, RoomKind::Elite, ActRegion::City).unwrap();
        assert_eq!(act2_elite.hidden.get(&RewardKind::UpgradedNormal), Some(&1));
        let (_items, act3_elite) =
            RunRewards::encounter(items, RoomKind::Elite, ActRegion::Beyond).unwrap();
        assert_eq!(act3_elite.hidden.get(&RewardKind::UpgradedNormal), Some(&1));
    }

    #[test]
    fn independently_reveal_inspect_claim_and_skip_rewards() {
        let catalog_bg = bg();
        let anger = catalog_bg.card("BGAnger").unwrap().clone();
        let feed = catalog_bg.card("BGFeed").unwrap().clone();
        let potion = RunDecks::potion_deck(&catalog_bg, 9, &[])[0].clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();

        let mut decks = BTreeMap::new();
        decks.insert(
            "normal".to_owned(),
            vec![DeckItem::GoldenTicket, DeckItem::Card(anger.clone())],
        );
        decks.insert("rare".to_owned(), vec![DeckItem::Card(feed.clone())]);
        decks.insert("relic".to_owned(), vec![DeckItem::Relic(pillow.clone())]);

        let mut items = base_items(&catalog_bg, &[], decks, vec![potion.clone()]);
        items.encounter_gold = 2;
        items.encounter_items = vec![EncounterRewardKind::Potion, EncounterRewardKind::Relic];

        let (items, rewards) =
            RunRewards::encounter(items, RoomKind::Elite, ActRegion::Exordium).unwrap();
        assert_eq!(
            rewards.observe(Some(&items)).unwrap()["revealed"],
            json!({})
        );

        let (rewards, items) = rewards
            .step(items, &RewardAction::RevealReward(RewardKind::Normal))
            .unwrap();
        let (rewards, items) = rewards
            .step(items, &RewardAction::RevealReward(RewardKind::Potion))
            .unwrap();
        let (rewards, items) = rewards
            .step(items, &RewardAction::RevealReward(RewardKind::Relic))
            .unwrap();

        let obs = rewards.observe(Some(&items)).unwrap();
        let rev_keys: BTreeSet<&str> = obs["revealed"]
            .as_object()
            .unwrap()
            .keys()
            .map(String::as_str)
            .collect();
        assert_eq!(rev_keys, BTreeSet::from(["normal", "potion", "relic"]));

        let (rewards, items) = rewards.step(items, &RewardAction::ClaimGoldReward).unwrap();
        let (rewards, items) = rewards
            .step(items, &RewardAction::SkipReward(RewardKind::Potion))
            .unwrap();
        let (rewards, items) = rewards
            .step(items, &RewardAction::SkipReward(RewardKind::Relic))
            .unwrap();
        let (rewards, items) = rewards
            .step(
                items,
                &RewardAction::ClaimReward(
                    RewardKind::Normal,
                    RewardClaim::Item(RunItemAction::ClaimRunReward(0)),
                ),
            )
            .unwrap();

        assert!(rewards.empty());
        assert_eq!(items.state.actor("p").unwrap().gold, 2);
        assert_eq!(items.state.potion_deck.as_ref().unwrap(), &vec![potion]);
        assert_eq!(items.decks["relic"], vec![DeckItem::Relic(pillow)]);
        assert_eq!(
            items.decks["normal"],
            vec![DeckItem::GoldenTicket, DeckItem::Card(anger)]
        );
        assert!(items.decks["rare"].is_empty());
        assert_eq!(items.deck.len(), 1);
        assert_eq!(
            items
                .catalog
                .card_in_state(&items.state, &items.deck[0])
                .unwrap(),
            &feed
        );
    }

    #[test]
    fn upgraded_normal_and_dynamic_upgrade_candidates_and_owned_relic_skip() {
        let catalog_bg = bg();
        let anger = catalog_bg.card("BGAnger").unwrap().clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();

        // UpgradedNormal upgrades claimed card without altering deck copy.
        let mut decks = BTreeMap::new();
        decks.insert(
            "normal".to_owned(),
            vec![DeckItem::Card(anger.clone()), DeckItem::Card(anger.clone())],
        );
        let items = base_items(&catalog_bg, &[], decks, Vec::new());
        let (items, rewards) =
            RunRewards::encounter(items, RoomKind::Elite, ActRegion::City).unwrap();
        let (rewards, items) = rewards
            .step(
                items,
                &RewardAction::RevealReward(RewardKind::UpgradedNormal),
            )
            .unwrap();
        let (rewards, items) = rewards
            .step(
                items,
                &RewardAction::ClaimReward(
                    RewardKind::UpgradedNormal,
                    RewardClaim::Item(RunItemAction::ClaimRunReward(1)),
                ),
            )
            .unwrap();
        assert!(rewards.empty());
        assert_eq!(items.decks["normal"], vec![DeckItem::Card(anger.clone())]);
        assert_eq!(
            items
                .catalog
                .card_in_state(&items.state, &items.deck[0])
                .unwrap()
                .key,
            anger.upgrade.as_ref().unwrap().key
        );

        // Dynamic upgrade candidates recompute if deck changes after reveal.
        let items = base_items(&catalog_bg, &["BGAnger"], BTreeMap::new(), Vec::new());
        let rewards = RunRewards::new(vec![(RewardKind::Upgrade, 1)]);
        let (rewards, mut items) = rewards
            .step(items, &RewardAction::RevealReward(RewardKind::Upgrade))
            .unwrap();
        assert!(rewards
            .legal_actions(&items)
            .unwrap()
            .contains(&RewardAction::ClaimReward(
                RewardKind::Upgrade,
                RewardClaim::Item(RunItemAction::ChooseRunCards(vec!["c1".to_owned()])),
            )));
        items.smith_copy("c1").unwrap();
        assert_eq!(
            rewards.legal_actions(&items).unwrap(),
            vec![RewardAction::SkipReward(RewardKind::Upgrade)]
        );
        assert!(rewards.upgrade_candidates(&items).unwrap().is_empty());

        // Already-owned revealed relic can still be skipped back to physical deck.
        let mut decks2 = BTreeMap::new();
        decks2.insert("relic".to_owned(), vec![DeckItem::Relic(pillow.clone())]);
        let items = base_items(&catalog_bg, &[], decks2, Vec::new());
        let rewards = RunRewards::new(vec![(RewardKind::Relic, 1)]);
        let (rewards, mut items) = rewards
            .step(items, &RewardAction::RevealReward(RewardKind::Relic))
            .unwrap();
        items
            .equip(pillow.clone(), Some(RelicSource::Relic))
            .unwrap();
        assert_eq!(
            rewards.legal_actions(&items).unwrap(),
            vec![RewardAction::SkipReward(RewardKind::Relic)]
        );
        let (rewards, items) = rewards
            .step(items, &RewardAction::SkipReward(RewardKind::Relic))
            .unwrap();
        assert!(rewards.empty());
        assert_eq!(items.decks["relic"], vec![DeckItem::Relic(pillow)]);
    }

    #[test]
    fn egg_previews_upgraded_without_spending_charge_and_bonus_potions_work() {
        let catalog_bg = bg();
        let anger = catalog_bg.card("BGAnger").unwrap().clone();
        let egg = catalog_bg.relic("BGMolten Egg 2").unwrap().clone();
        let p1 = catalog_bg.potion("BGBloodPotion").unwrap().clone();
        let p2 = catalog_bg.potion("BGFire Potion").unwrap().clone();
        let p3 = catalog_bg.potion("BGBlock Potion").unwrap().clone();

        let mut decks = BTreeMap::new();
        decks.insert("normal".to_owned(), vec![DeckItem::Card(anger.clone())]);
        let mut items = base_items(&catalog_bg, &[], decks, Vec::new());
        items.equip(egg.clone(), Some(RelicSource::Relic)).unwrap();

        let (rewards, items) = RunRewards::new(vec![(RewardKind::Normal, 1)])
            .step(items, &RewardAction::RevealReward(RewardKind::Normal))
            .unwrap();
        let obs = rewards.observe(Some(&items)).unwrap();
        assert_eq!(obs["revealed"]["normal"]["cards"][0]["key"], "BGAnger+");
        assert_eq!(items.relics[&egg.key].charges, Some(3));

        let (_, acquired) = rewards
            .step(
                items,
                &RewardAction::ClaimReward(
                    RewardKind::Normal,
                    RewardClaim::Item(RunItemAction::ClaimRunReward(0)),
                ),
            )
            .unwrap();
        assert_eq!(acquired.relics[&egg.key].charges, Some(2));

        // Bonus potions when belt is full: emits DiscardForReward + SkipBonusPotion
        let mut items = base_items(&catalog_bg, &[], BTreeMap::new(), Vec::new());
        items.state = PotionInventoryOps::put(
            items.state,
            "p",
            PotionInventory::new(vec![p1, p2], 2).unwrap(),
        )
        .unwrap();
        items
            .state
            .potion_offers
            .insert("p".to_owned(), vec![p3.clone()]);
        let (mut items, rewards) =
            RunRewards::encounter(items, RoomKind::Treasure, ActRegion::Exordium).unwrap();
        assert_eq!(rewards.bonus_potions, vec![p3]);
        assert_eq!(
            rewards.legal_actions(&items).unwrap(),
            vec![
                RewardAction::DiscardForReward(0),
                RewardAction::DiscardForReward(1),
                RewardAction::SkipBonusPotion(0),
            ]
        );
        let (next_state, _) = PotionInventoryOps::discard(items.state, "p", 0).unwrap();
        items.state = next_state;
        let (rewards, items) = rewards
            .step(items, &RewardAction::ClaimBonusPotion(0))
            .unwrap();
        assert!(rewards.empty());
        assert_eq!(PotionInventoryOps::get(&items.state, "p").items.len(), 2);

        // discard_encounter returns uncollected offers + bonus potions
        let mut items = base_items(&catalog_bg, &[], BTreeMap::new(), Vec::new());
        let p4 = catalog_bg.potion("BGSwift Potion").unwrap().clone();
        items
            .state
            .potion_offers
            .insert("p".to_owned(), vec![p4.clone()]);
        let items = RunRewards::discard_encounter(
            items,
            vec![catalog_bg.potion("BGBlock Potion").unwrap().clone()],
        );
        assert!(PotionInventoryOps::offers(&items.state, "p").is_empty());
        assert_eq!(items.state.potion_deck.as_ref().unwrap().len(), 2);
        let _ = DealOptions::default();
    }
}
