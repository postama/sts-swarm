//! Single-call full-run campaign self-play and canonical episode JSON encoding,
//! matching `SpireSwarm.CampaignSelfPlay` (`swarm/lib/spire_swarm/campaign_self_play.ex`)
//! and consumed by `swarm/web/campaign_experience.mjs` and `swarm/web/train_worker.mjs`.

use std::sync::Arc;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::catalog::{BoardGameCatalog, Potion};
use crate::experience::TokenDictionary;
use crate::features::{
    prepare_combat_fast_frame, prepare_combat_frame_direct, prepare_position_frame,
};
use crate::model_observation::{canonical_json, CombatActionRef, StaticObservationCache};
use crate::nn::{CampaignModel, FastInferenceContext};
use crate::policy::{self, PolicyMode, PolicySelection};
use crate::position::{ActionPreview, PositionFrame};
use crate::rng::Rng;
use crate::rollout::{campaign_case, CharacterSelection};
use crate::run_features::prepare_run_frame;
use crate::run_map::ActRegion;
use crate::runner::{
    replay_actions, run_campaign_loop, CampaignDriver, CampaignRunResult, RolloutDiagnostics,
    RunStatus, RunnerConfig, StrategicFrame, DEFAULT_COMBAT_LIMIT, DEFAULT_DECISION_LIMIT,
};
use crate::search::{SearchConfig, SearchGuideOutput, DEFAULT_EXPLORATION, DEFAULT_SEARCH_DEPTH};
use crate::tensor::{strategic_vocab, tactical_vocab};

/// Configuration for [`play_campaign`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CampaignConfig {
    pub seed: i64,
    pub character: CharacterSelection,
    pub ascension: u8,
    pub simulations: usize,
    pub exploration: f64,
    pub depth: usize,
    pub evaluation: bool,
    pub max_decisions: Option<usize>,
}

impl CampaignConfig {
    /// Creates a default training campaign configuration for `seed`.
    pub fn new(seed: i64) -> Self {
        Self {
            seed,
            character: CharacterSelection::All,
            ascension: 0,
            simulations: 32,
            exploration: DEFAULT_EXPLORATION,
            depth: DEFAULT_SEARCH_DEPTH,
            evaluation: false,
            max_decisions: None,
        }
    }
}

/// 15-field per-campaign summary matching `SpireSwarm.CampaignSelfPlay.summary/2`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct CampaignSummary {
    pub act_ii: u64,
    pub act_iii: u64,
    pub card_claims: u64,
    pub card_skips: u64,
    pub combat_deck_size: u64,
    pub combat_hp: i64,
    pub combat_wins: u64,
    pub combats: u64,
    pub count: u64,
    pub decisions: u64,
    pub hp: i64,
    pub losses: u64,
    pub total_floors: u64,
    pub truncated: u64,
    pub wins: u64,
}

impl CampaignSummary {
    /// Converts the summary to a canonical JSON object with sorted keys.
    pub fn to_json_value(&self) -> Value {
        json!({
            "act_ii": self.act_ii,
            "act_iii": self.act_iii,
            "card_claims": self.card_claims,
            "card_skips": self.card_skips,
            "combat_deck_size": self.combat_deck_size,
            "combat_hp": self.combat_hp,
            "combat_wins": self.combat_wins,
            "combats": self.combats,
            "count": self.count,
            "decisions": self.decisions,
            "hp": self.hp,
            "losses": self.losses,
            "total_floors": self.total_floors,
            "truncated": self.truncated,
            "wins": self.wins,
        })
    }
}

/// Timing and volume metrics from a single campaign self-play run.
#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
pub struct CampaignTiming {
    pub total_ms: f64,
    pub strategic_decisions: usize,
    pub tactical_decisions: usize,
    pub completed_combats: usize,
}

/// Complete output of [`play_campaign`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CampaignOutput {
    pub summary: CampaignSummary,
    pub diagnostics: RolloutDiagnostics,
    pub raw_episode_json: String,
    pub timing: CampaignTiming,
}

/// Builds the default concealed-potion belief pool (`Potions.shuffled_deck(0)`).
pub fn default_potion_pool(catalog: &BoardGameCatalog) -> Result<Vec<Potion>, String> {
    let mut keys = catalog.potion_physical_copies.clone();
    let mut rng = Rng::new(0);
    rng.shuffle(&mut keys);
    keys.into_iter()
        .map(|key| {
            catalog
                .potion(&key)
                .cloned()
                .ok_or_else(|| format!("unknown potion in physical copies: {key}"))
        })
        .collect()
}

