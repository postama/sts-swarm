//! Typed board-game content catalog deserialized from `board_game_catalog.json`.

use std::collections::BTreeMap;

use serde::Deserialize;

use crate::ast::{
    AttackRetaliation, CardBonus, CardCostSpec, CardPlayRule, Condition, DieControl, EnemyRecovery,
    EnemyRegrowth, ExpectedStruct, HitBonus, HpLossCap, OrbModifier, PowerRestriction, Quantity,
    Rule, RunItemHook, StructTag, Trigger, Tuple,
};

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
#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BoardGameCatalog {
    pub version: u32,
    pub cards: BTreeMap<String, Card>,
    pub powers: BTreeMap<String, Power>,
    pub potions: BTreeMap<String, Potion>,
    pub potion_physical_copies: Vec<String>,
    pub relics: BTreeMap<String, Relic>,
    pub relic_decks: RelicDecks,
    pub monsters: BTreeMap<String, EnemyDefinition>,
    pub encounters: BTreeMap<String, BTreeMap<String, EncounterLineup>>,
    pub enemy_pools: BTreeMap<String, EnemyPool>,
    pub encounter_decks: BTreeMap<String, EncounterDeckPool>,
    pub events: BTreeMap<String, RunEventDefinition>,
    pub event_pools: BTreeMap<String, BTreeMap<String, Vec<String>>>,
    pub neow: NeowCatalog,
    pub maps: MapsCatalog,
    pub run_decks: RunDeckPools,
}

impl BoardGameCatalog {
    /// Parses a canonical `board_game_catalog.json` payload.
    pub fn from_json(json: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(json)
    }
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(untagged)]
pub enum ResetRetention {
    Resource(String),
    Quantity(Quantity),
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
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
    pub turn_bonuses: Vec<Rule>,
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RelicDecks {
    pub shared: Vec<String>,
    pub boss: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyDefinition {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyDefinitionTag>,
    pub key: String,
    pub hp: i64,
    pub pattern: EnemyPattern,
    pub traits: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyPattern {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyPatternTag>,
    pub script: Vec<EnemyMove>,
    pub die_moves: Vec<EnemyMove>,
    pub loop_start: Option<i64>,
    pub setup: Box<Rule>,
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EnemyPool {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<EnemyPoolTag>,
    pub key: String,
    pub variants: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct EncounterDeckPool {
    pub weak: Vec<String>,
    pub strong: Vec<String>,
    pub low: Vec<String>,
    pub high: Vec<String>,
    pub elite: Vec<String>,
    pub boss: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(untagged)]
pub enum OptionEncounter {
    Kind(String),
    Explicit(Vec<String>),
}

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct NeowCatalog {
    pub pool_base: Vec<String>,
    pub pool_colorless: Vec<String>,
    pub definitions: BTreeMap<String, RunEventDefinition>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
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

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RunMap {
    #[serde(rename = "$struct")]
    pub struct_tag: StructTag<RunMapTag>,
    pub start: String,
    pub rooms: BTreeMap<String, RunMapRoom>,
    pub paths: Vec<Tuple<(String, String)>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapLayout {
    pub start: String,
    pub rooms: Vec<Tuple<(String, i64, String)>>,
    pub paths: Vec<Tuple<(String, String)>>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapTokenPools {
    pub dark: Vec<String>,
    pub light: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MapsCatalog {
    pub standard_layouts: BTreeMap<String, Vec<MapLayout>>,
    pub token_pools: MapTokenPools,
    pub ending: BTreeMap<String, RunMap>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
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
    use super::BoardGameCatalog;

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
}
