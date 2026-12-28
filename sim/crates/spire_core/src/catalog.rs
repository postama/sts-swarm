//! Typed board-game content catalog deserialized from `board_game_catalog.json`
//! and runtime `Catalog` card registry matching `Spire.Catalog`.

use std::collections::{BTreeMap, BTreeSet};
use std::ops::{Deref, DerefMut};
use std::sync::Arc;

use serde::{Deserialize, Deserializer, Serialize, Serializer};

use crate::ast::{
    AttackRetaliation, CardBonus, CardCostSpec, CardPlayRule, CardRef, Condition, DieControl,
    EnemyRecovery, EnemyRegrowth, ExpectedStruct, HitBonus, HpLossCap, OrbModifier,
    PowerRestriction, Quantity, QuantityExpr, Rule, RunItemHook, StructTag, Target, Trigger, Tuple,
};
use crate::state::State;

macro_rules! catalog_tag {
    ($name:ident, $elixir:literal) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq)]
        pub struct $name;
        impl ExpectedStruct for $name {
            const NAME: &'static str = $elixir;
        }
    };
}

catalog_tag!(CardTag, "Spire.Card");
catalog_tag!(PowerTag, "Spire.Power");
catalog_tag!(PotionTag, "Spire.Potion");
catalog_tag!(RelicTag, "Spire.Relic");
catalog_tag!(EnemyDefinitionTag, "Spire.EnemyDefinition");
catalog_tag!(EnemyPatternTag, "Spire.EnemyPattern");
catalog_tag!(EnemyMoveTag, "Spire.EnemyMove");
catalog_tag!(EncounterLineupTag, "Spire.EncounterLineup");
catalog_tag!(EncounterRewardTag, "Spire.EncounterReward");
catalog_tag!(EnemyPoolTag, "Spire.EnemyPool");
catalog_tag!(RunEventDefinitionTag, "Spire.RunEventDefinition");
catalog_tag!(RunEventOptionTag, "Spire.RunEventDefinition.Option");
catalog_tag!(RunEventRuleTag, "Spire.RunEventDefinition.Rule");
catalog_tag!(RunMapTag, "Spire.RunMap");
catalog_tag!(RunMapRoomTag, "Spire.RunMap.Room");

/// Complete canonical board-game content catalog.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BoardGameCatalog {
    pub(crate) version: u32,
    pub(crate) cards: BTreeMap<String, Card>,
    pub(crate) powers: BTreeMap<String, Power>,
    pub(crate) potions: BTreeMap<String, Potion>,
    pub(crate) potion_physical_copies: Vec<String>,
    pub(crate) relics: BTreeMap<String, Relic>,
    pub(crate) relic_decks: RelicDecks,
    pub(crate) monsters: BTreeMap<String, EnemyDefinition>,
    pub(crate) encounters: BTreeMap<String, BTreeMap<String, EncounterLineup>>,
    pub(crate) enemy_pools: BTreeMap<String, EnemyPool>,
    pub(crate) encounter_decks: BTreeMap<String, EncounterDeckPool>,
    pub(crate) events: BTreeMap<String, RunEventDefinition>,
    pub(crate) event_pools: BTreeMap<String, BTreeMap<String, Vec<String>>>,
    pub(crate) neow: NeowCatalog,
    pub(crate) maps: MapsCatalog,
    pub(crate) run_decks: RunDeckPools,
}

impl BoardGameCatalog {
    /// Parses a canonical `board_game_catalog.json` payload.
    pub fn from_json(json: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(json)
    }

    pub(crate) fn card(&self, key: &str) -> Option<&Card> {
        self.cards.get(key)
    }

    pub(crate) fn potion(&self, key: &str) -> Option<&Potion> {
        self.potions.get(key)
    }

    pub(crate) fn relic(&self, key: &str) -> Option<&Relic> {
        self.relics.get(key)
    }

    pub(crate) fn monster(&self, key: &str) -> Option<&EnemyDefinition> {
        self.monsters.get(key)
    }
}

/// Reference-counted card definition map so `Catalog::clone()` (and `Combat::clone()`)
/// is O(1) rather than deep-cloning every `Card` AST.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct SharedCardDefs(Arc<BTreeMap<String, Card>>);

impl SharedCardDefs {
    pub fn new(map: BTreeMap<String, Card>) -> Self {
        Self(Arc::new(map))
    }

    pub fn make_mut(&mut self) -> &mut BTreeMap<String, Card> {
        Arc::make_mut(&mut self.0)
    }
}

impl Deref for SharedCardDefs {
    type Target = BTreeMap<String, Card>;