/// Computes the 15-field [`CampaignSummary`] from a [`CampaignRunResult`].
pub fn summary_from_result<S, T>(
    result: &CampaignRunResult<S, T>,
) -> Result<CampaignSummary, String> {
    let mut combats = 0u64;
    let mut combat_wins = 0u64;
    let mut combat_hp = 0i64;
    let mut combat_deck_size = 0u64;

    for combat in &result.combats {
        combats += 1;
        combat_wins += flag_u64(combat.outcome.won);
        combat_hp += combat.outcome.hp;
        combat_deck_size += combat.deck_size as u64;
    }

    let run = &result.final_run;
    let act = match run.region {
        ActRegion::Exordium => 1u8,
        ActRegion::City => 2u8,
        ActRegion::Beyond => 3u8,
        ActRegion::Ending => 4u8,
    };

    let hp = match &run.combat {
        None => run.items.state.actor(&run.items.owner)?.hp,
        Some(combat) => combat.state.actor(&combat.player)?.hp,
    };

    Ok(CampaignSummary {
        act_ii: flag_u64(act >= 2),
        act_iii: flag_u64(act >= 3),
        card_claims: result.decision_mix.card_claims,
        card_skips: result.decision_mix.card_skips,
        combat_deck_size,
        combat_hp,
        combat_wins,
        combats,
        count: 1,
        decisions: result.steps as u64,
        hp,
        losses: flag_u64(result.status == RunStatus::Lost),
        total_floors: result.floors as u64,
        truncated: flag_u64(!result.status.is_complete()),
        wins: flag_u64(result.won),
    })
}

/// Runs a full Acts I–III campaign with an in-memory [`CampaignModel`] and returns
/// the 15-field summary, canonical episode JSON (`[seed, summary, strategic, tactical, dictionary, analytics]`),
/// and timing statistics.
pub fn play_campaign(
    catalog: Arc<BoardGameCatalog>,
    model: &CampaignModel,
    config: &CampaignConfig,
) -> Result<CampaignOutput, String> {
    #[cfg(not(target_arch = "wasm32"))]
    let start = std::time::Instant::now();

    let _ = StaticObservationCache::init_global(&catalog)?;
    let potion_pool = default_potion_pool(&catalog)?;
    let case = campaign_case(catalog, config.seed, config.character, config.ascension)?;

    let runner_config = RunnerConfig {
        limit: config.max_decisions.unwrap_or(DEFAULT_DECISION_LIMIT),
        combat_limit: DEFAULT_COMBAT_LIMIT,
        evaluation: config.evaluation,
        collect: true,
        search: SearchConfig {
            simulations: config.simulations,
            depth: config.depth,
            exploration: config.exploration,
            dirichlet_noise: !config.evaluation,
            ..SearchConfig::default()
        },
        potion_pool: Some(potion_pool),
    };

    let mut driver = SelfPlayDriver::new(model);
    let result = run_campaign_loop(case.run, case.policy_rng, &mut driver, &runner_config)?;
    let summary = summary_from_result(&result)?;

    let strategic_decisions = match &result.capped_strategic {
        Some(selected) => selected.len(),
        None => result.strategic.len(),
    };
    let tactical_decisions: usize = result
        .combats
        .iter()
        .map(|c| c.decisions.len())
        .sum::<usize>()
        + result.pending_combat.as_ref().map_or(0, Vec::len);
    let completed_combats = result.combats.len();

    let diagnostics = result.diagnostics;
    let raw_episode_json = encode_episode_json(config.seed, &summary, &result, &driver.dictionary);

    #[cfg(not(target_arch = "wasm32"))]
    let total_ms = start.elapsed().as_secs_f64() * 1_000.0;
    #[cfg(target_arch = "wasm32")]
    let total_ms = 0.0;

    Ok(CampaignOutput {
        summary,
        diagnostics,
        raw_episode_json,
        timing: CampaignTiming {
            total_ms,
            strategic_decisions,
            tactical_decisions,
            completed_combats,
        },
    })
}

