//! Per-run strategic analytics accumulation (cards, relics, elites, campfires,
//! shops, killed_by), matching `SpireML.Strategic.Analytics`
//! (`ml/portable/strategic/analytics.ex`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::catalog::{BoardGameCatalog, Card};
use crate::merchant::{ShopAction, ShopItem, ShopOffer};
use crate::run::{ActiveEncounterKind, Run, RunAction, RunPhase};
use crate::run_items::{RunItemAction, RunItemPending, RunItems, RunOfferItem};
use crate::run_map::RoomKind;
use crate::run_rewards::{RevealedReward, RewardAction, RewardClaim, RewardKind};

/// Campfire and shop decision counts fed into `RunAnalytics::finish_with`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnalyticsMix {
    pub rests: u64,
    pub smiths: u64,
    pub shop_buys: u64,
    pub shop_removals: u64,
}

/// Completed per-run analytics payload matching `SpireML.Strategic.Analytics.finish/4`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FinishedRunAnalytics {
    pub campfire: [u64; 2],
    pub cards: BTreeMap<String, [u64; 3]>,
    pub character: Option<String>,
    pub elites: [u64; 2],
    pub killed_by: Option<String>,
    pub relics: Vec<String>,
    pub shops: [u64; 2],
}

impl FinishedRunAnalytics {
    /// Serializes the finished analytics into a canonical `serde_json::Value`.
    pub fn to_json_value(&self) -> Value {
        json!({
            "campfire": self.campfire,
            "cards": self.cards,
            "character": self.character,
            "elites": self.elites,
            "killed_by": self.killed_by,
            "relics": self.relics,
            "shops": self.shops,
        })
    }
}

/// Incremental per-run analytics accumulator (`SpireML.Strategic.Analytics`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RunAnalytics {
    pub cards: BTreeMap<String, [u64; 3]>,
    pub elites: [u64; 2],
    pub killed_by: Option<String>,
    pub initial_relics: BTreeSet<String>,
    pub mix: AnalyticsMix,
    base_keys: BTreeMap<String, String>,
}

impl RunAnalytics {
    /// Initializes analytics from the starting `run` state (`SpireML.Strategic.Analytics.start/1`).
    pub fn start(run: &Run) -> Self {
        let base_keys = match run.catalog.as_deref() {
            Some(catalog) => build_base_keys(catalog),
            None => build_base_keys_from_cards(run.items.catalog.definitions.values()),
        };
        Self::start_with_base_keys(run, base_keys)
    }

    /// Initializes analytics with an explicit `BoardGameCatalog` for upgrade-to-base key mapping.
    pub fn start_with_catalog(run: &Run, catalog: &BoardGameCatalog) -> Self {
        Self::start_with_base_keys(run, build_base_keys(catalog))
    }

    fn start_with_base_keys(run: &Run, base_keys: BTreeMap<String, String>) -> Self {
        let mut analytics = Self {
            cards: BTreeMap::new(),
            elites: [0, 0],
            killed_by: None,
            initial_relics: run.items.relic_history.clone(),
            mix: AnalyticsMix::default(),
            base_keys,
        };
        analytics.count_pending_offers(run.items.pending.as_ref());
        analytics.count_shop(&[], shop_stock(run));
        let empty_rewards = BTreeMap::new();
        analytics.count_rewards(&empty_rewards, &run.rewards.revealed);
        analytics
    }

    /// Records a single run transition `(run, action) -> next`
    /// (`SpireML.Strategic.Analytics.record/4`).
    pub fn record(&mut self, run: &Run, action: &RunAction, next: &Run) {
        self.count_rewards(&run.rewards.revealed, &next.rewards.revealed);
        self.count_choice(run, action);
        self.count_upgrades(&run.items, &next.items);

        if run.items.pending != next.items.pending {
            self.count_pending_offers(next.items.pending.as_ref());
        }

        if next.shop != run.shop {
            self.count_shop(shop_stock(run), shop_stock(next));
        }

        self.count_elite(run, action, next);
        self.record_mix(action);

        if next.phase == RunPhase::Lost {
            if let Some((_, key)) = &run.active_encounter {
                self.killed_by = Some(key.clone());
            } else if run.combat.is_none() {
                if let Some(event) = &run.event {
                    self.killed_by = Some(event.definition.key.clone());
                }
            }
        }
    }

    /// Finalizes analytics using the captured `initial_relics` and accumulated `mix`.
    pub fn finish(&self, run: &Run) -> FinishedRunAnalytics {
        self.finish_with(run, &self.initial_relics, self.mix)
    }

    /// Finalizes analytics with explicit `initial_relics` and `mix`
    /// (`SpireML.Strategic.Analytics.finish/4`).
    pub fn finish_with(
        &self,
        run: &Run,
        initial_relics: &BTreeSet<String>,
        mix: AnalyticsMix,
    ) -> FinishedRunAnalytics {
        let mut relics: Vec<String> = run
            .items
            .relic_history
            .difference(initial_relics)
            .cloned()
            .collect();
        relics.sort();

        FinishedRunAnalytics {
            campfire: [mix.rests, mix.smiths],
            cards: self.cards.clone(),
            character: run.character.map(|c| c.as_str().to_owned()),
            elites: self.elites,
            killed_by: self.killed_by.clone(),
            relics,
            shops: [mix.shop_buys, mix.shop_removals],
        }
    }

    /// Convenience shortcut: finalizes using internal `initial_relics`/`mix` and converts to JSON.
    pub fn to_json_value(&self, run: &Run) -> Value {
        self.finish(run).to_json_value()
    }

