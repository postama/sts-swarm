//! Browser WebAssembly entrypoints for `spire_core`.

use std::sync::{Arc, OnceLock};

use serde::Deserialize;
use serde_json::{json, Value};
use spire_core::campaign_self_play::{play_campaign, CampaignConfig};
use spire_core::catalog::BoardGameCatalog;
use spire_core::model_observation::StaticObservationCache;
use spire_core::nn::{CampaignModel, Stw2Model};
use spire_core::rng::Rng;
use spire_core::rollout::CharacterSelection;
use spire_core::search::{DEFAULT_EXPLORATION, DEFAULT_SEARCH_DEPTH};
use spire_core::tensor::{strategic_vocab, tactical_vocab};
use spire_core::trace::campaign_playback_with_diagnostics_json;
use wasm_bindgen::prelude::*;

const BOARD_GAME_CATALOG_JSON: &str = include_str!("../../../data/board_game_catalog.json");

static CATALOG: OnceLock<Arc<BoardGameCatalog>> = OnceLock::new();

fn cached_catalog() -> Result<Arc<BoardGameCatalog>, String> {
    if let Some(catalog) = CATALOG.get() {
        return Ok(Arc::clone(catalog));
    }
    let parsed = Arc::new(
        BoardGameCatalog::from_json(BOARD_GAME_CATALOG_JSON)
            .map_err(|err| format!("failed to parse embedded board_game_catalog.json: {err}"))?,
    );
    let _ = StaticObservationCache::init_global(&parsed)?;
    let _ = CATALOG.set(Arc::clone(&parsed));
    Ok(Arc::clone(CATALOG.get().unwrap_or(&parsed)))
}

fn parse_character(name: &str) -> Result<CharacterSelection, String> {
    match name {
        "all" => Ok(CharacterSelection::All),
        "ironclad" => Ok(CharacterSelection::Ironclad),
        "silent" => Ok(CharacterSelection::Silent),
        "defect" => Ok(CharacterSelection::Defect),
        "watcher" => Ok(CharacterSelection::Watcher),
        other => Err(format!("unknown character selection: {other}")),
    }
}

#[derive(Debug, Deserialize)]
struct WasmCampaignConfig {
    seed: i64,
    simulations: usize,
    #[serde(default)]
    ascension: u8,
    #[serde(default)]
    evaluation: bool,
    #[serde(default = "default_character")]
    character: String,
    #[serde(default)]
    exploration: Option<f64>,
    #[serde(default)]
    depth: Option<usize>,
    #[serde(default)]
    max_decisions: Option<usize>,
    #[serde(default)]
    width: Option<usize>,
    #[serde(default)]
    heads: Option<usize>,
    #[serde(default)]
    layers: Option<usize>,
}

fn validate_model_against_config(
    role: &str,
    model: &Stw2Model,
    expected_vocab_size: usize,
    cfg: &WasmCampaignConfig,
) -> Result<(), String> {
    let mc = model.config();
    if mc.vocab_size != expected_vocab_size {
        return Err(format!(
            "{role} model vocab_size mismatch: got {}, expected {expected_vocab_size}",
            mc.vocab_size
        ));
    }
    if let Some(w) = cfg.width {
        if mc.width != w {
            return Err(format!(
                "{role} model width mismatch: got {}, expected {w}",
                mc.width
            ));
        }
    }
    if let Some(h) = cfg.heads {
        if mc.heads != h {
            return Err(format!(
                "{role} model heads mismatch: got {}, expected {h}",
                mc.heads
            ));
        }
    }
    if let Some(l) = cfg.layers {
        if mc.layers != l {
            return Err(format!(
                "{role} model layers mismatch: got {}, expected {l}",
                mc.layers
            ));
        }
    }
    Ok(())
}

fn default_character() -> String {
    "all".to_string()
}

/// Smoke entrypoint verifying `spire_core` SplitMix64 RNG in WebAssembly.
#[wasm_bindgen]
pub fn rng_next53(seed: i64) -> u64 {
    let mut rng = Rng::new(seed);
    rng.next53()
}

