//! Physical solo encounter and boss pools by Act
//! (`Spire.RunEncounterDeck` + `Spire.Content.BoardGame.Encounters`).

use serde::{Deserialize, Serialize};

use crate::catalog::{BoardGameCatalog, EncounterLineup};
use crate::rng::Rng;
use crate::run_map::ActRegion;

/// Encounter deck slot category (`:first` | `:combat` | `:elite` | `:boss`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EncounterCategory {
    First,
    Combat,
    Elite,
    Boss,
}

impl EncounterCategory {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::First => "first",
            Self::Combat => "combat",
            Self::Elite => "elite",
            Self::Boss => "boss",
        }
    }

    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "first" => Ok(Self::First),
            "combat" => Ok(Self::Combat),
            "elite" => Ok(Self::Elite),
            "boss" => Ok(Self::Boss),
            other => Err(format!("unknown encounter category: {other}")),
        }
    }
}

/// Dealt encounter stacks for a single Act (`Spire.RunEncounterDeck`).
#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
pub struct RunEncounterDeck {
    pub first: Vec<String>,
    pub combat: Vec<String>,
    pub elite: Vec<String>,
    pub boss: Vec<String>,
}

impl RunEncounterDeck {
    /// Deals encounter decks for `region` at `ascension` (`Spire.RunEncounterDeck.deal/3`).
    pub fn deal(
        catalog: &BoardGameCatalog,
        region: ActRegion,
        ascension: i64,
        mut rng: Rng,
    ) -> Result<(Self, Rng), String> {
        if !(0..=13).contains(&ascension) {
            return Err(format!("invalid ascension level: {ascension}"));
        }

        if region == ActRegion::Ending {
            let elite = if ascension >= 11 {
                vec!["BoardGame:Shield and Spear".to_owned()]
            } else {
                Vec::new()
            };
            return Ok((
                Self {
                    first: Vec::new(),
                    combat: Vec::new(),
                    elite,
                    boss: vec!["BoardGame:The Heart".to_owned()],
                },
                rng,
            ));
        }

        let pool = catalog
            .encounter_decks
            .get(region.as_str())
            .ok_or_else(|| format!("missing encounter deck pool for {}", region.as_str()))?;

        let mut first = pool.weak.clone();
        rng.shuffle(&mut first);

        let extra = if ascension >= 7 {
            &pool.high
        } else {
            &pool.low
        };
        let mut combat = Vec::with_capacity(pool.strong.len() + extra.len());
        combat.extend(pool.strong.iter().cloned());
        combat.extend(extra.iter().cloned());
        rng.shuffle(&mut combat);

        let mut elite = pool.elite.clone();
        rng.shuffle(&mut elite);

        let mut boss = pool.boss.clone();
        rng.shuffle(&mut boss);

        Ok((
            Self {
                first,
                combat,
                elite,
                boss,
            },
            rng,
        ))
    }

    /// Draws the next encounter key. For `Combat`, draws from `first` while non-empty, else `combat`.
    pub fn draw(&mut self, category: EncounterCategory) -> Option<String> {
        match category {
            EncounterCategory::First => pop_front(&mut self.first),
            EncounterCategory::Combat => {
                if !self.first.is_empty() {
                    pop_front(&mut self.first)
                } else {
                    pop_front(&mut self.combat)
                }
            }
            EncounterCategory::Elite => pop_front(&mut self.elite),
            EncounterCategory::Boss => pop_front(&mut self.boss),
        }
    }

    /// Draws strictly from the specified deck category without `Combat -> First` fallback.
    pub fn draw_exact(&mut self, category: EncounterCategory) -> Option<String> {
        match category {
            EncounterCategory::First => pop_front(&mut self.first),
            EncounterCategory::Combat => pop_front(&mut self.combat),
            EncounterCategory::Elite => pop_front(&mut self.elite),
            EncounterCategory::Boss => pop_front(&mut self.boss),
        }
    }

    /// Appends an encounter key back to the bottom of the given category stack.
    pub fn push_back(&mut self, category: EncounterCategory, key: String) {
        match category {
            EncounterCategory::First => self.first.push(key),
            EncounterCategory::Combat => self.combat.push(key),
            EncounterCategory::Elite => self.elite.push(key),
            EncounterCategory::Boss => self.boss.push(key),
        }
    }