    #[inline]
    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl DerefMut for SharedCardDefs {
    #[inline]
    fn deref_mut(&mut self) -> &mut Self::Target {
        Arc::make_mut(&mut self.0)
    }
}

impl<'a> IntoIterator for &'a SharedCardDefs {
    type Item = (&'a String, &'a Card);
    type IntoIter = std::collections::btree_map::Iter<'a, String, Card>;

    fn into_iter(self) -> Self::IntoIter {
        self.0.iter()
    }
}

impl Serialize for SharedCardDefs {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        self.0.as_ref().serialize(serializer)
    }
}

impl<'de> Deserialize<'de> for SharedCardDefs {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        BTreeMap::<String, Card>::deserialize(deserializer).map(Self::new)
    }
}

/// Runtime card definition registry and physical-copy mapping (`Spire.Catalog`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Catalog {
    pub definitions: SharedCardDefs,
    pub copies: BTreeMap<String, String>,
}

impl Catalog {
    pub fn new(definitions: Vec<Card>, copies: BTreeMap<String, String>) -> Result<Self, String> {
        let mut registry = BTreeMap::new();
        for card in definitions {
            Self::validate_card(&card)?;
            if registry.contains_key(&card.key) {
                return Err("duplicate card definition".to_owned());
            }
            registry.insert(card.key.clone(), card);
        }

        for card in registry.values() {
            if let Some(upgrade) = &card.upgrade {
                if let Some(existing) = registry.get(&upgrade.key) {
                    if existing != upgrade.as_ref() {
                        return Err("registered upgrade differs from its definition".to_owned());
                    }
                }
            }
        }

        for (copy, key) in &copies {
            if copy.is_empty() || !registry.contains_key(key) {
                return Err("unknown definition or invalid physical-copy ID".to_owned());
            }
        }

        Ok(Self {
            definitions: SharedCardDefs::new(registry),
            copies,
        })
    }

    pub fn card(&self, copy: &str) -> Result<&Card, String> {
        let key = self
            .copies
            .get(copy)
            .ok_or_else(|| format!("unknown physical card copy: {copy}"))?;
        self.definitions
            .get(key)
            .ok_or_else(|| format!("unknown card definition: {key}"))
    }

    /// Resolves a state-local instance before falling back to the immutable catalog.
    pub fn card_in_state<'a>(&'a self, state: &'a State, copy: &str) -> Result<&'a Card, String> {
        if let Some(card) = state.card_instances.get(copy) {
            if self.copies.contains_key(copy) {
                return Err("local card instance shadows a catalog copy".to_owned());
            }
            Ok(card)
        } else {
            self.card(copy)
        }
    }

    pub fn put_instance(&self, state: &mut State, copy: String, card: Card) -> Result<(), String> {
        if self.copies.contains_key(&copy) || state.card_instances.contains_key(&copy) {
            return Err("card instance ID is already registered".to_owned());
        }
        Self::validate_card(&card)?;
        state.card_instances.insert(copy, card);
        Ok(())
    }

    /// Allocates a deterministic, collision-free `@instance/<n>` ID without advancing RNG.
    pub fn instantiate(&self, state: &mut State, card: Card) -> Result<String, String> {
        Self::validate_instances(state, Some(self))?;
        let mut index = state.next_card_instance;
        loop {
            let copy = format!("@instance/{index}");
            if !self.copies.contains_key(&copy) && !state.card_instances.contains_key(&copy) {
                self.put_instance(state, copy.clone(), card)?;
                state.next_card_instance = index + 1;
                return Ok(copy);
            }
            index += 1;
        }
    }

    pub fn validate_instances(state: &State, catalog: Option<&Catalog>) -> Result<(), String> {
        if state.next_card_instance <= 0 {
            return Err("invalid local card instance storage".to_owned());
        }
        for (copy, card) in &state.card_instances {
            if copy.is_empty() {
                return Err("invalid card instance ID".to_owned());
            }
            if let Some(cat) = catalog {
                if cat.copies.contains_key(copy) {
                    return Err("local card instance shadows a catalog copy".to_owned());
                }
            }
            Self::validate_card(card)?;
        }
        Ok(())
    }

