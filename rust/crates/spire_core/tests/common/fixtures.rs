#![allow(dead_code)]

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;

use serde::Deserialize;
use serde_json::Value;

pub fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
        .expect("spire_core lives under rust/crates/spire_core")
        .to_path_buf()
}

pub fn sim_fixtures_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("tests")
        .join("fixtures")
}

pub fn load_fixture_value(name: &str) -> Value {
    let path = sim_fixtures_dir().join(name);
    let raw = fs::read_to_string(&path)
        .unwrap_or_else(|err| panic!("failed to read fixture {}: {err}", path.display()));
    serde_json::from_str(&raw)
        .unwrap_or_else(|err| panic!("failed to parse fixture {}: {err}", path.display()))
}

pub fn load_fixture<T: for<'de> Deserialize<'de>>(name: &str) -> T {
    let path = sim_fixtures_dir().join(name);
    let raw = fs::read_to_string(&path)
        .unwrap_or_else(|err| panic!("failed to read fixture {}: {err}", path.display()));
    serde_json::from_str(&raw)
        .unwrap_or_else(|err| panic!("failed to deserialize fixture {}: {err}", path.display()))
}

// ============================================================================
// `sim/test/fixtures/combat.json` custom summary schema (`SPEC.md` §5.2)
// ============================================================================

#[derive(Debug, Clone, Deserialize)]
pub struct CombatFixtureSuite {
    pub schema_version: u32,
    pub classification: String,
    pub coupling: String,
    pub cases: Vec<CombatFixtureCase>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CombatFixtureCase {
    pub seed: i64,
    pub hp: i64,
    pub initial_block: Option<i64>,
    pub deck: Vec<String>,
    pub initial: CombatSnapshotSummary,
    pub steps: Vec<CombatFixtureStep>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CombatFixtureStep {
    pub action: CombatFixtureAction,
    pub after: CombatSnapshotSummary,
    #[serde(default)]
    pub rule_after_overrides: Option<BTreeMap<String, Value>>,
}

#[derive(Debug, Clone, Deserialize, PartialEq, Eq)]
#[serde(tag = "op")]
pub enum CombatFixtureAction {
    #[serde(rename = "play")]
    Play {
        copy: String,
        target: Option<String>,
    },
    #[serde(rename = "end_turn")]
    EndTurn,
}

#[derive(Debug, Clone, Deserialize)]
pub struct CombatSnapshotSummary {
    pub turn: u64,
    pub hp: i64,
    pub block: i64,
    pub energy: i64,
    pub enemy_hp: i64,
    pub enemy_block: i64,
    pub hand: Vec<String>,
    pub draw: Vec<String>,
    pub discard: Vec<String>,
    pub exhaust: Vec<String>,
    pub powers: Vec<String>,
    pub rng_state: u64,
    pub die_face: Option<i64>,
    pub die_locked: bool,
    pub winner: Option<String>,
    pub legal: Vec<CombatFixtureAction>,
}

// ============================================================================
// Additional `sim/test/fixtures/*.json` summary schemas
// ============================================================================

#[derive(Debug, Clone, Deserialize)]
pub struct ReactionsFixtureSuite {
    pub schema_version: u32,
    pub cases: Vec<ReactionsFixtureCase>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ReactionsFixtureCase {
    pub initial_block: i64,
    pub first_damage: i64,
    pub limit: Option<usize>,
    pub enemy_hp: i64,
    pub block: i64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ChoicesFixtureSuite {
    pub schema_version: u32,
    pub cases: Vec<ChoicesFixtureCase>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ChoicesFixtureCase {
    pub minimum: usize,
    pub maximum: usize,
    pub hand: Vec<String>,
    pub results: Vec<ChoicesFixtureResult>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ChoicesFixtureResult {
    pub selected: Vec<String>,
    pub hand: Vec<String>,
    pub discard: Vec<String>,
    pub exhaust: Vec<String>,
    pub energy: i64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct DieFixtureSuite {
    pub schema_version: u32,
    pub cases: Vec<DieFixtureCase>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct DieFixtureCase {
    pub seed: i64,
    pub rolls: Vec<DieFixtureRoll>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct DieFixtureRoll {
    pub face: i64,
    pub rng_state: u64,
}