    /// Peeks at the next encounter key. For `Combat`, inspects `first` while non-empty, else `combat`.
    pub fn peek(&self, category: EncounterCategory) -> Option<&str> {
        match category {
            EncounterCategory::First => self.first.first().map(String::as_str),
            EncounterCategory::Combat => self
                .first
                .first()
                .or_else(|| self.combat.first())
                .map(String::as_str),
            EncounterCategory::Elite => self.elite.first().map(String::as_str),
            EncounterCategory::Boss => self.boss.first().map(String::as_str),
        }
    }

    /// Peeks strictly at the head of the given category stack.
    pub fn peek_exact(&self, category: EncounterCategory) -> Option<&str> {
        match category {
            EncounterCategory::First => self.first.first().map(String::as_str),
            EncounterCategory::Combat => self.combat.first().map(String::as_str),
            EncounterCategory::Elite => self.elite.first().map(String::as_str),
            EncounterCategory::Boss => self.boss.first().map(String::as_str),
        }
    }

    /// Removes all entries matching `key` from `category`, returning `true` if any were removed.
    pub fn remove(&mut self, category: EncounterCategory, key: &str) -> bool {
        let list = match category {
            EncounterCategory::First => &mut self.first,
            EncounterCategory::Combat => &mut self.combat,
            EncounterCategory::Elite => &mut self.elite,
            EncounterCategory::Boss => &mut self.boss,
        };
        let before = list.len();
        list.retain(|entry| entry != key);
        list.len() < before
    }

    /// Returns whether `category` has no remaining encounters (`Combat` checks `first` and `combat`).
    pub fn empty(&self, category: EncounterCategory) -> bool {
        match category {
            EncounterCategory::First => self.first.is_empty(),
            EncounterCategory::Combat => self.first.is_empty() && self.combat.is_empty(),
            EncounterCategory::Elite => self.elite.is_empty(),
            EncounterCategory::Boss => self.boss.is_empty(),
        }
    }

    /// Returns whether the exact category stack is empty.
    pub fn empty_exact(&self, category: EncounterCategory) -> bool {
        match category {
            EncounterCategory::First => self.first.is_empty(),
            EncounterCategory::Combat => self.combat.is_empty(),
            EncounterCategory::Elite => self.elite.is_empty(),
            EncounterCategory::Boss => self.boss.is_empty(),
        }
    }

    /// Looks up the pre-resolved `EncounterLineup` for `key` at `ascension` (`Encounters.fetch!/2`).
    pub fn fetch_encounter<'a>(
        catalog: &'a BoardGameCatalog,
        key: &str,
        ascension: i64,
    ) -> Result<&'a EncounterLineup, String> {
        if !(0..=13).contains(&ascension) {
            return Err(format!("invalid ascension level: {ascension}"));
        }
        let by_asc = catalog
            .encounters
            .get(key)
            .ok_or_else(|| format!("unknown encounter key: {key}"))?;
        by_asc
            .get(&ascension.to_string())
            .ok_or_else(|| format!("missing ascension {ascension} variant for {key}"))
    }
}