    pub fn validate_card(card: &Card) -> Result<(), String> {
        if card.key.is_empty() {
            return Err("invalid card key".to_owned());
        }
        if let Some(printed) = &card.printed_cost {
            let valid = match printed {
                CardCostSpec::Fixed(q) => {
                    q.unit == "energy" && matches!(q.expression, QuantityExpr::Literal(n) if n >= 0)
                }
                CardCostSpec::XCost(c) => {
                    !c.waived
                        && c.minimum.unit == "energy"
                        && matches!(c.minimum.expression, QuantityExpr::Literal(n) if n >= 0)
                }
            };
            if !valid {
                return Err("invalid card printed_cost".to_owned());
            }
        }
        if !matches!(
            card.kind.as_str(),
            "attack" | "skill" | "power" | "status" | "curse"
        ) || !matches!(card.target.as_str(), "none" | "enemy")
            || !matches!(
                card.destination.as_str(),
                "discard" | "exhaust" | "powers" | "draw"
            )
            || !matches!(card.unplayable_destination.as_str(), "discard" | "exhaust")
            || !matches!(card.exhaust_destination.as_str(), "exhaust" | "supply")
            || (card.kind == "power") != (card.destination == "powers")
        {
            return Err("invalid card definition".to_owned());
        }
        if let Some(rarity) = &card.rarity {
            if !matches!(
                rarity.as_str(),
                "basic" | "common" | "uncommon" | "rare" | "special" | "curse"
            ) {
                return Err("invalid card rarity".to_owned());
            }
        }
        if let Some(ch) = &card.character {
            if !matches!(ch.as_str(), "ironclad" | "silent" | "defect" | "watcher") {
                return Err("invalid card character".to_owned());
            }
        }
        let mut sorted_tags = card.tags.clone();
        sorted_tags.sort();
        sorted_tags.dedup();
        if sorted_tags != card.tags {
            return Err("card tags must be sorted and unique".to_owned());
        }
        let allowed_tags: BTreeSet<&str> = [
            "starter_strike",
            "claw_2",
            "starter_defend",
            "board_game_status",
            "shared_status_supply",
            "shiv",
        ]
        .into_iter()
        .collect();
        if !card.tags.iter().all(|t| allowed_tags.contains(t.as_str())) {
            return Err("invalid card tag".to_owned());
        }
        if let Some(upgrade) = &card.upgrade {
            if upgrade.key == card.key || upgrade.upgrade.is_some() {
                return Err("invalid card upgrade".to_owned());
            }
            Self::validate_card(upgrade)?;
        }
        for trigger in &card.intrinsic {
            if !matches!(
                trigger.event.as_str(),
                "card_drawn"
                    | "card_exhausted"
                    | "manual_card_discarded"
                    | "card_turn_end"
                    | "scry_discarded"
            ) || trigger.actor != Some(Target::Binding("self".to_owned()))
                || trigger.card != Some(CardRef::Binding("source".to_owned()))
            {
                return Err("intrinsic abilities must watch their own copy".to_owned());
            }
        }
        Ok(())
    }

