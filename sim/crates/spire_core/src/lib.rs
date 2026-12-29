//! Deterministic core simulator, structured mechanics, features, and MCTS for
//! Slay the Spire: The Board Game.

#[cfg(test)]
mod tests;

pub(crate) mod analytics;
pub(crate) mod ast;
pub(crate) mod baseline;
pub(crate) mod belief;
pub(crate) mod campaign_self_play;
pub(crate) mod card_play;
pub(crate) mod catalog;
pub(crate) mod choices;
pub(crate) mod combat;
pub(crate) mod consequence;
pub(crate) mod coupled_rng;
pub mod decision_forks;
pub(crate) mod enemies;
pub(crate) mod eval;
pub(crate) mod events;
pub(crate) mod experience;
pub(crate) mod features;
pub(crate) mod mechanics;
pub(crate) mod merchant;
pub(crate) mod model_observation;
pub(crate) mod neow;
pub(crate) mod nn;
pub(crate) mod policy;
pub(crate) mod position;
pub(crate) mod powers;
pub(crate) mod program;
pub(crate) mod resolver;
pub(crate) mod rng;
pub(crate) mod rollout;
pub(crate) mod run;
pub(crate) mod run_decks;
pub(crate) mod run_encounter_deck;
pub(crate) mod run_event;
pub(crate) mod run_features;
pub(crate) mod run_items;
pub(crate) mod run_map;
pub(crate) mod run_rewards;
pub(crate) mod runner;
pub(crate) mod search;
pub(crate) mod state;
pub(crate) mod subsystems;
pub(crate) mod tensor;
pub(crate) mod trace;
pub(crate) mod turn_lines;
pub(crate) mod types;

pub use campaign_self_play::{
    play_campaign, CampaignConfig, CampaignOutput, CampaignSummary, CampaignTiming,
};
pub use catalog::BoardGameCatalog;
pub use catalog::Potion;
pub use coupled_rng::{prepare_coupled_fork_run, CoupledRunContext, CoupledRunGuard};
pub use decision_forks::{
    discover_forks, evaluate_campaign_forks, evaluate_campaigns_forks, evaluate_fork, pair_indices,
    BranchOutcome, CampaignForkCase, DecisionForkCategory, DecisionForkGroup, DecisionForkOption,
    EvaluatedDecisionFork, ForkCategorySummary, ForkEvalConfig, ForkEvalReport, ForkEvaluation,
    ForkPairResult, ForkPairingStrategy, PairedDelta, PairingMode,
};
pub use model_observation::StaticObservationCache;
pub use model_observation::{CombatActionRef, CombatObsKey};
pub use nn::{CampaignModel, ModelConfig, Stw2Model};
pub use position::PositionOutcome;
pub use resolver::BlockedEffect;
pub use rng::Rng;
pub use rollout::CharacterSelection;
pub use runner::{
    run_campaign_continuation, CampaignDriver, CampaignProgress, CampaignRunResult,
    ContinuationConfig, ContinuationResult, ContinuationTacticalMode, RolloutDiagnostics,
    RunnerConfig,
};
pub use search::{DEFAULT_EXPLORATION, DEFAULT_SEARCH_DEPTH};
pub use tensor::{strategic_vocab, tactical_vocab, Vocab, PAD_TOKEN_ID, UNKNOWN_TOKEN_ID};
pub use trace::campaign_playback_with_diagnostics_json;
pub use turn_lines::{
    enumerate_turn_lines, replay_sampled_turn, SampledTurn, TurnLineBoundary, TurnLineConfig,
    TurnLineEnumeration, TurnLineStats, TurnPlayLine,
};
pub use types::{Combat, CombatPhase, Outcome};