/// Replays recorded Strategic and Tactical action index lists for a seeded campaign
/// (`SpireSwarm.CampaignSelfPlay.replay/4`).
pub fn replay_campaign(
    catalog: Arc<BoardGameCatalog>,
    seed: i64,
    character: CharacterSelection,
    ascension: u8,
    strategic_selected: Vec<usize>,
    combat_selected_lists: Vec<Vec<usize>>,
) -> Result<CampaignRunResult<(), ()>, String> {
    let _ = StaticObservationCache::init_global(&catalog)?;
    let case = campaign_case(catalog, seed, character, ascension)?;
    replay_actions(
        case.run,
        strategic_selected,
        combat_selected_lists,
        DEFAULT_DECISION_LIMIT,
        DEFAULT_COMBAT_LIMIT,
    )
}

fn encode_episode_json(
    seed: i64,
    summary: &CampaignSummary,
    result: &CampaignRunResult<Value, Value>,
    dictionary: &TokenDictionary,
) -> String {
    let strategic: Value = match &result.capped_strategic {
        Some(selected) => json!(selected),
        None => Value::Array(
            result
                .strategic
                .iter()
                .map(|row| {
                    json!([
                        row.frame,
                        row.selected,
                        row.behavior,
                        row.step_progress,
                        row.step_win,
                        row.done,
                    ])
                })
                .collect(),
        ),
    };

    let mut tactical_items: Vec<Value> = result
        .combats
        .iter()
        .map(|combat| {
            let frames: Vec<Value> = combat
                .decisions
                .iter()
                .map(|d| json!([d.frame, d.policy, d.selected]))
                .collect();
            json!({
                "deck_size": combat.deck_size,
                "frames": frames,
                "hp": combat.outcome.hp,
                "value": [flag_u64(combat.outcome.won), combat.outcome.hp_fraction],
            })
        })
        .collect();

    if let Some(pending) = &result.pending_combat {
        tactical_items.push(json!({ "selected": pending }));
    }

    let episode = json!([
        seed,
        summary.to_json_value(),
        strategic,
        Value::Array(tactical_items),
        dictionary.to_json(),
        result.analytics.to_json_value(),
        result.diagnostics.to_json_value(),
    ]);
    canonical_json(&episode)
}

struct SelfPlayDriver<'a> {
    model: &'a CampaignModel,
    dictionary: TokenDictionary,
    tactical_ctx: FastInferenceContext,
}

impl<'a> SelfPlayDriver<'a> {
    fn new(model: &'a CampaignModel) -> Self {
        Self {
            model,
            dictionary: TokenDictionary::new(),
            tactical_ctx: FastInferenceContext::new(),
        }
    }
}

impl CampaignDriver for SelfPlayDriver<'_> {
    type StrategicRecord = Value;
    type TacticalRecord = Value;

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        mode: PolicyMode,
        rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        let prepared = prepare_run_frame(&frame.observation, &frame.actions, &frame.previews)?;
        let pred = self
            .model
            .strategic
            .try_predict_frame(&prepared, strategic_vocab())?;
        let policy_f64: Vec<f64> = pred.policy.into_iter().map(f64::from).collect();
        let selection = policy::select_index(mode, &policy_f64, rng)?;
        let encoded = if collect {
            Some(self.dictionary.encode_shared_frame(&prepared))
        } else {
            None
        };
        Ok((selection, encoded))
    }

    fn predict_tactical(&mut self, frame: &PositionFrame) -> Result<SearchGuideOutput, String> {
        let prepared = prepare_position_frame(frame)?;
        let pred = self
            .model
            .tactical
            .try_predict_frame(&prepared, tactical_vocab())?;
        Ok(SearchGuideOutput::from(pred))
    }

    fn record_tactical(&mut self, frame: &PositionFrame) -> Result<Self::TacticalRecord, String> {
        let prepared = prepare_position_frame(frame)?;
        Ok(self.dictionary.encode_shared_frame(&prepared))
    }

    fn predict_tactical_direct(
        &mut self,
        combat: &crate::types::Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        let prepared = prepare_combat_fast_frame(combat, actions, previews, cache)?;
        let pred = self
            .model
            .tactical
            .predict_fast_frame(&prepared, &mut self.tactical_ctx)?;
        Ok(SearchGuideOutput::from(pred))
    }

    fn record_tactical_direct(
        &mut self,
        combat: &crate::types::Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        let prepared = prepare_combat_frame_direct(combat, actions, previews, cache)?;
        Ok(self.dictionary.encode_shared_frame(&prepared))
    }
}

#[inline]
const fn flag_u64(cond: bool) -> u64 {
    if cond {
        1
    } else {
        0
    }
}
