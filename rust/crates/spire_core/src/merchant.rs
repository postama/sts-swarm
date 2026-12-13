//! One Merchant visit's physical stock, prices, transactions, and card removal service
//! (`Spire.Merchant`).

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::catalog::{Card, Potion, Relic};
use crate::enemies::m2b_host;
use crate::eval::eval_quantity;
use crate::powers::PowerOps;
use crate::run_decks::DeckItem;
use crate::run_items::{OwnedRelic, RelicSource, RunItemDeckKind, RunItems, RunOfferItem};
use crate::subsystems::PotionInventoryOps;

/// Supply deck provenance of a stocked Merchant offer (`Spire.Codec` `@shop_sources`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ShopSource {
    Normal,
    Rare,
    Colorless,
    Relic,
    Potion,
}

impl ShopSource {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Normal => "normal",
            Self::Rare => "rare",
            Self::Colorless => "colorless",
            Self::Relic => "relic",
            Self::Potion => "potion",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "normal" => Ok(Self::Normal),
            "rare" => Ok(Self::Rare),
            "colorless" => Ok(Self::Colorless),
            "relic" => Ok(Self::Relic),
            "potion" => Ok(Self::Potion),
            other => Err(format!("unknown shop source: {other}")),
        }
    }

    pub fn from_deck_kind(kind: RunItemDeckKind) -> Result<Self, String> {
        match kind {
            RunItemDeckKind::Normal => Ok(Self::Normal),
            RunItemDeckKind::Rare => Ok(Self::Rare),
            RunItemDeckKind::Colorless => Ok(Self::Colorless),
            RunItemDeckKind::Relic => Ok(Self::Relic),
            other => Err(format!("unsupported shop deck kind: {}", other.as_str())),
        }
    }

    pub const fn as_deck_kind(self) -> RunItemDeckKind {
        match self {
            Self::Normal => RunItemDeckKind::Normal,
            Self::Rare => RunItemDeckKind::Rare,
            Self::Colorless => RunItemDeckKind::Colorless,
            Self::Relic => RunItemDeckKind::Relic,
            Self::Potion => RunItemDeckKind::Normal,
        }
    }
}

/// Physical item offered for sale by the Merchant.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum ShopItem {
    Card(Card),
    Relic(Relic),
    Potion(Potion),
}

/// Single stocked slot in `Merchant.stock`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ShopOffer {
    pub source: ShopSource,
    pub item: ShopItem,
    pub price: i64,
}

/// Action available inside a Merchant visit (`Spire.Merchant`).
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum ShopAction {
    CloseShop,
    ReturnShopStock,
    ReturnShopItem(usize),
    BuyShopItem(usize),
    DiscardShopPotion(usize),
    ShopRemove(String),
}

/// One Merchant visit's physical stock, closing state, and removal availability (`Spire.Merchant`).
#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct Merchant {
    pub stock: Vec<ShopOffer>,
    pub closing: bool,
    pub removed: bool,
}

impl Merchant {
    /// Returns card removal cost in gold (`3` at A0–A7, `4` at A8+).
    pub const fn removal_price(ascension: i64) -> i64 {
        if ascension >= 8 {
            4
        } else {
            3
        }
    }

