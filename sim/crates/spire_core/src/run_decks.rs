//! Physical reward supplies and starter character configurations for a seeded solo run
//! (`Spire.RunDecks` + `Spire.Content.BoardGame.{Cards, Relics, Potions}`).

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::catalog::{BoardGameCatalog, Card, Potion, Relic};
use crate::rng::Rng;
use crate::types::OrbBoard;

/// Playable character identity (`:ironclad` | `:silent` | `:defect` | `:watcher`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Character {
    Ironclad,
    Silent,
    Defect,
    Watcher,
}

impl Character {
    /// Canonical Elixir atom-name sort order (`[:defect, :ironclad, :silent, :watcher]`).
    pub const fn all_sorted() -> [Character; 4] {
        [Self::Defect, Self::Ironclad, Self::Silent, Self::Watcher]
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Ironclad => "ironclad",
            Self::Silent => "silent",
            Self::Defect => "defect",
            Self::Watcher => "watcher",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "ironclad" => Ok(Self::Ironclad),
            "silent" => Ok(Self::Silent),
            "defect" => Ok(Self::Defect),
            "watcher" => Ok(Self::Watcher),
            other => Err(format!("unknown character: {other}")),
        }
    }

    pub const fn foreign_deck_keys(self) -> (&'static str, &'static str) {
        match self {
            Self::Ironclad => ("normal_ironclad", "rare_ironclad"),
            Self::Silent => ("normal_silent", "rare_silent"),
            Self::Defect => ("normal_defect", "rare_defect"),
            Self::Watcher => ("normal_watcher", "rare_watcher"),
        }
    }

    pub const fn starter_config(self) -> StarterConfig {
        match self {
            Self::Ironclad => StarterConfig {
                character: Self::Ironclad,
                max_hp: 10,
                orb_board: None,
                orb_slots: 0,
                starter_relic: "BoardGame:BurningBlood",
                starter_cards: &[("BGStrike_R", 5), ("BGDefend_R", 4), ("BGBash", 1)],
            },
            Self::Silent => StarterConfig {
                character: Self::Silent,
                max_hp: 9,
                orb_board: None,
                orb_slots: 0,
                starter_relic: "BGRing of the Snake",
                starter_cards: &[
                    ("BGStrike_G", 5),
                    ("BGDefend_G", 5),
                    ("BGNeutralize", 1),
                    ("BGSurvivor", 1),
                ],
            },
            Self::Defect => StarterConfig {
                character: Self::Defect,
                max_hp: 9,
                orb_board: Some(OrbBoard::Defect),
                orb_slots: 3,
                starter_relic: "BGCrackedCore",
                starter_cards: &[
                    ("BGStrike_B", 4),
                    ("BGDefend_B", 4),
                    ("BGZap", 1),
                    ("BGDualcast", 1),
                ],
            },
            Self::Watcher => StarterConfig {
                character: Self::Watcher,
                max_hp: 9,
                orb_board: None,
                orb_slots: 0,
                starter_relic: "BoardGame:BGMiracles",
                starter_cards: &[
                    ("BGStrike_W", 4),
                    ("BGDefend_W", 4),
                    ("BGEruption", 1),
                    ("BGVigilance", 1),
                ],
            },
        }
    }
}

/// Starter stats, orb board, relic, and deck counts for a character.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StarterConfig {
    pub character: Character,
    pub max_hp: i64,
    pub orb_board: Option<OrbBoard>,
    pub orb_slots: i64,
    pub starter_relic: &'static str,
    pub starter_cards: &'static [(&'static str, usize)],
}

/// Options for dealing physical run decks (`Spire.RunDecks.deal/3`).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct DealOptions {
    pub claw_pack_count: usize,
    pub colorless_unlocked: bool,
    pub owned_relics: Vec<String>,
    pub owned_potions: Vec<String>,
}

/// Element stored inside a physical reward/supply deck (`Card | Relic | :golden_ticket`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum DeckItem {
    Card(Card),
    Relic(Relic),
    GoldenTicket,
}

