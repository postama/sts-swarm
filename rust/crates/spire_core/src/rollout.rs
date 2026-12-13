//! Deterministic campaign rollout setup and printed board-game character starter presets,
//! matching `SpireML.Character` (`ml/portable/character.ex`) and `SpireSwarm.Rollout`
//! (`swarm/lib/spire_swarm/rollout.ex`).

use std::collections::BTreeMap;
use std::sync::Arc;

use serde::{Deserialize, Serialize};

use crate::catalog::{BoardGameCatalog, Card, Catalog};
use crate::rng::Rng;
use crate::run::{BoardGameOptions, Run};
use crate::run_decks::Character;
use crate::run_items::{RunItems, RunItemsOptions};
use crate::state::State;
use crate::types::{Actor, ActorRole};

const PLAYER_ID: &str = "player";

/// Character selector for `campaign_case`: either round-robin `"all"` (by `seed % 4`)
/// or a specific character.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CharacterSelection {
    All,
    Ironclad,
    Silent,
    Defect,
    Watcher,
}

impl CharacterSelection {
    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "all" => Ok(Self::All),
            "ironclad" => Ok(Self::Ironclad),
            "silent" => Ok(Self::Silent),
            "defect" => Ok(Self::Defect),
            "watcher" => Ok(Self::Watcher),
            other => Err(format!("unknown character selection: {other}")),
        }
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::All => "all",
            Self::Ironclad => "ironclad",
            Self::Silent => "silent",
            Self::Defect => "defect",
            Self::Watcher => "watcher",
        }
    }

    /// Resolves `self` and `seed` to a concrete `Character`, matching
    /// `SpireSwarm.Rollout.campaign_character/2`.
    pub fn resolve(self, seed: i64) -> Result<Character, String> {
        match self {
            Self::All => {
                let idx = seed % 4;
                if idx < 0 {
                    return Err(format!(
                        "campaign seed must be non-negative for \"all\": {seed}"
                    ));
                }
                Ok(match idx {
                    0 => Character::Ironclad,
                    1 => Character::Silent,
                    2 => Character::Defect,
                    3 => Character::Watcher,
                    _ => unreachable!(),
                })
            }
            Self::Ironclad => Ok(Character::Ironclad),
            Self::Silent => Ok(Character::Silent),
            Self::Defect => Ok(Character::Defect),
            Self::Watcher => Ok(Character::Watcher),
        }
    }
}

impl From<Character> for CharacterSelection {
    fn from(character: Character) -> Self {
        match character {
            Character::Ironclad => Self::Ironclad,
            Character::Silent => Self::Silent,
            Character::Defect => Self::Defect,
            Character::Watcher => Self::Watcher,
        }
    }
}

/// Printed board-game solo starter loadout matching `SpireML.Character.combat_starter/1`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CharacterStarter {
    pub character: Character,
    pub max_hp: i64,
    pub copies: usize,
    pub cards: Vec<String>,
    pub relics: Vec<String>,
}

impl CharacterStarter {
    /// Returns the printed solo board-game starter loadout for `character`.
    pub fn for_character(character: Character) -> Self {
        let (max_hp, color, strikes, defends, unique, relic): (
            i64,
            &str,
            usize,
            usize,
            &[&str],
            &str,
        ) = match character {
            Character::Ironclad => (10, "R", 5, 4, &["BGBash"], "BoardGame:BurningBlood"),
            Character::Silent => (
                9,
                "G",
                5,
                5,
                &["BGNeutralize", "BGSurvivor"],
                "BGRing of the Snake",
            ),
            Character::Defect => (9, "B", 4, 4, &["BGZap", "BGDualcast"], "BGCrackedCore"),
            Character::Watcher => (
                9,
                "W",
                4,
                4,
                &["BGEruption", "BGVigilance"],
                "BoardGame:BGMiracles",
            ),
        };

        let mut cards = Vec::with_capacity(strikes + defends + unique.len());
        let strike_key = format!("BGStrike_{color}");
        let defend_key = format!("BGDefend_{color}");
        for _ in 0..strikes {
            cards.push(strike_key.clone());
        }
        for _ in 0..defends {
            cards.push(defend_key.clone());
        }
        for &u in unique {
            cards.push(u.to_owned());
        }

        Self {
            character,
            max_hp,
            copies: 1,
            cards,
            relics: vec![relic.to_owned(), "BoardGame:BGTheDieRelic".to_owned()],
        }
    }