    /// Opens a Merchant visit, stocking 3 normal cards, 3 colorless cards (if `colorless`),
    /// 3 relics (with -1g clamped discount on slot 0), and 3 potions (`Merchant.open/2`).
    #[inline(never)]
    pub fn open(mut items: RunItems, colorless: bool) -> Result<(Self, RunItems), String> {
        let normal = items.reveal_reward_cards(RunItemDeckKind::Normal, 3)?;
        let colorless_cards = if colorless {
            items.reveal_reward_cards(RunItemDeckKind::Colorless, 3)?
        } else {
            Vec::new()
        };

        let raw_relics = items.decks.remove("relic").unwrap_or_default();
        let (relics, relic_deck) = draw_relics(raw_relics, &items.relics, 3)?;
        items.decks.insert("relic".to_owned(), relic_deck);

        let potions = match items.state.potion_deck.as_mut() {
            Some(deck) => {
                let n = deck.len().min(3);
                deck.drain(..n).collect()
            }
            None => Vec::new(),
        };

        let host = m2b_host();
        let mut stock =
            Vec::with_capacity(normal.len() + colorless_cards.len() + relics.len() + potions.len());

        for (source_kind, offer_item) in normal.into_iter().chain(colorless_cards) {
            let source = ShopSource::from_deck_kind(source_kind)?;
            let RunOfferItem::Card(card) = offer_item else {
                return Err("expected card in merchant card slot".to_owned());
            };
            let price = match card.rarity.as_deref() {
                Some("common") => 2,
                Some("uncommon") => 3,
                Some("rare") => 6,
                other => return Err(format!("unsupported shop card rarity: {other:?}")),
            };
            stock.push(ShopOffer {
                source,
                item: ShopItem::Card(card),
                price,
            });
        }

        for (index, relic) in relics.into_iter().enumerate() {
            let price_q = relic
                .price
                .as_ref()
                .ok_or_else(|| format!("shop relic {} has no price", relic.key))?;
            let base_price = eval_quantity(price_q, &items.state, None, &host)?;
            let discount = if index == 0 { 1 } else { 0 };
            stock.push(ShopOffer {
                source: ShopSource::Relic,
                item: ShopItem::Relic(relic),
                price: (base_price - discount).max(0),
            });
        }

        for potion in potions {
            let price_q = potion
                .price
                .as_ref()
                .ok_or_else(|| format!("shop potion {} has no price", potion.key))?;
            let price = eval_quantity(price_q, &items.state, None, &host)?;
            stock.push(ShopOffer {
                source: ShopSource::Potion,
                item: ShopItem::Potion(potion),
                price,
            });
        }

        Ok((
            Self {
                stock,
                closing: false,
                removed: false,
            },
            items,
        ))
    }

    /// Public Merchant observation matching `Spire.Merchant.observe/3` (previews cards via `RunItems::preview_card`).
    #[inline(never)]
    pub fn observe(&self, ascension: i64, items: Option<&RunItems>) -> Value {
        let removal_price = if !self.removed && !self.closing {
            gold_quantity_value(Self::removal_price(ascension))
        } else {
            Value::Null
        };

        let stock: Vec<Value> = self
            .stock
            .iter()
            .map(|offer| {
                let item_val = match &offer.item {
                    ShopItem::Card(card) => {
                        let preview = RunItems::preview_card(card, items, false);
                        strip_struct_tags(serde_json::to_value(&preview).unwrap_or(Value::Null))
                    }
                    ShopItem::Relic(relic) => {
                        strip_struct_tags(serde_json::to_value(relic).unwrap_or(Value::Null))
                    }
                    ShopItem::Potion(potion) => {
                        strip_struct_tags(serde_json::to_value(potion).unwrap_or(Value::Null))
                    }
                };
                json!({
                    "source": offer.source.as_str(),
                    "item": item_val,
                    "price": gold_quantity_value(offer.price),
                })
            })
            .collect();

        json!({
            "closing": self.closing,
            "removal_price": removal_price,
            "stock": stock,
        })
    }

    /// All legal `ShopAction`s in canonical Elixir order (`Merchant.legal_actions/3`).
    #[inline(never)]
    pub fn legal_actions(
        &self,
        items: &RunItems,
        ascension: i64,
    ) -> Result<Vec<ShopAction>, String> {
        if self.closing {
            let mut out = Vec::with_capacity(1 + self.stock.len());
            out.push(ShopAction::ReturnShopStock);
            for index in 0..self.stock.len() {
                out.push(ShopAction::ReturnShopItem(index));
            }
            return Ok(out);
        }

        let gold = items.state.actor(&items.owner)?.gold;
        let inventory = PotionInventoryOps::get(&items.state, &items.owner);
        let potions_allowed = !PowerOps::blocks_gain(&items.state, &items.owner, "potions");

        let mut out = Vec::new();
        for (index, offer) in self.stock.iter().enumerate() {
            let claimable = match &offer.item {
                ShopItem::Relic(r) => items.reward_claimable(r),
                ShopItem::Card(_) | ShopItem::Potion(_) => true,
            };
            let potion_ok = offer.source != ShopSource::Potion
                || (potions_allowed && inventory.items.len() < inventory.limit);
            if offer.price <= gold && claimable && potion_ok {
                out.push(ShopAction::BuyShopItem(index));
            }
        }

        if !self.removed && Self::removal_price(ascension) <= gold {
            for copy in &items.deck {
                if items.removable(copy)? {
                    out.push(ShopAction::ShopRemove(copy.clone()));
                }
            }
        }

        if potions_allowed
            && inventory.items.len() == inventory.limit
            && self
                .stock
                .iter()
                .any(|o| o.source == ShopSource::Potion && o.price <= gold)
        {
            for index in 0..inventory.items.len() {
                out.push(ShopAction::DiscardShopPotion(index));
            }
        }

        out.push(ShopAction::CloseShop);
        Ok(out)
    }