/// Result of dealing all physical run supplies (`Spire.RunDecks.deal/3`).
#[derive(Debug, Clone, PartialEq)]
pub struct DealtRunDecks {
    pub decks: BTreeMap<String, Vec<DeckItem>>,
    pub potions: Vec<Potion>,
}

/// Physical reward deck builder (`Spire.RunDecks`).
pub struct RunDecks;

impl RunDecks {
    /// Builds the private physical deck maps and potion deck for a seeded solo run.
    pub fn deal(
        catalog: &BoardGameCatalog,
        character: Character,
        seed: u64,
        opts: DealOptions,
    ) -> Result<DealtRunDecks, String> {
        let claw = opts.claw_pack_count;
        if claw != 0 && !(2..=8).contains(&claw) {
            return Err("invalid Claw pack size".to_owned());
        }

        let char_key = character.as_str();
        let base_commons = catalog
            .run_decks
            .common
            .get(char_key)
            .ok_or_else(|| format!("missing common deck pool for {char_key}"))?;
        let uncommons = catalog
            .run_decks
            .uncommon
            .get(char_key)
            .ok_or_else(|| format!("missing uncommon deck pool for {char_key}"))?;
        let rare_keys = catalog
            .run_decks
            .rare
            .get(char_key)
            .ok_or_else(|| format!("missing rare deck pool for {char_key}"))?;

        let (commons, extras): (Vec<&str>, Vec<&str>) =
            if character == Character::Defect && claw > 0 {
                let mut filtered = Vec::with_capacity(base_commons.len());
                let mut removed_claw = false;
                for k in base_commons {
                    if !removed_claw && k == "BGClaw" {
                        removed_claw = true;
                    } else {
                        filtered.push(k.as_str());
                    }
                }
                (filtered, vec!["BGClaw2"; claw])
            } else {
                (
                    base_commons.iter().map(String::as_str).collect(),
                    Vec::new(),
                )
            };

        let mut normal_keys: Vec<Option<&str>> =
            Vec::with_capacity(2 + commons.len() * 2 + uncommons.len() + extras.len());
        normal_keys.push(None);
        normal_keys.push(None);
        for key in commons {
            normal_keys.push(Some(key));
            normal_keys.push(Some(key));
        }
        for key in uncommons {
            normal_keys.push(Some(key.as_str()));
        }
        for key in extras {
            normal_keys.push(Some(key));
        }

        let mut rng = Rng::from_state(seed);

        rng.shuffle(&mut normal_keys);
        let normal = normal_keys
            .into_iter()
            .map(|entry| match entry {
                None => Ok(DeckItem::GoldenTicket),
                Some(key) => catalog
                    .card(key)
                    .cloned()
                    .map(DeckItem::Card)
                    .ok_or_else(|| format!("missing card definition in catalog: {key}")),
            })
            .collect::<Result<Vec<_>, _>>()?;

        let rare = shuffle_card_deck(catalog, &mut rng, rare_keys)?;
        let curse = shuffle_card_deck(catalog, &mut rng, &catalog.run_decks.curse)?;
        let colorless = if opts.colorless_unlocked {
            shuffle_card_deck(catalog, &mut rng, &catalog.run_decks.colorless)?
        } else {
            Vec::new()
        };

        let (shared_relics, boss_relics, mut rng) =
            Self::try_relic_decks(catalog, rng.state(), &opts.owned_relics)?;
        let potion_seed = rng.next53();
        let potions = Self::try_potion_deck(catalog, potion_seed, &opts.owned_potions)?;

        let mut decks = BTreeMap::new();
        decks.insert("normal".to_owned(), normal);
        decks.insert("rare".to_owned(), rare);
        decks.insert("curse".to_owned(), curse);
        decks.insert("colorless".to_owned(), colorless);
        decks.insert(
            "relic".to_owned(),
            shared_relics.into_iter().map(DeckItem::Relic).collect(),
        );
        decks.insert(
            "boss".to_owned(),
            boss_relics.into_iter().map(DeckItem::Relic).collect(),
        );

        Ok(DealtRunDecks { decks, potions })
    }