fn pop_front(list: &mut Vec<String>) -> Option<String> {
    if list.is_empty() {
        None
    } else {
        Some(list.remove(0))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn load_catalog() -> BoardGameCatalog {
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap()
    }

    #[test]
    fn deals_encounters_for_all_regions_and_ascension_rules() {
        let catalog = load_catalog();

        // Exordium A0 vs A7+
        let (ex_a0, rng0) =
            RunEncounterDeck::deal(&catalog, ActRegion::Exordium, 0, Rng::new(42)).unwrap();
        let (ex_a7, rng7) =
            RunEncounterDeck::deal(&catalog, ActRegion::Exordium, 7, Rng::new(42)).unwrap();
        assert_eq!(ex_a0.first.len(), 4);
        assert_eq!(ex_a0.combat.len(), 12);
        assert_eq!(ex_a0.elite.len(), 3);
        assert_eq!(ex_a0.boss.len(), 3);
        assert_eq!(rng0.state(), rng7.state());
        assert!(ex_a0
            .combat
            .contains(&"BoardGame:Jaw Worm (Medium)".to_owned()));
        assert!(!ex_a0
            .combat
            .contains(&"BoardGame:A7 Jaw Worm and Spike Slime".to_owned()));
        assert!(ex_a7
            .combat
            .contains(&"BoardGame:A7 Jaw Worm and Spike Slime".to_owned()));
        assert!(!ex_a7
            .combat
            .contains(&"BoardGame:Jaw Worm (Medium)".to_owned()));

        // City & Beyond have empty `first` and 12 combat (10 strong + 2 low/high).
        let (city, _) = RunEncounterDeck::deal(&catalog, ActRegion::City, 7, Rng::new(11)).unwrap();
        assert!(city.first.is_empty());
        assert_eq!(city.combat.len(), 12);
        assert_eq!(city.elite.len(), 3);
        assert_eq!(city.boss.len(), 3);

        let (beyond, _) =
            RunEncounterDeck::deal(&catalog, ActRegion::Beyond, 13, Rng::new(11)).unwrap();
        assert!(beyond.first.is_empty());
        assert_eq!(beyond.combat.len(), 10);
        assert_eq!(beyond.elite.len(), 3);
        assert_eq!(beyond.boss.len(), 3);

        // Ending does not touch RNG and toggles Shield and Spear at A11+.
        let (end_a10, rng_e10) =
            RunEncounterDeck::deal(&catalog, ActRegion::Ending, 10, Rng::new(999)).unwrap();
        assert_eq!(rng_e10.state(), 999);
        assert!(end_a10.first.is_empty());
        assert!(end_a10.combat.is_empty());
        assert!(end_a10.elite.is_empty());
        assert_eq!(end_a10.boss, vec!["BoardGame:The Heart"]);

        let (end_a11, rng_e11) =
            RunEncounterDeck::deal(&catalog, ActRegion::Ending, 11, Rng::new(999)).unwrap();
        assert_eq!(rng_e11.state(), 999);
        assert_eq!(end_a11.elite, vec!["BoardGame:Shield and Spear"]);
        assert_eq!(end_a11.boss, vec!["BoardGame:The Heart"]);
    }

    #[test]
    fn draw_peek_remove_and_fetch_work_as_specified() {
        let catalog = load_catalog();
        let (mut deck, _) =
            RunEncounterDeck::deal(&catalog, ActRegion::Exordium, 0, Rng::new(1)).unwrap();

        let first_peek = deck.peek(EncounterCategory::Combat).unwrap().to_owned();
        assert_eq!(
            deck.peek(EncounterCategory::First),
            Some(first_peek.as_str())
        );
        assert_eq!(deck.draw(EncounterCategory::Combat), Some(first_peek));
        assert_eq!(deck.first.len(), 3);

        // Exhaust remaining `first`, then `draw(Combat)` falls back to `combat`.
        for _ in 0..3 {
            assert!(deck.draw(EncounterCategory::Combat).is_some());
        }
        assert!(deck.empty(EncounterCategory::First));
        assert!(!deck.empty(EncounterCategory::Combat));
        let next_combat = deck.peek(EncounterCategory::Combat).unwrap().to_owned();
        assert_eq!(deck.draw(EncounterCategory::Combat), Some(next_combat));

        // Remove boss key (A13 Beyond second-boss exclusion).
        let boss0 = deck.boss[0].clone();
        assert!(deck.remove(EncounterCategory::Boss, &boss0));
        assert!(!deck.remove(EncounterCategory::Boss, &boss0));
        assert_eq!(deck.boss.len(), 2);

        // Fetch encounter across all ascensions.
        let heart_a10 =
            RunEncounterDeck::fetch_encounter(&catalog, "BoardGame:The Heart", 10).unwrap();
        let heart_a11 =
            RunEncounterDeck::fetch_encounter(&catalog, "BoardGame:The Heart", 11).unwrap();
        assert_eq!(heart_a10.slots[0].items.0, "BGCorruptHeart");
        assert_eq!(heart_a11.slots[0].items.0, "BGCorruptHeart_a11");
    }
}