    /// Executes one legal `ShopAction` (`Merchant.step/4`).
    #[inline(never)]
    pub fn step(
        mut self,
        mut items: RunItems,
        action: &ShopAction,
        ascension: i64,
    ) -> Result<(Option<Self>, RunItems), String> {
        if !self.legal_actions(&items, ascension)?.contains(action) {
            return Err("illegal shop action".to_owned());
        }
        match action {
            ShopAction::CloseShop => {
                self.closing = true;
                Ok(close_if_empty(self, items))
            }
            ShopAction::ReturnShopStock => {
                for offer in self.stock {
                    items = return_item(items, offer);
                }
                Ok((None, items))
            }
            ShopAction::ReturnShopItem(index) => {
                let offer = self.stock.remove(*index);
                items = return_item(items, offer);
                Ok(close_if_empty(self, items))
            }
            ShopAction::ShopRemove(copy) => {
                items.spend_gold(Self::removal_price(ascension))?;
                items.remove_card(copy)?;
                self.removed = true;
                Ok((Some(self), items))
            }
            ShopAction::DiscardShopPotion(index) => {
                let (next_state, _) =
                    PotionInventoryOps::discard(items.state, &items.owner, *index)?;
                items.state = next_state;
                Ok((Some(self), items))
            }
            ShopAction::BuyShopItem(index) => {
                let offer = self.stock.remove(*index);
                items.spend_gold(offer.price)?;
                items = acquire_item(items, offer.item)?;
                Ok((Some(self), items))
            }
        }
    }
}

fn acquire_item(mut items: RunItems, item: ShopItem) -> Result<RunItems, String> {
    match item {
        ShopItem::Card(card) => {
            let _ = items.obtain_card(card)?;
            Ok(items)
        }
        ShopItem::Relic(relic) => {
            items.equip(relic, Some(RelicSource::Relic))?;
            Ok(items)
        }
        ShopItem::Potion(potion) => {
            let (status, next_state) = PotionInventoryOps::gain(items.state, &items.owner, potion)?;
            if status != "ok" {
                return Err("cannot buy potion when inventory is full or blocked".to_owned());
            }
            items.state = next_state;
            Ok(items)
        }
    }
}

fn return_item(mut items: RunItems, offer: ShopOffer) -> RunItems {
    match offer.item {
        ShopItem::Potion(potion) => {
            items.state = PotionInventoryOps::return_to_deck(items.state, potion);
            items
        }
        ShopItem::Card(card) => {
            items.return_reward_cards(vec![(
                offer.source.as_deck_kind(),
                RunOfferItem::Card(card),
            )]);
            items
        }
        ShopItem::Relic(relic) => {
            items.return_reward_cards(vec![(
                offer.source.as_deck_kind(),
                RunOfferItem::Relic(relic),
            )]);
            items
        }
    }
}

fn close_if_empty(shop: Merchant, items: RunItems) -> (Option<Merchant>, RunItems) {
    if shop.stock.is_empty() {
        (None, items)
    } else {
        (Some(shop), items)
    }
}