    pub fn shuffle_normal(
        decks: &mut BTreeMap<String, Vec<DeckItem>>,
        mut rng: Rng,
    ) -> Result<Rng, String> {
        let normal = decks.entry("normal".to_owned()).or_default();
        if crate::coupled_rng::active_seed().is_some() {
            let mut occurrences = BTreeMap::<String, u64>::new();
            let mut keyed: Vec<_> = normal
                .drain(..)
                .enumerate()
                .map(|(index, item)| {
                    let key = match &item {
                        DeckItem::Card(card) => card.key.clone(),
                        DeckItem::Relic(relic) => relic.key.clone(),
                        DeckItem::GoldenTicket => "golden_ticket".to_owned(),
                    };
                    let occurrence = occurrences.entry(key.clone()).or_default();
                    let priority = crate::coupled_rng::keyed_priority(&key, &[*occurrence])
                        .expect("active coupling context has a seed");
                    *occurrence += 1;
                    (priority, index, item)
                })
                .collect();
            keyed.sort_by_key(|(priority, index, _)| (*priority, *index));
            normal.extend(keyed.into_iter().map(|(_, _, item)| item));
        } else {
            rng.shuffle(normal);
        }
        Ok(rng)
    }

    pub fn add_foreign(
        catalog: &BoardGameCatalog,
        decks: &mut BTreeMap<String, Vec<DeckItem>>,
        own_character: Character,
        mut rng: Rng,
    ) -> Result<Rng, String> {
        for other in Character::all_sorted() {
            if other == own_character {
                continue;
            }
            let (normal_key, rare_key) = other.foreign_deck_keys();
            if decks.contains_key(normal_key) && decks.contains_key(rare_key) {
                continue;
            }
            let foreign_seed = rng.next53();
            let mut foreign = Self::deal(catalog, other, foreign_seed, DealOptions::default())?;
            if let Some(normal_deck) = foreign.decks.remove("normal") {
                decks.entry(normal_key.to_owned()).or_insert(normal_deck);
            }
            if let Some(rare_deck) = foreign.decks.remove("rare") {
                decks.entry(rare_key.to_owned()).or_insert(rare_deck);
            }
        }
        Ok(rng)
    }

    /// Fallible variant of `potion_deck` (`Potions.shuffled_deck/2`).
    pub fn try_potion_deck(
        catalog: &BoardGameCatalog,
        seed: u64,
        owned: &[String],
    ) -> Result<Vec<Potion>, String> {
        let mut remaining = catalog.potion_physical_copies.clone();
        for key in owned {
            let Some(pos) = remaining.iter().position(|k| k == key) else {
                return Err("owned potions exceed physical supply".to_owned());
            };
            remaining.remove(pos);
        }
        let mut rng = Rng::from_state(seed);
        rng.shuffle(&mut remaining);
        remaining
            .into_iter()
            .map(|key| {
                catalog
                    .potion(&key)
                    .cloned()
                    .ok_or_else(|| format!("missing potion definition in catalog: {key}"))
            })
            .collect()
    }

    /// Builds a separately seeded physical potion reward deck, omitting supplied owned copies.
    #[cfg(test)]
    pub fn potion_deck(catalog: &BoardGameCatalog, seed: u64, owned: &[String]) -> Vec<Potion> {
        Self::try_potion_deck(catalog, seed, owned).expect("invalid potion deck supply or catalog")
    }

    /// Fallible variant of `relic_decks` (`Relics.shuffled_deck/3` for `:shared` and `:boss`).
    pub fn try_relic_decks(
        catalog: &BoardGameCatalog,
        seed: u64,
        owned: &[String],
    ) -> Result<(Vec<Relic>, Vec<Relic>, Rng), String> {
        let mut rng = Rng::from_state(seed);
        let relic_seed = rng.next53();
        let boss_seed = rng.next53();
        let shared = Self::shuffled_relic_deck(catalog, false, relic_seed, owned)?;
        let boss = Self::shuffled_relic_deck(catalog, true, boss_seed, owned)?;
        Ok((shared, boss, rng))
    }