    fn record_mix(&mut self, action: &RunAction) {
        match action {
            RunAction::Rest => self.mix.rests += 1,
            RunAction::Smith(_) => self.mix.smiths += 1,
            RunAction::Shop(ShopAction::BuyShopItem(_)) => self.mix.shop_buys += 1,
            RunAction::Shop(ShopAction::ShopRemove(_)) => self.mix.shop_removals += 1,
            _ => {}
        }
    }

    fn count_rewards(
        &mut self,
        before: &BTreeMap<RewardKind, RevealedReward>,
        next: &BTreeMap<RewardKind, RevealedReward>,
    ) {
        if before == next {
            return;
        }
        for (kind, offer) in next {
            if before.get(kind) != Some(offer) {
                if let RevealedReward::Offer(pending) = offer {
                    self.count_pending_offers(Some(pending));
                }
            }
        }
    }

    fn count_shop(&mut self, before: &[ShopOffer], next: &[ShopOffer]) {
        // Multiset list subtraction matching Elixir `next -- before`.
        let mut remaining: Vec<&ShopOffer> = next.iter().collect();
        for item in before {
            if let Some(pos) = remaining.iter().position(|x| *x == item) {
                remaining.remove(pos);
            }
        }
        for offer in remaining {
            if let ShopItem::Card(card) = &offer.item {
                self.count_card(&card.key, 0);
            }
        }
    }

    fn count_pending_offers(&mut self, pending: Option<&RunItemPending>) {
        if let Some(RunItemPending::Pack { cards, .. }) = pending {
            for item in cards {
                if let RunOfferItem::Card(card) = item {
                    self.count_card(&card.key, 0);
                }
            }
        }
    }

    fn count_choice(&mut self, run: &Run, action: &RunAction) {
        match action {
            RunAction::Reward(RewardAction::ClaimReward(
                kind,
                RewardClaim::Item(RunItemAction::ClaimRunReward(index)),
            )) => {
                if let Some(RevealedReward::Offer(RunItemPending::Pack { cards, .. })) =
                    run.rewards.revealed.get(kind)
                {
                    if let Some(RunOfferItem::Card(card)) = cards.get(*index) {
                        self.count_card(&card.key, 1);
                    }
                }
            }
            RunAction::Item(RunItemAction::ClaimRunReward(index))
            | RunAction::CombatItem(RunItemAction::ClaimRunReward(index)) => {
                if let Some(RunItemPending::Pack { cards, .. }) = &run.items.pending {
                    if let Some(RunOfferItem::Card(card)) = cards.get(*index) {
                        self.count_card(&card.key, 1);
                    }
                }
            }
            RunAction::Shop(ShopAction::BuyShopItem(index)) => {
                if let Some(shop) = &run.shop {
                    if let Some(offer) = shop.stock.get(*index) {
                        if let ShopItem::Card(card) = &offer.item {
                            self.count_card(&card.key, 1);
                        }
                    }
                }
            }
            _ => {}
        }
    }

    fn count_upgrades(&mut self, before: &RunItems, next: &RunItems) {
        if before.catalog.copies == next.catalog.copies
            && before.state.card_instances == next.state.card_instances
        {
            return;
        }

        let next_deck: BTreeSet<&str> = next.deck.iter().map(String::as_str).collect();
        for copy in &before.deck {
            let Ok(card) = before.catalog.card_in_state(&before.state, copy) else {
                continue;
            };
            if let Some(upgrade) = &card.upgrade {
                if next_deck.contains(copy.as_str()) {
                    if let Ok(next_card) = next.catalog.card_in_state(&next.state, copy) {
                        if next_card == upgrade.as_ref() {
                            self.count_card(&card.key, 2);
                        }
                    }
                }
            }
        }
    }

    fn count_card(&mut self, key: &str, index: usize) {
        let base = self
            .base_keys
            .get(key)
            .cloned()
            .unwrap_or_else(|| key.to_owned());
        let entry = self.cards.entry(base).or_insert([0, 0, 0]);
        entry[index] += 1;
    }

    fn count_elite(&mut self, run: &Run, action: &RunAction, next: &Run) {
        let [entered, won] = self.elites;
        if next.phase == RunPhase::Encounter && next.floor > run.floor && is_elite_room(next) {
            self.elites = [entered + 1, won];
        } else if *action == RunAction::BeginCombat
            && matches!(next.active_encounter, Some((ActiveEncounterKind::Elite, _)))
            && !is_elite_room(next)
        {
            self.elites = [entered + 1, won];
        } else if *action == RunAction::FinishCombat
            && matches!(run.active_encounter, Some((ActiveEncounterKind::Elite, _)))
            && next.phase != RunPhase::Lost
        {
            self.elites = [entered, won + 1];
        }
    }
}

fn shop_stock(run: &Run) -> &[ShopOffer] {
    run.shop.as_ref().map_or(&[], |s| s.stock.as_slice())
}

fn is_elite_room(run: &Run) -> bool {
    let Some(pos) = run.position.as_deref() else {
        return false;
    };
    let Some(map) = run.maps.get(&run.region) else {
        return false;
    };
    map.room(pos).is_ok_and(|r| r.kind == RoomKind::Elite)
}

fn build_base_keys(catalog: &BoardGameCatalog) -> BTreeMap<String, String> {
    build_base_keys_from_cards(catalog.cards.values())
}

fn build_base_keys_from_cards<'a>(
    cards: impl Iterator<Item = &'a Card>,
) -> BTreeMap<String, String> {
    let mut map = BTreeMap::new();
    for card in cards {
        if let Some(upgrade) = &card.upgrade {
            map.insert(upgrade.key.clone(), card.key.clone());
        }
    }
    map
}