    /// Parses a character name (`"ironclad"`, `"silent"`, `"defect"`, `"watcher"`)
    /// and returns its `CharacterStarter`.
    pub fn from_name(name: &str) -> Result<Self, String> {
        Ok(Self::for_character(Character::from_str(name)?))
    }
}

/// Result of `campaign_case`: deterministic split seeds, initialized `Run`, and policy `Rng`.
#[derive(Debug, Clone)]
pub struct CampaignCase {
    pub seed: i64,
    pub scenario_seed: i64,
    pub engine_seed: i64,
    pub policy_seed: i64,
    pub character: Character,
    pub ascension: u8,
    pub run: Run,
    pub policy_rng: Rng,
}

/// Constructs a deterministic solo board-game campaign matching
/// `SpireSwarm.Rollout.campaign_case/3` bit-for-bit.
pub fn campaign_case(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
) -> Result<CampaignCase, String> {
    let mut seed_rng = Rng::new(seed);
    let scenario_seed = seed_rng.next53() as i64;
    let engine_seed = seed_rng.next53() as i64;
    let policy_seed = seed_rng.next53() as i64;

    let resolved_character = character.resolve(seed)?;
    let starter = CharacterStarter::for_character(resolved_character);

    let (card_catalog, deck) = build_starter_deck(&catalog, &starter.cards)?;
    let mut actors = BTreeMap::new();
    actors.insert(
        PLAYER_ID.to_owned(),
        Actor::new(ActorRole::Player, starter.max_hp, starter.max_hp)?,
    );
    let player_state = State::new(actors, engine_seed)?;
    let items = RunItems::new(
        player_state,
        PLAYER_ID,
        card_catalog,
        deck,
        RunItemsOptions::default(),
    )?;

    let maps = Run::generate_maps(&catalog, scenario_seed)?;
    let run = Run::board_game(
        catalog,
        items,
        maps,
        resolved_character,
        BoardGameOptions {
            seed: engine_seed,
            ascension,
            ..BoardGameOptions::default()
        },
    )?;

    Ok(CampaignCase {
        seed,
        scenario_seed,
        engine_seed,
        policy_seed,
        character: resolved_character,
        ascension,
        run,
        policy_rng: Rng::new(policy_seed),
    })
}

fn build_starter_deck(
    catalog: &BoardGameCatalog,
    keys: &[String],
) -> Result<(Catalog, Vec<String>), String> {
    let mut definitions: BTreeMap<String, Card> = BTreeMap::new();
    for key in keys {
        if !definitions.contains_key(key) {
            let card = catalog
                .card(key)
                .ok_or_else(|| format!("unknown starter card: {key}"))?;
            definitions.insert(card.key.clone(), card.clone());
            if let Some(upgrade) = &card.upgrade {
                definitions
                    .entry(upgrade.key.clone())
                    .or_insert_with(|| (**upgrade).clone());
            }
        }
    }

    let mut copies = BTreeMap::new();
    let mut deck = Vec::with_capacity(keys.len());
    for (index, key) in keys.iter().enumerate() {
        let copy_id = format!("starting/{index}");
        copies.insert(copy_id.clone(), key.clone());
        deck.push(copy_id);
    }

    let card_catalog = Catalog::new(definitions.into_values().collect(), copies)?;
    Ok((card_catalog, deck))
}