    /// Builds a single shuffled relic deck (`boss == false` -> `:shared`, `boss == true` -> `:boss`).
    pub fn shuffled_relic_deck(
        catalog: &BoardGameCatalog,
        boss: bool,
        seed: u64,
        owned: &[String],
    ) -> Result<Vec<Relic>, String> {
        let base = if boss {
            &catalog.relic_decks.boss
        } else {
            &catalog.relic_decks.shared
        };
        let mut remaining = base.clone();
        // Matches Elixir `deck -- owned`: removes first occurrence if present, ignores absent keys.
        for key in owned {
            if let Some(pos) = remaining.iter().position(|k| k == key) {
                remaining.remove(pos);
            }
        }
        let mut rng = Rng::from_state(seed);
        rng.shuffle(&mut remaining);
        remaining
            .into_iter()
            .map(|key| {
                catalog
                    .relic(&key)
                    .cloned()
                    .ok_or_else(|| format!("missing relic definition in catalog: {key}"))
            })
            .collect()
    }
}

fn shuffle_card_deck(
    catalog: &BoardGameCatalog,
    rng: &mut Rng,
    keys: &[String],
) -> Result<Vec<DeckItem>, String> {
    let mut shuffled: Vec<&str> = keys.iter().map(String::as_str).collect();
    rng.shuffle(&mut shuffled);
    shuffled
        .into_iter()
        .map(|key| {
            catalog
                .card(key)
                .cloned()
                .map(DeckItem::Card)
                .ok_or_else(|| format!("missing card definition in catalog: {key}"))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn load_catalog() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    #[test]
    fn character_sorted_order_and_starter_configs_match_spec() {
        assert_eq!(
            Character::all_sorted(),
            [
                Character::Defect,
                Character::Ironclad,
                Character::Silent,
                Character::Watcher,
            ]
        );

        let catalog = load_catalog();
        for ch in Character::all_sorted() {
            let cfg = ch.starter_config();
            assert_eq!(cfg.character, ch);
            assert!(catalog.relic(cfg.starter_relic).is_some());
            let total_cards: usize = cfg.starter_cards.iter().map(|(_, n)| *n).sum();
            match ch {
                Character::Ironclad => {
                    assert_eq!(cfg.max_hp, 10);
                    assert_eq!(cfg.orb_board, None);
                    assert_eq!(cfg.orb_slots, 0);
                    assert_eq!(total_cards, 10);
                }
                Character::Silent => {
                    assert_eq!(cfg.max_hp, 9);
                    assert_eq!(cfg.orb_board, None);
                    assert_eq!(cfg.orb_slots, 0);
                    assert_eq!(total_cards, 12);
                }
                Character::Defect => {
                    assert_eq!(cfg.max_hp, 9);
                    assert_eq!(cfg.orb_board, Some(OrbBoard::Defect));
                    assert_eq!(cfg.orb_slots, 3);
                    assert_eq!(total_cards, 10);
                }
                Character::Watcher => {
                    assert_eq!(cfg.max_hp, 9);
                    assert_eq!(cfg.orb_board, None);
                    assert_eq!(cfg.orb_slots, 0);
                    assert_eq!(total_cards, 10);
                }
            }
            for &(card_key, _) in cfg.starter_cards {
                assert!(catalog.card(card_key).is_some(), "missing {card_key}");
            }
        }
    }

    #[test]
    fn deals_all_four_characters_and_defect_claw_pack() {
        let catalog = load_catalog();

        for ch in Character::all_sorted() {
            let dealt = RunDecks::deal(
                &catalog,
                ch,
                12345,
                DealOptions {
                    colorless_unlocked: true,
                    ..DealOptions::default()
                },
            )
            .unwrap();

            let expected_normal = match ch {
                Character::Defect => 2 + 15 * 2 + 27, // 59
                Character::Ironclad => 2 + 15 * 2 + 28,
                Character::Silent | Character::Watcher => 2 + 13 * 2 + 32,
            };
            assert_eq!(dealt.decks["normal"].len(), expected_normal);
            assert_eq!(
                dealt.decks["normal"]
                    .iter()
                    .filter(|d| matches!(d, DeckItem::GoldenTicket))
                    .count(),
                2
            );
            assert_eq!(dealt.decks["rare"].len(), 15);
            assert_eq!(dealt.decks["curse"].len(), 13);
            assert_eq!(dealt.decks["colorless"].len(), 22);
            assert_eq!(dealt.decks["relic"].len(), 58);
            assert_eq!(dealt.decks["boss"].len(), 20);
            assert_eq!(dealt.potions.len(), 29);
        }

        // Colorless locked yields empty colorless deck without changing relic/boss/potion rng stream.
        let locked =
            RunDecks::deal(&catalog, Character::Ironclad, 99, DealOptions::default()).unwrap();
        assert!(locked.decks["colorless"].is_empty());

        // Defect Claw pack: count 0 or 2..=8 valid; 1 or 9 invalid.
        assert!(RunDecks::deal(
            &catalog,
            Character::Defect,
            7,
            DealOptions {
                claw_pack_count: 1,
                ..DealOptions::default()
            }
        )
        .is_err());
        assert!(RunDecks::deal(
            &catalog,
            Character::Defect,
            7,
            DealOptions {
                claw_pack_count: 9,
                ..DealOptions::default()
            }
        )
        .is_err());

        for count in 2..=8 {
            let dealt = RunDecks::deal(
                &catalog,
                Character::Defect,
                7,
                DealOptions {
                    claw_pack_count: count,
                    ..DealOptions::default()
                },
            )
            .unwrap();
            let normal = &dealt.decks["normal"];
            assert_eq!(normal.len(), 2 + 14 * 2 + 27 + count);
            let claw_orig = normal
                .iter()
                .filter(|item| matches!(item, DeckItem::Card(c) if c.key == "BGClaw"))
                .count();
            let claw2 = normal
                .iter()
                .filter(|item| matches!(item, DeckItem::Card(c) if c.key == "BGClaw2"))
                .count();
            assert_eq!(claw_orig, 0);
            assert_eq!(claw2, count);
        }
    }

    #[test]
    fn owned_relics_and_potions_are_excluded_from_dealt_decks() {
        let catalog = load_catalog();
        let dealt = RunDecks::deal(
            &catalog,
            Character::Ironclad,
            55,
            DealOptions {
                owned_relics: vec![
                    "BoardGame:BurningBlood".to_owned(),
                    "BGAnchor".to_owned(),
                    "BGAstrolabe".to_owned(),
                ],
                owned_potions: vec!["BGBlock Potion".to_owned()],
                ..DealOptions::default()
            },
        )
        .unwrap();

        assert_eq!(dealt.decks["relic"].len(), 57);
        assert!(!dealt.decks["relic"]
            .iter()
            .any(|d| matches!(d, DeckItem::Relic(r) if r.key == "BGAnchor")));
        assert_eq!(dealt.decks["boss"].len(), 19);
        assert!(!dealt.decks["boss"]
            .iter()
            .any(|d| matches!(d, DeckItem::Relic(r) if r.key == "BGAstrolabe")));
        // Physical supply has 2 copies of BGBlock Potion, so 1 remains.
        assert_eq!(dealt.potions.len(), 28);
        assert_eq!(
            dealt
                .potions
                .iter()
                .filter(|p| p.key == "BGBlock Potion")
                .count(),
            1
        );

        // Exceeding physical potion supply errors.
        assert!(RunDecks::try_potion_deck(
            &catalog,
            55,
            &[
                "BGBlock Potion".to_owned(),
                "BGBlock Potion".to_owned(),
                "BGBlock Potion".to_owned(),
            ],
        )
        .is_err());
    }

    #[test]
    fn shuffle_normal_and_add_foreign_match_elixir_rules() {
        let catalog = load_catalog();
        let mut dealt =
            RunDecks::deal(&catalog, Character::Ironclad, 11, DealOptions::default()).unwrap();
        let before = dealt.decks["normal"].clone();
        let rng = RunDecks::shuffle_normal(&mut dealt.decks, Rng::new(77)).unwrap();
        assert_ne!(rng.state(), 77);
        assert_eq!(dealt.decks["normal"].len(), before.len());
        assert_ne!(dealt.decks["normal"], before);

        // Foreign decks: pre-populate only normal_defect (not rare_defect) -> still deals defect.
        let mut decks = dealt.decks.clone();
        decks.insert("normal_defect".to_owned(), Vec::new());
        // Pre-populate both normal_silent and rare_silent -> skips silent.
        decks.insert("normal_silent".to_owned(), Vec::new());
        decks.insert("rare_silent".to_owned(), Vec::new());

        let rng_after =
            RunDecks::add_foreign(&catalog, &mut decks, Character::Ironclad, Rng::new(500))
                .unwrap();
        // Should consume 2 next53 calls (Defect + Watcher, skipping Ironclad [own] and Silent [both present]).
        let mut expected_rng = Rng::new(500);
        let _ = expected_rng.next53();
        let _ = expected_rng.next53();
        assert_eq!(rng_after.state(), expected_rng.state());

        // Existing normal_defect was preserved by put_new semantics, while rare_defect was inserted.
        assert!(decks["normal_defect"].is_empty());
        assert_eq!(decks["rare_defect"].len(), 15);
        assert!(decks["normal_silent"].is_empty());
        assert!(decks["rare_silent"].is_empty());
        assert_eq!(decks["normal_watcher"].len(), 60);
        assert_eq!(decks["rare_watcher"].len(), 15);
        assert!(!decks.contains_key("normal_ironclad"));
    }

    #[test]
    fn coupled_normal_supply_preserves_shared_order_and_changes_with_seed() {
        fn coupled(seed: u64, mut deck: Vec<DeckItem>) -> Vec<DeckItem> {
            let mut decks = BTreeMap::from([("normal".to_owned(), std::mem::take(&mut deck))]);
            let mut context = crate::coupled_rng::CoupledRunContext::new(seed);
            let _guard = context.enter();
            RunDecks::shuffle_normal(&mut decks, Rng::new(77)).unwrap();
            decks.remove("normal").unwrap()
        }
        let catalog = load_catalog();
        let deck = RunDecks::deal(&catalog, Character::Ironclad, 11, DealOptions::default())
            .unwrap()
            .decks["normal"]
            .clone();
        let removed = deck
            .iter()
            .position(|item| {
                let key = deck_item_key(item);
                deck.iter()
                    .filter(|candidate| deck_item_key(candidate) == key)
                    .count()
                    == 1
            })
            .unwrap();
        let mut short = deck.clone();
        short.remove(removed);
        let full_result = coupled(41, deck.clone());
        let short_result = coupled(41, short);
        let short_keys = short_result.iter().map(deck_item_key).collect::<Vec<_>>();
        let full_shared = full_result
            .iter()
            .map(deck_item_key)
            .filter(|key| short_keys.contains(key))
            .collect::<Vec<_>>();
        let short_shared = short_keys
            .iter()
            .filter(|key| full_shared.contains(key))
            .cloned()
            .collect::<Vec<_>>();
        assert_eq!(full_shared, short_shared);
        assert_ne!(full_result, coupled(42, deck));
    }

    fn deck_item_key(item: &DeckItem) -> String {
        match item {
            DeckItem::Card(card) => card.key.clone(),
            DeckItem::Relic(relic) => relic.key.clone(),
            DeckItem::GoldenTicket => "golden_ticket".to_owned(),
        }
    }
}