fn draw_relics(
    deck: Vec<DeckItem>,
    owned: &BTreeMap<String, OwnedRelic>,
    needed: usize,
) -> Result<(Vec<Relic>, Vec<DeckItem>), String> {
    let mut unavailable: BTreeSet<String> = owned.keys().cloned().collect();
    let mut found = Vec::with_capacity(needed);
    let mut skipped = Vec::new();
    let mut remaining = Vec::new();

    for entry in deck {
        let DeckItem::Relic(relic) = entry else {
            return Err("expected relic in relic supply deck".to_owned());
        };
        if found.len() >= needed {
            remaining.push(DeckItem::Relic(relic));
        } else if unavailable.contains(&relic.key) || RunItems::redraw_for_purchase(&relic) {
            skipped.push(DeckItem::Relic(relic));
        } else {
            unavailable.insert(relic.key.clone());
            found.push(relic);
        }
    }
    remaining.extend(skipped);
    Ok((found, remaining))
}

fn gold_quantity_value(value: i64) -> Value {
    json!({
        "op": "literal",
        "unit": "gold",
        "value": value,
    })
}

fn strip_struct_tags(mut val: Value) -> Value {
    strip_value_struct_tags(&mut val);
    val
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
    use crate::run_decks::{Character, DealOptions, RunDecks};
    use crate::run_items::RunItemsOptions;
    use crate::state::State;
    use crate::types::{Actor, ActorRole, PotionInventory};

    fn bg() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    #[test]
    fn merchant_discounts_first_relic_enforces_removal_and_returns_stock() {
        let catalog_bg = bg();
        let old_coin = catalog_bg.relic("BGOld Coin").unwrap().clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();
        let anger = catalog_bg.card("BGAnger").unwrap().clone();
        let feed = catalog_bg.card("BGFeed").unwrap().clone();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 12, 12).unwrap();
        p.gold = 12;
        actors.insert("p".to_owned(), p);
        let state = State::new(actors, 0).unwrap();

        let mut copies = BTreeMap::new();
        copies.insert("a".to_owned(), anger.key.clone());
        copies.insert("b".to_owned(), anger.key.clone());
        let catalog = Catalog::new(vec![anger.clone()], copies).unwrap();

        let mut decks = BTreeMap::new();
        decks.insert(
            "normal".to_owned(),
            vec![DeckItem::GoldenTicket, DeckItem::Card(anger.clone())],
        );
        decks.insert("rare".to_owned(), vec![DeckItem::Card(feed.clone())]);
        decks.insert(
            "relic".to_owned(),
            vec![
                DeckItem::Relic(old_coin.clone()),
                DeckItem::Relic(pillow.clone()),
            ],
        );

        let items = RunItems::new(
            state,
            "p",
            catalog,
            vec!["a".to_owned(), "b".to_owned()],
            RunItemsOptions {
                decks,
                bottled: vec!["b".to_owned()],
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        let (shop, items) = Merchant::open(items, true).unwrap();
        let summary: Vec<(ShopSource, i64)> =
            shop.stock.iter().map(|o| (o.source, o.price)).collect();
        assert_eq!(
            summary,
            vec![
                (ShopSource::Rare, 6),
                (ShopSource::Normal, 2),
                (ShopSource::Relic, 5)
            ]
        );

        let legal_a8 = shop.legal_actions(&items, 8).unwrap();
        assert!(legal_a8.contains(&ShopAction::ShopRemove("a".to_owned())));
        assert!(!legal_a8.contains(&ShopAction::ShopRemove("b".to_owned())));
        assert_eq!(
            shop.observe(8, Some(&items))["removal_price"],
            json!({ "op": "literal", "unit": "gold", "value": 4 })
        );
        assert_eq!(
            shop.observe(7, Some(&items))["removal_price"],
            json!({ "op": "literal", "unit": "gold", "value": 3 })
        );

        let (shop, items) = shop
            .step(items, &ShopAction::ShopRemove("a".to_owned()), 8)
            .unwrap();
        let shop = shop.unwrap();
        assert_eq!(items.state.actor("p").unwrap().gold, 8);
        assert!(shop.removed);
        assert_eq!(shop.observe(8, Some(&items))["removal_price"], Value::Null);

        let (shop, items) = shop.step(items, &ShopAction::BuyShopItem(0), 8).unwrap();
        let shop = shop.unwrap();
        assert_eq!(items.state.actor("p").unwrap().gold, 2);
        assert!(items.decks["rare"].is_empty());

        let (shop, items) = shop.step(items, &ShopAction::CloseShop, 8).unwrap();
        let shop = shop.unwrap();
        assert!(shop.closing);
        assert_eq!(
            shop.legal_actions(&items, 8).unwrap(),
            vec![
                ShopAction::ReturnShopStock,
                ShopAction::ReturnShopItem(0),
                ShopAction::ReturnShopItem(1),
            ]
        );

        let (closed, items) = shop.step(items, &ShopAction::ReturnShopStock, 8).unwrap();
        assert!(closed.is_none());
        assert_eq!(
            items.decks["normal"],
            vec![DeckItem::GoldenTicket, DeckItem::Card(anger)]
        );
        assert_eq!(
            items.decks["relic"],
            vec![DeckItem::Relic(old_coin), DeckItem::Relic(pillow)]
        );
    }

    #[test]
    fn unavailable_and_redraw_relics_stay_in_physical_deck_after_restocking() {
        let catalog_bg = bg();
        let coin = catalog_bg.relic("BGOld Coin").unwrap().clone();
        let anchor = catalog_bg.relic("BGAnchor").unwrap().clone();
        let pillow = catalog_bg.relic("BGRegal Pillow").unwrap().clone();
        let vial = catalog_bg.relic("BGBlood Vial").unwrap().clone();
        let stone = catalog_bg.relic("BGOddly Smooth Stone").unwrap().clone();
        let tail = catalog_bg.relic("BGAkabeko").unwrap().clone();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 12, 12).unwrap();
        p.gold = 12;
        actors.insert("p".to_owned(), p);
        let state = State::new(actors, 0).unwrap();

        let mut decks = BTreeMap::new();
        decks.insert(
            "relic".to_owned(),
            vec![
                DeckItem::Relic(anchor.clone()),
                DeckItem::Relic(coin.clone()),
                DeckItem::Relic(pillow.clone()),
                DeckItem::Relic(pillow.clone()),
                DeckItem::Relic(vial.clone()),
                DeckItem::Relic(stone.clone()),
                DeckItem::Relic(tail.clone()),
            ],
        );

        let mut items = RunItems::new(
            state,
            "p",
            Catalog::new(Vec::new(), BTreeMap::new()).unwrap(),
            Vec::new(),
            RunItemsOptions {
                decks,
                ..RunItemsOptions::default()
            },
        )
        .unwrap();
        items.equip(anchor.clone(), None).unwrap();

        let (shop, items) = Merchant::open(items, true).unwrap();
        let stocked: Vec<Relic> = shop
            .stock
            .iter()
            .map(|o| match &o.item {
                ShopItem::Relic(r) => r.clone(),
                _ => panic!("expected relic"),
            })
            .collect();
        assert_eq!(stocked, vec![pillow.clone(), vial.clone(), stone.clone()]);
        assert_eq!(
            items.decks["relic"],
            vec![
                DeckItem::Relic(tail.clone()),
                DeckItem::Relic(anchor.clone()),
                DeckItem::Relic(coin.clone()),
                DeckItem::Relic(pillow.clone()),
            ]
        );
        assert_eq!(shop.stock[0].price, 5);
        assert!(shop
            .legal_actions(&items, 0)
            .unwrap()
            .contains(&ShopAction::BuyShopItem(0)));

        let mut items_with_pillow = items.clone();
        items_with_pillow.equip(pillow.clone(), None).unwrap();
        assert!(!shop
            .legal_actions(&items_with_pillow, 0)
            .unwrap()
            .contains(&ShopAction::BuyShopItem(0)));

        let (shop, items) = shop.step(items, &ShopAction::BuyShopItem(0), 0).unwrap();
        let (shop, items) = shop
            .unwrap()
            .step(items, &ShopAction::CloseShop, 0)
            .unwrap();
        let (closed, mut items) = shop
            .unwrap()
            .step(items, &ShopAction::ReturnShopStock, 0)
            .unwrap();
        assert!(closed.is_none());
        assert_eq!(
            items.decks["relic"],
            vec![
                DeckItem::Relic(tail),
                DeckItem::Relic(anchor.clone()),
                DeckItem::Relic(coin.clone()),
                DeckItem::Relic(pillow.clone()),
                DeckItem::Relic(vial),
                DeckItem::Relic(stone),
            ]
        );

        items.decks.insert(
            "relic".to_owned(),
            vec![
                DeckItem::Relic(anchor.clone()),
                DeckItem::Relic(coin.clone()),
                DeckItem::Relic(pillow.clone()),
            ],
        );
        let (shop, items2) = Merchant::open(items, true).unwrap();
        assert!(shop.stock.is_empty());
        assert_eq!(
            items2.decks["relic"],
            vec![
                DeckItem::Relic(anchor),
                DeckItem::Relic(coin),
                DeckItem::Relic(pillow),
            ]
        );
    }

    #[test]
    fn seeded_physical_decks_stock_twelve_items_and_preview_with_eggs_and_potions() {
        let catalog_bg = bg();
        for ch in Character::all_sorted() {
            for seed in 0..=10u64 {
                let dealt = RunDecks::deal(
                    &catalog_bg,
                    ch,
                    seed,
                    DealOptions {
                        colorless_unlocked: true,
                        ..DealOptions::default()
                    },
                )
                .unwrap();
                let mut actors = BTreeMap::new();
                actors.insert(
                    "p".to_owned(),
                    Actor::new(ActorRole::Player, 12, 12).unwrap(),
                );
                let state = State::new(actors, 0).unwrap();
                let items = RunItems::new(
                    state,
                    "p",
                    Catalog::new(Vec::new(), BTreeMap::new()).unwrap(),
                    Vec::new(),
                    RunItemsOptions {
                        decks: dealt.decks,
                        potion_deck: Some(dealt.potions),
                        ..RunItemsOptions::default()
                    },
                )
                .unwrap();
                let (shop, _) = Merchant::open(items, true).unwrap();
                assert_eq!(shop.stock.len(), 12);
                assert!(shop.stock.iter().all(|o| o.price >= 0));
            }
        }

        // Verify colorless=false stocks 9 items (3 normal, 3 relic, 3 potion), Egg preview, and potion discard
        let dealt =
            RunDecks::deal(&catalog_bg, Character::Ironclad, 1, DealOptions::default()).unwrap();
        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, 12, 12).unwrap();
        p.gold = 20;
        actors.insert("p".to_owned(), p);
        let p1 = catalog_bg.potion("BGBloodPotion").unwrap().clone();
        let p2 = catalog_bg.potion("BGFire Potion").unwrap().clone();
        let mut state = State::new(actors, 0).unwrap();
        state = PotionInventoryOps::put(state, "p", PotionInventory::new(vec![p1, p2], 2).unwrap())
            .unwrap();
        let mut items = RunItems::new(
            state,
            "p",
            Catalog::new(Vec::new(), BTreeMap::new()).unwrap(),
            Vec::new(),
            RunItemsOptions {
                decks: dealt.decks,
                potion_deck: Some(dealt.potions),
                ..RunItemsOptions::default()
            },
        )
        .unwrap();
        items
            .equip(catalog_bg.relic("BGMolten Egg 2").unwrap().clone(), None)
            .unwrap();

        let (shop, items) = Merchant::open(items, false).unwrap();
        assert_eq!(shop.stock.len(), 9);
        let actions = shop.legal_actions(&items, 0).unwrap();
        assert!(actions.contains(&ShopAction::DiscardShopPotion(0)));
        assert!(!actions.contains(&ShopAction::BuyShopItem(6)));

        let (shop, items) = shop
            .step(items, &ShopAction::DiscardShopPotion(0), 0)
            .unwrap();
        let shop = shop.unwrap();
        assert!(shop
            .legal_actions(&items, 0)
            .unwrap()
            .contains(&ShopAction::BuyShopItem(6)));
    }
}