/// Warms the embedded board-game catalog and pre-normalized observation cache.
#[wasm_bindgen]
pub fn warmup_catalog() -> Result<(), JsValue> {
    cached_catalog().map(|_| ()).map_err(JsValue::from)
}

/// Runs a full Acts I–III campaign in a single WASM call using the provided `SWC2` model bytes.
///
/// Returns a JSON string `{"raw": <canonical_episode_json>, "summary": <15-field object>, "timing": ...}`.
#[wasm_bindgen]
pub fn run_campaign(config_json: &str, model_bytes: &[u8]) -> Result<String, JsValue> {
    let raw_cfg: WasmCampaignConfig = serde_json::from_str(config_json)
        .map_err(|err| JsValue::from(format!("invalid campaign config JSON: {err}")))?;
    let character = parse_character(&raw_cfg.character).map_err(JsValue::from)?;
    let catalog = cached_catalog().map_err(JsValue::from)?;
    let model = CampaignModel::from_swc2_bytes(model_bytes).map_err(JsValue::from)?;
    validate_model_against_config(
        "strategic",
        &model.strategic,
        strategic_vocab().vocab_size(),
        &raw_cfg,
    )
    .map_err(JsValue::from)?;
    validate_model_against_config(
        "tactical",
        &model.tactical,
        tactical_vocab().vocab_size(),
        &raw_cfg,
    )
    .map_err(JsValue::from)?;

    let config = CampaignConfig {
        seed: raw_cfg.seed,
        character,
        ascension: raw_cfg.ascension,
        simulations: raw_cfg.simulations,
        exploration: raw_cfg.exploration.unwrap_or(DEFAULT_EXPLORATION),
        depth: raw_cfg.depth.unwrap_or(DEFAULT_SEARCH_DEPTH),
        evaluation: raw_cfg.evaluation,
        max_decisions: raw_cfg.max_decisions,
    };

    let output = play_campaign(catalog, &model, &config).map_err(JsValue::from)?;
    let response = json!({
        "raw": output.raw_episode_json,
        "summary": output.summary.to_json_value(),
        "diagnostics": output.diagnostics.to_json_value(),
        "timing": output.timing,
    });
    serde_json::to_string(&response)
        .map_err(|err| JsValue::from(format!("failed to serialize campaign output: {err}")))
}

/// Replays recorded Strategic and Tactical action indices for Run Inspector playback.
///
/// `payload_json` matches `[strategic_indices, combat_index_lists, recorded_summary]`.
#[wasm_bindgen]
pub fn playback_campaign(
    seed: i64,
    character: &str,
    ascension: u8,
    payload_json: &str,
) -> Result<String, JsValue> {
    let char_sel = parse_character(character).map_err(JsValue::from)?;
    let catalog = cached_catalog().map_err(JsValue::from)?;

    let payload: Value = serde_json::from_str(payload_json)
        .map_err(|err| JsValue::from(format!("invalid playback payload JSON: {err}")))?;
    let items = payload
        .as_array()
        .ok_or_else(|| JsValue::from("playback payload must be a JSON array"))?;
    if items.len() < 2 {
        return Err(JsValue::from(
            "playback payload must contain [strategic_indices, combat_index_lists, ...]",
        ));
    }
    let strategic: Vec<usize> = serde_json::from_value(items[0].clone())
        .map_err(|err| JsValue::from(format!("invalid strategic indices: {err}")))?;
    let combats: Vec<Vec<usize>> = serde_json::from_value(items[1].clone())
        .map_err(|err| JsValue::from(format!("invalid combat index lists: {err}")))?;
    let recorded_summary = items.get(2).filter(|v| !v.is_null());
    let recorded_diagnostics = items.get(3).filter(|v| !v.is_null());

    let trace = campaign_playback_with_diagnostics_json(
        catalog,
        seed,
        char_sel,
        ascension,
        &strategic,
        &combats,
        recorded_summary,
        recorded_diagnostics,
    );
    serde_json::to_string(&trace)
        .map_err(|err| JsValue::from(format!("failed to serialize playback trace: {err}")))
}