    pub fn upgrade_copy(&mut self, copy: &str) -> Result<(), String> {
        let upgraded = self
            .card(copy)?
            .upgrade
            .as_ref()
            .ok_or_else(|| "card has no further upgrade".to_owned())?
            .as_ref()
            .clone();
        if self.definitions.get(&upgraded.key) != Some(&upgraded) {
            return Err("upgrade definition is not registered".to_owned());
        }
        self.copies.insert(copy.to_owned(), upgraded.key);
        Ok(())
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Card {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<CardTag>,
    pub key: String,
    pub cost: CardCostSpec,
    pub printed_cost: Option<CardCostSpec>,
    pub kind: String,
    pub body: Box<Rule>,
    pub upgrade: Option<Box<Card>>,
    pub rarity: Option<String>,
    pub character: Option<String>,
    pub on_scry_discard: Option<Box<Rule>>,
    pub on_draw: Option<Box<Rule>>,
    pub on_master_deck_remove: Option<Box<Rule>>,
    pub target: String,
    pub destination: String,
    pub playable: bool,
    pub copyable: bool,
    pub replayable: bool,
    pub copyable_by_history: bool,
    pub unplayable_destination: String,
    pub play_condition: Condition,
    pub retain: bool,
    pub ethereal: bool,
    pub exhaust_destination: String,
    pub intrinsic: Vec<Trigger>,
    pub tags: Vec<String>,
    pub contains_strike: bool,
    pub recoverable_from_exhaust: bool,
    pub purgeable: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ResetRetention {
    Resource(String),
    Quantity(Quantity),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Power {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<PowerTag>,
    pub key: String,
    pub triggers: Vec<Trigger>,
    pub max_stacks: Option<i64>,
    pub card_rules: Vec<CardPlayRule>,
    pub card_bonuses: Vec<CardBonus>,
    pub hit_bonuses: Vec<HitBonus>,
    pub orb_modifiers: Vec<OrbModifier>,
    pub card_block_bonus: Option<Quantity>,
    pub active: Option<Trigger>,
    pub hp_loss_cap: Option<HpLossCap>,
    pub hp_floor: Option<Quantity>,
    pub incoming_hit_cap: Option<Quantity>,
    pub outgoing_damage_cap: Option<Quantity>,
    pub incoming_hit_bonus: Option<Quantity>,
    pub block_after_damage: Option<Quantity>,
    pub reset_retention: Vec<ResetRetention>,
    pub turn_bonuses: Vec<Quantity>,
    pub blocked_gains: Vec<String>,
    pub skip_end_turn_discard: bool,
    pub lethal_revival: Option<Quantity>,
    pub stacking: String,
    pub trigger_resolution: String,
    pub duration: String,
    pub expiry: Option<Box<Rule>>,
    pub death_arrival: Vec<Rule>,
    pub enemy_recovery: Option<EnemyRecovery>,
    pub regrowth: Option<EnemyRegrowth>,
    pub escape_gold_cost: Option<Quantity>,
    pub attack_retaliation: Option<AttackRetaliation>,
    pub facing_role: Option<String>,
    pub restriction: Option<PowerRestriction>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Potion {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<PotionTag>,
    pub key: String,
    pub body: Option<Box<Rule>>,
    pub lethal_revival: Option<Quantity>,
    pub die_control: Option<DieControl>,
    pub price: Option<Quantity>,
    pub outside_combat: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Relic {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RelicTag>,
    pub key: String,
    pub abilities: Power,
    pub die_control: Option<DieControl>,
    pub orb_board: Option<String>,
    pub stored_resource: Option<String>,
    pub price: Option<Quantity>,
    pub charges: Option<Quantity>,
    pub consume_on: Option<String>,
    pub payment: bool,
    pub run_hooks: Vec<RunItemHook>,
    pub inventory_marker: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RelicDecks {
    pub shared: Vec<String>,
    pub boss: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyDefinition {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyDefinitionTag>,
    pub key: String,
    pub hp: i64,
    pub pattern: EnemyPattern,
    pub traits: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyPattern {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyPatternTag>,
    pub script: Vec<EnemyMove>,
    pub die_moves: Vec<EnemyMove>,
    pub loop_start: Option<i64>,
    pub setup: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyMove {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyMoveTag>,
    pub body: Box<Rule>,
    pub next_index: Option<i64>,
    pub facing: Option<Box<Rule>>,
    pub sleep_until: Option<Condition>,
    pub faces: Vec<i64>,
    pub intent: Box<Rule>,
    pub branches: Vec<Tuple<(Condition, i64)>>,
    pub acts_last: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EncounterReward {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EncounterRewardTag>,
    pub key: String,
    pub gold: i64,
    pub potion: bool,
    pub relic: bool,
    pub upgrade: bool,
    pub card_reward: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EncounterLineup {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EncounterLineupTag>,
    pub key: String,
    pub slots: Vec<Tuple<(String, i64, Option<String>)>>,
    pub reward: EncounterReward,
    pub bosses: Vec<i64>,
    pub ascension: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyPool {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyPoolTag>,
    pub key: String,
    pub variants: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EncounterDeckPool {
    pub weak: Vec<String>,
    pub strong: Vec<String>,
    pub low: Vec<String>,
    pub high: Vec<String>,
    pub elite: Vec<String>,
    pub boss: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum OptionEncounter {
    Kind(String),
    Explicit(Vec<String>),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunEventRule {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunEventRuleTag>,
    pub op: String,
    pub amount: Quantity,
    pub card_tag: Option<String>,
    pub card_rarity: Option<String>,
    pub die_success: Option<bool>,
    pub relic: Option<String>,
    pub character: Option<String>,
    pub rarities: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunEventOption {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunEventOptionTag>,
    pub key: String,
    pub effects: Vec<RunEventRule>,
    pub next_stage: Option<String>,
    pub required_relic: Option<String>,
    pub required_potion: Option<String>,
    pub die_success: Option<bool>,
    pub revealed_card_slot: Option<i64>,
    pub encounter: Option<OptionEncounter>,
    pub combat_reward: Option<EncounterReward>,
    pub excluded_character: Option<String>,
    pub stage: String,
    pub min_gold: i64,
    pub min_transforms: i64,
    pub min_upgrades: i64,
    pub min_cards: i64,
    pub min_relics: i64,
    pub min_potions: i64,
    pub die_faces: Vec<i64>,
    pub no_removable_revealed: bool,
    pub encounter_room: bool,
    pub opens_shop: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunEventDefinition {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunEventDefinitionTag>,
    pub key: String,
    pub options: Vec<RunEventOption>,
    pub first_skip_option: Option<String>,
    pub reveal_cards: i64,
    pub select_relic: Option<String>,
    pub locks_relic_activation: bool,
    pub first_floor_skip: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NeowCatalog {
    pub pool_base: Vec<String>,
    pub pool_colorless: Vec<String>,
    pub definitions: BTreeMap<String, RunEventDefinition>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunMapRoom {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunMapRoomTag>,
    pub key: String,
    pub row: i64,
    pub kind: String,
    pub token_back: Option<String>,
    pub token: bool,
    pub burning: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunMap {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunMapTag>,
    pub start: String,
    pub rooms: BTreeMap<String, RunMapRoom>,
    pub paths: Vec<Tuple<(String, String)>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapLayout {
    pub start: String,
    pub rooms: Vec<Tuple<(String, i64, String)>>,
    pub paths: Vec<Tuple<(String, String)>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapTokenPools {
    pub dark: Vec<String>,
    pub light: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapsCatalog {
    pub standard_layouts: BTreeMap<String, Vec<MapLayout>>,
    pub token_pools: MapTokenPools,
    pub ending: BTreeMap<String, RunMap>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunDeckPools {
    pub common: BTreeMap<String, Vec<String>>,
    pub uncommon: BTreeMap<String, Vec<String>>,
    pub rare: BTreeMap<String, Vec<String>>,
    pub colorless: Vec<String>,
    pub curse: Vec<String>,
}

#[cfg(test)]
mod tests {
    use super::{BoardGameCatalog, Catalog};
    use crate::state::State;
    use crate::types::{Actor, ActorRole};
    use std::collections::BTreeMap;

    #[test]
    fn loads_entire_exported_board_game_catalog_with_strict_schema() {
        let json = include_str!("../../../data/board_game_catalog.json");
        let catalog = BoardGameCatalog::from_json(json)
            .expect("board_game_catalog.json must deserialize cleanly into typed Rust AST");

        assert_eq!(catalog.version, 1);
        assert_eq!(catalog.cards.len(), 576);
        assert_eq!(catalog.powers.len(), 97);
        assert_eq!(catalog.potions.len(), 21);
        assert_eq!(catalog.potion_physical_copies.len(), 29);
        assert_eq!(catalog.relics.len(), 89);
        assert_eq!(catalog.monsters.len(), 140);
        assert_eq!(catalog.encounters.len(), 64);
        assert_eq!(catalog.enemy_pools.len(), 6);
        assert_eq!(catalog.events.len(), 41);
        assert_eq!(catalog.neow.pool_colorless.len(), 20);
        assert_eq!(catalog.neow.definitions.len(), 20);
        assert_eq!(catalog.maps.ending.len(), 14);
        assert_eq!(catalog.maps.standard_layouts["exordium"].len(), 2);
        assert_eq!(catalog.maps.standard_layouts["city"].len(), 1);
        assert_eq!(catalog.maps.standard_layouts["beyond"].len(), 1);

        let strike = &catalog.cards["BGStrike_R"];
        assert_eq!(strike.kind, "attack");
        assert!(strike.upgrade.is_some());
        assert!(catalog.relics.contains_key("BoardGame:BurningBlood"));
        assert!(catalog.monsters.contains_key("BGAwakenedOne_a10"));
    }

    #[test]
    fn runtime_catalog_instantiate_and_upgrade() {
        let bg = BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
            .unwrap();
        let strike = bg.cards["BGStrike_R"].clone();
        let strike_up = strike.upgrade.as_ref().unwrap().as_ref().clone();

        let mut copies = BTreeMap::new();
        copies.insert("c1".to_owned(), strike.key.clone());
        let mut catalog = Catalog::new(vec![strike.clone(), strike_up.clone()], copies).unwrap();

        assert_eq!(catalog.card("c1").unwrap().key, "BGStrike_R");
        catalog.upgrade_copy("c1").unwrap();
        assert_eq!(catalog.card("c1").unwrap().key, strike_up.key);

        let mut actors = BTreeMap::new();
        actors.insert(
            "p".to_owned(),
            Actor::new(ActorRole::Player, 10, 10).unwrap(),
        );
        let mut state = State::new(actors, 0).unwrap();
        let inst_id = catalog.instantiate(&mut state, strike.clone()).unwrap();
        assert_eq!(inst_id, "@instance/1");
        assert_eq!(state.next_card_instance, 2);
        assert_eq!(catalog.card_in_state(&state, &inst_id).unwrap(), &strike);
        Catalog::validate_instances(&state, Some(&catalog)).unwrap();
    }
}
