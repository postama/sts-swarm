//! Strategic full-run loop, combat handoffs, and causal reward-to-go labeling,
//! matching `SpireML.Strategic.Runner` (`ml/portable/strategic/runner.ex`).

#[cfg(test)]
use crate::position::FrameOptions;
use std::collections::{BTreeSet, HashSet};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::analytics::{FinishedRunAnalytics, RunAnalytics};
use crate::baseline;
use crate::belief;
use crate::catalog::Potion;
use crate::consequence::{Consequence, RunConsequence, RunOrCombatConsequence};
use crate::coupled_rng::CoupledRunContext;
use crate::merchant::ShopAction;
use crate::model_observation::{
    combat_obs_key, engine_combat_action_with_cache, observe_run_with_cache,
    run_action_elixir_term, run_action_pairs_with_cache, CombatActionRef, CombatObsKey,
    RunActionRef, StaticObservationCache, StrategicActionPair, TriggerMemo,
};
use crate::policy::{self, PolicyMode, PolicySelection};
use crate::position::{self, ActionPreview, PositionOutcome};
use crate::rng::Rng;
use crate::run::{Run, RunAction, RunPhase};
use crate::run_items::{EncounterRewardKind, RunItemAction, RunItemDeckKind, RunItemPending};
use crate::run_map::{ActRegion, RoomKind};
use crate::run_rewards::{RewardAction, RewardClaim, RewardKind};
use crate::search::{self, SearchConfig, SearchGuideOutput};
use crate::types::{Combat, CombatAction, CombatPhase};

/// Default campaign decision limit matching `SpireSwarm.CampaignSelfPlay.@limit`.
pub const DEFAULT_DECISION_LIMIT: usize = 2_000;

/// Default per-combat decision limit matching `SpireSwarm.CampaignSelfPlay.@combat_limit`.
pub const DEFAULT_COMBAT_LIMIT: usize = 150;

/// Acts I–III traversed in a standard board-game campaign.
pub const CAMPAIGN_ACTS: [ActRegion; 3] = [ActRegion::Exordium, ActRegion::City, ActRegion::Beyond];

const BOSS_CREDIT: usize = 2;

/// Terminal status of a campaign rollout.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RunStatus {
    Won,
    Lost,
    DecisionLimit,
    NoRunActions,
    NoCombatActions,
    CombatLimit,
}

impl RunStatus {
    pub const fn is_complete(self) -> bool {
        matches!(self, Self::Won | Self::Lost)
    }

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Won => "won",
            Self::Lost => "lost",
            Self::DecisionLimit => "decision_limit",
            Self::NoRunActions => "no_run_actions",
            Self::NoCombatActions => "no_combat_actions",
            Self::CombatLimit => "combat_limit",
        }
    }
}

/// Decision-mix counters accumulated over a campaign (`Runner.decision_mix`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DecisionMix {
    pub card_claims: u64,
    pub card_skips: u64,
    pub gold_claims: u64,
    pub gold_skips: u64,
    pub rests: u64,
    pub smiths: u64,
    pub shop_buys: u64,
    pub shop_removals: u64,
    pub elites_entered: u64,
}

/// Strategic decision frame containing only public observation data and previews.
#[derive(Debug, Clone)]
pub struct StrategicFrame {
    pub observation: Value,
    pub actions: Vec<RunActionRef>,
    pub previews: Vec<RunConsequence>,
}

/// Recorded Strategic decision with causal reward-to-go labels.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StrategicDecisionRecord<S> {
    pub frame: S,
    pub selected: usize,
    pub behavior: f64,
    pub floors: usize,
    pub boss_clears: usize,
    pub done: bool,
    pub step_progress: f64,
    pub step_win: f64,
}

/// Recorded Tactical decision inside a completed combat.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TacticalDecisionRecord<T> {
    pub frame: T,
    pub policy: Vec<f64>,
    pub selected: usize,
}

/// Summary and tactical decision records of one completed combat.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CompletedCombat<T> {
    pub outcome: PositionOutcome,
    pub decisions: Vec<TacticalDecisionRecord<T>>,
    pub deck_size: usize,
    pub act: ActRegion,
    pub floor: i64,
}

/// Configuration for `run_campaign_loop`.
#[derive(Debug, Clone)]
pub struct RunnerConfig {
    pub limit: usize,
    pub combat_limit: usize,
    pub evaluation: bool,
    pub collect: bool,
    pub search: SearchConfig,
    pub potion_pool: Option<Vec<Potion>>,
}

impl Default for RunnerConfig {
    fn default() -> Self {
        Self {
            limit: DEFAULT_DECISION_LIMIT,
            combat_limit: DEFAULT_COMBAT_LIMIT,
            evaluation: false,
            collect: true,
            search: SearchConfig::default(),
            potion_pool: None,
        }
    }
}

/// Tactical combat decision-source counts across a campaign rollout.
///
/// - `search`: multi-action combat decisions resolved via PUCT search (all combats).
/// - `forced`: single-action combat decisions (`actions.len() == 1`, no search) (all combats).
/// - `belief_fallback`: multi-action combat decisions resolved via greedy preview fallback
///   when belief accounting was incomplete or combat was already terminal (all combats).
/// - `handoff`: scripted mid-combat `bridge_action` transitions (`OpenCombatItem`,
///   `ResumeCombatItem`, `CombatItem(_)`), which never emit tactical training rows.
/// - `trained_*`: subset of `search` / `forced` / `belief_fallback` from completed combats
///   (decisions with tactical training rows in `combats[i].decisions`).
/// - `unfinished_*`: subset of `search` / `forced` / `belief_fallback` from an unfinished
///   combat (`pending_combat`, replay indices only, no training rows).
/// - `repeated_states`: count of repeated public combat decision states across actual play
///   (per-combat scope, compared via `model_observation::combat_obs_key` at every tactical
///   combat decision point, excluding `FinishCombat` and scripted handoffs).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TacticalDecisionCounts {
    pub search: u64,
    pub forced: u64,
    pub belief_fallback: u64,
    pub handoff: u64,
    pub trained_search: u64,
    pub trained_forced: u64,
    pub trained_belief_fallback: u64,
    pub unfinished_search: u64,
    pub unfinished_forced: u64,
    pub unfinished_belief_fallback: u64,
    pub repeated_states: u64,
}

/// Strategic (non-combat) decision-source counts across a campaign rollout.
///
/// - `policy`: all multi-action public Strategic decisions (`actions.len() > 1`),
///   whether the run completed or truncated.
/// - `trained`: Strategic decisions that emitted training rows (`policy` when
///   `status.is_complete()`, `0` when truncated).
/// - `forced`: single-action forced non-combat run transitions (one filtered raw action
///   or one collapsed public action reference).
/// - `combat_finishes`: forced `FinishCombat` transitions (one per completed combat).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct StrategicDecisionCounts {
    pub policy: u64,
    pub trained: u64,
    pub forced: u64,
    pub combat_finishes: u64,
}

/// Compact rollout termination and decision-source diagnostics.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RolloutDiagnostics {
    pub(crate) status: RunStatus,
    pub(crate) run_phase: RunPhase,
    pub(crate) combat_phase: Option<CombatPhase>,
    pub(crate) tactical: TacticalDecisionCounts,
    pub(crate) strategic: StrategicDecisionCounts,
}

impl RolloutDiagnostics {
    /// Total runner steps accounted for across tactical, handoff, combat-finish, and strategic moves.
    #[cfg(test)]
    pub(crate) const fn total_steps(&self) -> u64 {
        self.tactical.search
            + self.tactical.forced
            + self.tactical.belief_fallback
            + self.tactical.handoff
            + self.strategic.combat_finishes
            + self.strategic.policy
            + self.strategic.forced
    }

    /// Checks whether `self` (recorded at generation) agrees with `replay` on all
    /// replay-observable fields: exact stopping reason, last run/combat phase,
    /// repeated public combat states, handoffs, forced moves, strategic decision
    /// counts, total and unfinished multi-action tactical choices (`search + belief_fallback`),
    /// and training-row count consistency with completed combats and completed runs.
    pub(crate) fn matches_replay(&self, replay: &Self) -> bool {
        let completed_forced = replay.tactical.forced - replay.tactical.unfinished_forced;
        let completed_choices = (replay.tactical.search + replay.tactical.belief_fallback)
            - (replay.tactical.unfinished_search + replay.tactical.unfinished_belief_fallback);
        let expected_strategic_trained = if replay.status.is_complete() {
            replay.strategic.policy
        } else {
            0
        };
        let training_matches = (self.tactical.trained_forced == 0
            && self.tactical.trained_search == 0
            && self.tactical.trained_belief_fallback == 0
            && self.strategic.trained == 0)
            || (self.tactical.trained_forced == completed_forced
                && self.tactical.trained_search + self.tactical.trained_belief_fallback
                    == completed_choices
                && self.strategic.trained == expected_strategic_trained);

        self.status == replay.status
            && self.run_phase == replay.run_phase
            && self.combat_phase == replay.combat_phase
            && self.tactical.forced == replay.tactical.forced
            && self.tactical.handoff == replay.tactical.handoff
            && self.tactical.search + self.tactical.belief_fallback
                == replay.tactical.search + replay.tactical.belief_fallback
            && self.tactical.unfinished_forced == replay.tactical.unfinished_forced
            && self.tactical.unfinished_search + self.tactical.unfinished_belief_fallback
                == replay.tactical.unfinished_search + replay.tactical.unfinished_belief_fallback
            && self.tactical.repeated_states == replay.tactical.repeated_states
            && self.strategic.policy == replay.strategic.policy
            && self.strategic.forced == replay.strategic.forced
            && self.strategic.combat_finishes == replay.strategic.combat_finishes
            && training_matches
    }

    /// Serializes diagnostics to a canonical JSON object with sorted keys.
    pub fn to_json_value(&self) -> Value {
        json!({
            "combat_phase": self.combat_phase.map(CombatPhase::as_str),
            "run_phase": self.run_phase.as_str(),
            "status": self.status.as_str(),
            "strategic": {
                "combat_finishes": self.strategic.combat_finishes,
                "forced": self.strategic.forced,
                "policy": self.strategic.policy,
                "trained": self.strategic.trained,
            },
            "tactical": {
                "belief_fallback": self.tactical.belief_fallback,
                "forced": self.tactical.forced,
                "handoff": self.tactical.handoff,
                "repeated_states": self.tactical.repeated_states,
                "search": self.tactical.search,
                "trained_belief_fallback": self.tactical.trained_belief_fallback,
                "trained_forced": self.tactical.trained_forced,
                "trained_search": self.tactical.trained_search,
                "unfinished_belief_fallback": self.tactical.unfinished_belief_fallback,
                "unfinished_forced": self.tactical.unfinished_forced,
                "unfinished_search": self.tactical.unfinished_search,
            },
        })
    }
}

/// Complete result of a campaign rollout (`SpireML.Strategic.Runner.play/7`).
#[derive(Debug, Clone)]
pub struct CampaignRunResult<S, T> {
    pub status: RunStatus,
    pub final_run: Run,
    pub steps: usize,
    pub won: bool,
    pub floors: usize,
    pub strategic: Vec<StrategicDecisionRecord<S>>,
    pub capped_strategic: Option<Vec<usize>>,
    pub pending_combat: Option<Vec<usize>>,
    pub combats: Vec<CompletedCombat<T>>,
    pub decision_mix: DecisionMix,
    pub analytics: FinishedRunAnalytics,
    #[cfg(test)]
    pub preview_fallbacks: usize,
    #[cfg(test)]
    pub handoff_decisions: usize,
    pub diagnostics: RolloutDiagnostics,
}

/// Cleared floor and boss progress captured at a strategic decision.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct CampaignProgress {
    pub cleared: BTreeSet<(ActRegion, i64)>,
    pub defeated_bosses: BTreeSet<ActRegion>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ContinuationTacticalMode {
    Search,
    GreedyPreview,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct ContinuationConfig {
    pub max_floors_after_fork: Option<usize>,
    pub tactical_mode: Option<ContinuationTacticalMode>,
    /// Optional independent root for MCTS randomness.
    pub search_seed: Option<u64>,
}

pub struct ContinuationResult<S, T> {
    pub campaign: CampaignRunResult<S, T>,
    pub horizon_reached: bool,
    pub floors_after_fork: usize,
    pub boss_clears_after_fork: usize,
    pub course_floors: usize,
}

/// Policy and frame-recording driver for [`run_campaign_loop`].
pub trait CampaignDriver {
    type StrategicRecord;
    type TacticalRecord;

    fn on_strategic_frame(&mut self, _run: &Run, _frame: &StrategicFrame) -> Result<(), String> {
        Ok(())
    }

    fn on_strategic_decision(
        &mut self,
        _run: &Run,
        _frame: &StrategicFrame,
        _progress: &CampaignProgress,
        _selection: &PolicySelection,
    ) -> Result<(), String> {
        Ok(())
    }

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        mode: PolicyMode,
        rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String>;

    fn predict_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String>;

    fn record_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        previews: &[ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String>;
}

/// Progress units (`floors + 2 * boss_clears`) matching `Runner.progress_units/2`.
#[inline]
pub fn progress_units(floors: usize, boss_clears: usize) -> usize {
    floors + BOSS_CREDIT * boss_clears
}

/// Maximum progress units for a campaign course (`Runner.progress_scale/1`).
#[inline]
pub fn progress_scale(course_floors: usize) -> usize {
    progress_units(course_floors, CAMPAIGN_ACTS.len())
}

/// Fractional campaign progress in `[0.0, 1.0]` (`Runner.progress/3`).
#[inline]
pub fn progress(floors: usize, boss_clears: usize, course_floors: usize) -> f64 {
    let scale = progress_scale(course_floors);
    if scale == 0 {
        return 0.0;
    }
    ((progress_units(floors, boss_clears) as f64) / (scale as f64)).min(1.0)
}

/// Campaign two-head target `[progress_or_1_if_won, win_flag]` (`Runner.value/4`).
#[inline]
pub fn campaign_value(
    floors: usize,
    boss_clears: usize,
    won: bool,
    course_floors: usize,
) -> [f64; 2] {
    let win = if won { 1.0 } else { 0.0 };
    [
        if won {
            1.0
        } else {
            progress(floors, boss_clears, course_floors)
        },
        win,
    ]
}

/// Computes the total course floor count across Acts I–III (`Runner.start/6`).
pub fn course_floors(run: &Run) -> Result<usize, String> {
    let mut total = 0usize;
    for act in CAMPAIGN_ACTS {
        let map = run
            .maps
            .get(&act)
            .ok_or_else(|| format!("run missing map for act {}", act.as_str()))?;
        let max_row = map
            .rooms
            .values()
            .map(|r| r.row)
            .max()
            .ok_or_else(|| format!("empty map for act {}", act.as_str()))?;
        total += (max_row + 1) as usize;
    }
    Ok(total)
}

/// Runs a full Acts I–III campaign loop with a custom [`CampaignDriver`],
/// matching `SpireML.Strategic.Runner.play/7` bit-for-bit.
pub fn run_campaign_loop<D: CampaignDriver>(
    run: Run,
    policy_rng: Rng,
    driver: &mut D,
    config: &RunnerConfig,
) -> Result<CampaignRunResult<D::StrategicRecord, D::TacticalRecord>, String> {
    run_campaign_inner(
        run,
        policy_rng,
        Some(driver),
        None,
        config,
        None,
        None,
        None,
    )
}

/// Runs a campaign with an explicit tactical policy while sharing the canonical loop.
pub(crate) fn run_campaign_loop_with_tactical_mode<D: CampaignDriver>(
    run: Run,
    policy_rng: Rng,
    driver: &mut D,
    config: &RunnerConfig,
    tactical_mode: ContinuationTacticalMode,
) -> Result<CampaignRunResult<D::StrategicRecord, D::TacticalRecord>, String> {
    run_campaign_inner(
        run,
        policy_rng,
        Some(driver),
        None,
        config,
        None,
        None,
        Some(tactical_mode),
    )
}

/// Resumes a campaign fork through the canonical campaign loop with coupled real-world events.
pub fn run_campaign_continuation<D: CampaignDriver>(
    run: Run,
    progress: CampaignProgress,
    forced_first_action: Option<RunAction>,
    coupled: &mut CoupledRunContext,
    driver: &mut D,
    runner: &RunnerConfig,
    continuation: ContinuationConfig,
) -> Result<ContinuationResult<D::StrategicRecord, D::TacticalRecord>, String> {
    let initial_cleared = progress.cleared.len();
    let initial_bosses = progress.defeated_bosses.len();
    let course = course_floors(&run)?;
    coupled.resume_combat(&run);
    let mut state = ContinuationState {
        progress,
        forced: forced_first_action,
        coupled,
        config: continuation,
        horizon_reached: false,
        initial_cleared,
        strategic_key: None,
        strategic_index: 0,
        combat_count: 0,
        search_coord: None,
    };
    let campaign = run_campaign_inner(
        run,
        Rng::new(state.coupled.derive("continuation_policy", &[]) as i64),
        Some(driver),
        None,
        runner,
        None,
        Some(&mut state),
        None,
    )?;
    let floors_after_fork = campaign.floors.saturating_sub(initial_cleared);
    let boss_clears_after_fork = state
        .progress
        .defeated_bosses
        .len()
        .saturating_sub(initial_bosses);
    Ok(ContinuationResult {
        campaign,
        horizon_reached: state.horizon_reached,
        floors_after_fork,
        boss_clears_after_fork,
        course_floors: course,
    })
}

struct ContinuationState<'a> {
    progress: CampaignProgress,
    forced: Option<RunAction>,
    coupled: &'a mut CoupledRunContext,
    config: ContinuationConfig,
    horizon_reached: bool,
    initial_cleared: usize,
    strategic_key: Option<(ActRegion, i64)>,
    strategic_index: u64,
    combat_count: u64,
    search_coord: Option<(u64, u64)>,
}

/// Replays recorded public Strategic and Tactical action indices through the exact same
/// transitions as self-play (`SpireML.Strategic.Runner.replay_actions/5`).
#[cfg(test)]
pub fn replay_actions(
    run: Run,
    strategic_selected: Vec<usize>,
    combat_selected_lists: Vec<Vec<usize>>,
    limit: usize,
    combat_limit: usize,
) -> Result<CampaignRunResult<(), ()>, String> {
    replay_actions_observed(
        run,
        strategic_selected,
        combat_selected_lists,
        limit,
        combat_limit,
        |_, _, _| Ok(()),
    )
}

pub(crate) fn replay_actions_observed<F>(
    run: Run,
    strategic_selected: Vec<usize>,
    combat_selected_lists: Vec<Vec<usize>>,
    limit: usize,
    combat_limit: usize,
    mut observe: F,
) -> Result<CampaignRunResult<(), ()>, String>
where
    F: FnMut(&Run, &RunAction, &Run) -> Result<(), String>,
{
    let config = RunnerConfig {
        limit,
        combat_limit,
        evaluation: false,
        collect: false,
        search: SearchConfig::default(),
        potion_pool: None,
    };
    let replay = ReplayState {
        strategic: strategic_selected,
        strategic_idx: 0,
        combats: combat_selected_lists,
        combat_idx: 0,
        active: Vec::new(),
        active_idx: 0,
    };
    run_campaign_inner::<(), ()>(
        run,
        Rng::new(0),
        None,
        Some(replay),
        &config,
        Some(&mut observe),
        None,
        None,
    )
}

struct ReplayState {
    strategic: Vec<usize>,
    strategic_idx: usize,
    combats: Vec<Vec<usize>>,
    combat_idx: usize,
    active: Vec<usize>,
    active_idx: usize,
}

impl ReplayState {
    fn take_strategic<T>(&mut self, actions: &[T]) -> Result<usize, String> {
        let idx = *self
            .strategic
            .get(self.strategic_idx)
            .ok_or_else(|| "Missing recorded Strategic action.".to_owned())?;
        if idx >= actions.len() {
            return Err("Recorded action index is outside the legal actions.".to_owned());
        }
        self.strategic_idx += 1;
        Ok(idx)
    }

    fn enter_combat(&mut self) -> Result<(), String> {
        if self.active_idx != self.active.len() {
            return Err("Missing recorded action list for combat.".to_owned());
        }
        let next = self
            .combats
            .get(self.combat_idx)
            .ok_or_else(|| "Missing recorded action list for combat.".to_owned())?
            .clone();
        self.combat_idx += 1;
        self.active = next;
        self.active_idx = 0;
        Ok(())
    }

    fn take_combat<T>(&mut self, actions: &[T]) -> Result<usize, String> {
        let idx = *self
            .active
            .get(self.active_idx)
            .ok_or_else(|| "Missing recorded combat action.".to_owned())?;
        if idx >= actions.len() {
            return Err("Recorded action index is outside the legal actions.".to_owned());
        }
        self.active_idx += 1;
        Ok(idx)
    }

    fn finish_combat(&self) -> Result<(), String> {
        if self.active_idx != self.active.len() {
            return Err("Unused recorded actions at the end of combat.".to_owned());
        }
        Ok(())
    }

    fn finish_campaign(&self) -> Result<(), String> {
        if self.strategic_idx != self.strategic.len()
            || self.combat_idx != self.combats.len()
            || self.active_idx != self.active.len()
        {
            return Err("Unused recorded actions at the end of the campaign.".to_owned());
        }
        Ok(())
    }
}

struct PendingStrategic<S> {
    frame: S,
    selected: usize,
    behavior: f64,
    floors: usize,
    boss_clears: usize,
}

struct PendingTactical<T> {
    frame: T,
    policy: Vec<f64>,
    selected: usize,
}

fn run_campaign_inner<S, T>(
    mut run: Run,
    mut policy_rng: Rng,
    mut driver: Option<&mut dyn CampaignDriver<StrategicRecord = S, TacticalRecord = T>>,
    mut replay: Option<ReplayState>,
    config: &RunnerConfig,
    mut observe: Option<&mut dyn FnMut(&Run, &RunAction, &Run) -> Result<(), String>>,
    mut continuation: Option<&mut ContinuationState<'_>>,
    base_tactical_mode: Option<ContinuationTacticalMode>,
) -> Result<CampaignRunResult<S, T>, String> {
    if let Some(bg) = &run.catalog {
        let _ = StaticObservationCache::init_global(bg)?;
    }
    let empty_cache = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);

    // Exact RNG stream split matching `Runner.start/6`:
    // `{seed, strategic_rng} = RNG.next53(rng); combat_seeds = RNG.new(seed)`.
    let combat_seed_root = policy_rng.next53() as i64;
    let mut strategic_rng = policy_rng;
    let mut combat_seeds = Rng::new(combat_seed_root);
    let mut combat_rng = Rng::new(0);

    let total_course_floors = course_floors(&run)?;
    let policy_mode = if config.evaluation {
        PolicyMode::Greedy
    } else {
        PolicyMode::Sample
    };
    let sample_combat = if config.evaluation {
        false
    } else {
        config.collect
    };
    let mut search_config = config.search;
    search_config.dirichlet_noise = sample_combat;

    let mut steps = 0usize;
    let mut left = config.limit;
    let mut combat_steps = 0usize;
    let mut starting_deck_size = 0usize;
    let mut strategic_decisions: Vec<PendingStrategic<S>> = Vec::new();
    let mut combat_decisions: Vec<PendingTactical<T>> = Vec::new();
    let mut combats: Vec<CompletedCombat<T>> = Vec::new();
    let mut progress: CampaignProgress = continuation
        .as_ref()
        .map_or_else(CampaignProgress::default, |s| s.progress.clone());
    let mut decision_mix = DecisionMix::default();
    let mut analytics = RunAnalytics::start(&run);
    let initial_relics = run.items.relic_history.clone();
    #[cfg(test)]
    let mut preview_fallbacks = 0usize;
    let mut handoff_decisions = 0usize;
    let mut seen_combat_states: HashSet<CombatObsKey> = HashSet::new();
    let mut trigger_memo: TriggerMemo = TriggerMemo::new();
    let mut active_combat_search = 0u64;
    let mut active_combat_forced = 0u64;
    let mut active_combat_belief_fallback = 0u64;
    let mut completed_combat_search = 0u64;
    let mut completed_combat_forced = 0u64;
    let mut completed_combat_belief_fallback = 0u64;
    let mut trained_search = 0u64;
    let mut trained_forced = 0u64;
    let mut trained_belief_fallback = 0u64;
    let mut repeated_states = 0u64;
    let mut strategic_policy = 0u64;
    let mut strategic_forced = 0u64;
    let mut combat_finishes = 0u64;

    let status = loop {
        match run.phase {
            RunPhase::Won => break RunStatus::Won,
            RunPhase::Lost => break RunStatus::Lost,
            _ => {}
        }

        if left == 0 {
            break RunStatus::DecisionLimit;
        }

        let forced_action = continuation
            .as_deref_mut()
            .and_then(|state| state.forced.take());
        let was_forced_first = forced_action.is_some();
        let action = if let Some(forced) = forced_action {
            forced
        } else if run.phase == RunPhase::Combat {
            let actions = run.legal_actions()?;
            if actions.contains(&RunAction::FinishCombat) {
                if let Some(rp) = replay.as_ref() {
                    rp.finish_combat()?;
                }
                let combat = run
                    .combat
                    .as_ref()
                    .ok_or_else(|| "combat phase missing active combat".to_owned())?;
                let outcome = position::outcome(combat)?;
                let rows = combat_decisions
                    .drain(..)
                    .map(|row| TacticalDecisionRecord {
                        frame: row.frame,
                        policy: row.policy,
                        selected: row.selected,
                    })
                    .collect();
                combats.push(CompletedCombat {
                    outcome,
                    decisions: rows,
                    deck_size: starting_deck_size,
                    act: run.region,
                    floor: run.floor,
                });
                completed_combat_search += active_combat_search;
                completed_combat_forced += active_combat_forced;
                completed_combat_belief_fallback += active_combat_belief_fallback;
                if config.collect && replay.is_none() {
                    trained_search += active_combat_search;
                    trained_forced += active_combat_forced;
                    trained_belief_fallback += active_combat_belief_fallback;
                }
                active_combat_search = 0;
                active_combat_forced = 0;
                active_combat_belief_fallback = 0;
                seen_combat_states.clear();
                trigger_memo.clear();
                combat_finishes += 1;
                RunAction::FinishCombat
            } else if actions.is_empty() {
                break RunStatus::NoCombatActions;
            } else if combat_steps >= config.combat_limit {
                break RunStatus::CombatLimit;
            } else if actions.iter().all(|a| matches!(a, RunAction::Combat(_))) {
                let combat = run
                    .combat
                    .as_ref()
                    .ok_or_else(|| "combat phase missing active combat".to_owned())?;
                let (obs_key, _) = combat_obs_key(combat, cache, &mut trigger_memo)?;
                if !seen_combat_states.insert(obs_key) {
                    repeated_states += 1;
                }
                if let Some(rp) = replay.as_mut() {
                    let refs = position::action_references_with_cache(combat, cache)?;
                    let selected = rp.take_combat(&refs)?;
                    if refs.len() == 1 {
                        active_combat_forced += 1;
                    } else {
                        active_combat_search += 1;
                    }
                    let engine_act =
                        engine_combat_action_with_cache(combat, &refs[selected], cache)?;
                    combat_steps += 1;
                    RunAction::Combat(engine_act)
                } else {
                    let drv = driver
                        .as_deref_mut()
                        .ok_or_else(|| "campaign driver is required".to_owned())?;
                    let frame =
                        position::previews_with_cache(combat, cache, search_config.frame_options)?;

                    let (selected, policy_vec, fallback) = if frame.actions.len() == 1 {
                        (0usize, vec![1.0], false)
                    } else if base_tactical_mode == Some(ContinuationTacticalMode::GreedyPreview)
                        || continuation.as_ref().is_some_and(|s| {
                            s.config.tactical_mode == Some(ContinuationTacticalMode::GreedyPreview)
                        })
                    {
                        let greedy = baseline::greedy_action_direct(
                            &combat.player,
                            &frame.actions,
                            &frame.previews,
                        )?;
                        let idx = frame
                            .actions
                            .iter()
                            .position(|a| *a == greedy)
                            .ok_or_else(|| "greedy action missing from frame".to_owned())?;
                        let mut one_hot = vec![0.0; frame.actions.len()];
                        one_hot[idx] = 1.0;
                        (idx, one_hot, true)
                    } else {
                        if !position::is_terminal(combat) && belief::accounted(combat)? {
                            if let Some(state) = continuation.as_deref_mut() {
                                let combat_key = state.coupled.combat_key();
                                let coord = (combat_key, combat.turn as u64);
                                if state.search_coord != Some(coord) {
                                    let seed = state.config.search_seed.map_or_else(
                                        || {
                                            state.coupled.derive(
                                                "continuation_search",
                                                &[combat_key, combat.turn as u64],
                                            )
                                        },
                                        |root| {
                                            CoupledRunContext::new(root).derive(
                                                "continuation_search",
                                                &[
                                                    run.region as u64,
                                                    run.floor as u64,
                                                    state.combat_count,
                                                    combat.turn as u64,
                                                ],
                                            )
                                        },
                                    );
                                    combat_rng = Rng::new(seed as i64);
                                    state.search_coord = Some(coord);
                                }
                            }
                            let mut guide =
                                |c: &Combat,
                                 actions: &[CombatActionRef],
                                 previews: &[ActionPreview]| {
                                    drv.predict_tactical_direct(c, actions, previews, cache)
                                };
                            let res = search::run_search_direct_with_bottled(
                                combat,
                                config.potion_pool.as_deref(),
                                Some(&frame),
                                &mut combat_rng,
                                &mut guide,
                                &search_config,
                                cache,
                                &run.items.bottled,
                            )?;
                            let idx = if sample_combat {
                                policy::sample_index(&res.policy, &mut combat_rng).ok_or_else(
                                    || "search visit policy has no positive entry".to_owned(),
                                )?
                            } else {
                                frame
                                    .actions
                                    .iter()
                                    .position(|a| *a == res.action)
                                    .ok_or_else(|| {
                                        "search best action missing from root actions".to_owned()
                                    })?
                            };
                            (idx, res.policy, false)
                        } else {
                            let greedy = baseline::greedy_action_direct(
                                &combat.player,
                                &frame.actions,
                                &frame.previews,
                            )?;
                            let idx = frame.actions.iter().position(|a| *a == greedy).ok_or_else(
                                || "greedy fallback action missing from frame".to_owned(),
                            )?;
                            let mut one_hot = vec![0.0; frame.actions.len()];
                            one_hot[idx] = 1.0;
                            (idx, one_hot, true)
                        }
                    };

                    if config.collect {
                        let recorded = drv.record_tactical_direct(
                            combat,
                            &frame.actions,
                            &frame.previews,
                            cache,
                        )?;
                        combat_decisions.push(PendingTactical {
                            frame: recorded,
                            policy: policy_vec,
                            selected,
                        });
                    }
                    if frame.actions.len() == 1 {
                        active_combat_forced += 1;
                    } else if fallback {
                        active_combat_belief_fallback += 1;
                    } else {
                        active_combat_search += 1;
                    }
                    let engine_act =
                        engine_combat_action_with_cache(combat, &frame.actions[selected], cache)?;
                    combat_steps += 1;
                    if fallback {
                        #[cfg(test)]
                        {
                            preview_fallbacks += 1;
                        }
                    }
                    RunAction::Combat(engine_act)
                }
            } else {
                let bridged = bridge_action(&actions);
                handoff_decisions += 1;
                combat_steps += 1;
                bridged
            }
        } else {
            let pairs = strategic_action_pairs(&run, cache)?;
            match pairs {
                StrategicActions::Empty => break RunStatus::NoRunActions,
                StrategicActions::Forced(single) => {
                    strategic_forced += 1;
                    single
                }
                StrategicActions::Choices(pairs) => {
                    let selected = if let Some(rp) = replay.as_mut() {
                        strategic_policy += 1;
                        rp.take_strategic(&pairs)?
                    } else {
                        strategic_policy += 1;
                        let actions: Vec<_> =
                            pairs.iter().map(|pair| pair.public_ref.clone()).collect();
                        let observation = observe_run_with_cache(&run, cache)?;
                        let drv = driver
                            .as_deref_mut()
                            .ok_or_else(|| "campaign driver is required".to_owned())?;
                        let mut previews = Vec::with_capacity(actions.len());
                        for pair in &pairs {
                            match Consequence::preview_run(&run, &pair.engine_action)? {
                                RunOrCombatConsequence::Run(preview) => previews.push(preview),
                                RunOrCombatConsequence::Combat(_) => {
                                    return Err(
                                        "expected run preview during strategic decision".to_owned()
                                    );
                                }
                            }
                        }
                        let frame = StrategicFrame {
                            observation,
                            actions,
                            previews,
                        };
                        drv.on_strategic_frame(&run, &frame)?;
                        if let Some(state) = continuation.as_deref_mut() {
                            let key = (run.region, run.floor);
                            if state.strategic_key != Some(key) {
                                state.strategic_key = Some(key);
                                state.strategic_index = 0;
                            }
                            strategic_rng = Rng::new(state.coupled.derive(
                                "continuation_strategic",
                                &[
                                    run.region as u64,
                                    run.floor as u64,
                                    run.phase as u64,
                                    state.strategic_index,
                                ],
                            ) as i64);
                            state.strategic_index += 1;
                        }
                        let (selection, recorded) = drv.choose_strategic(
                            &frame,
                            policy_mode,
                            &mut strategic_rng,
                            config.collect,
                        )?;
                        drv.on_strategic_decision(&run, &frame, &progress, &selection)?;
                        if config.collect {
                            let rec = recorded.ok_or_else(|| {
                                "driver returned None record when collect=true".to_owned()
                            })?;
                            strategic_decisions.push(PendingStrategic {
                                frame: rec,
                                selected: selection.index,
                                behavior: selection.probability,
                                floors: progress.cleared.len(),
                                boss_clears: progress.defeated_bosses.len(),
                            });
                        }
                        selection.index
                    };
                    pairs
                        .get(selected)
                        .map(|pair| pair.engine_action.clone())
                        .ok_or_else(|| "selected strategic action is out of bounds".to_owned())?
                }
            }
        };

        if was_forced_first {
            if run.phase != RunPhase::Combat {
                strategic_forced += 1;
            } else if matches!(action, RunAction::Combat(_)) {
                active_combat_forced += 1;
                combat_steps += 1;
            } else if action == RunAction::FinishCombat {
                combat_finishes += 1;
            } else {
                handoff_decisions += 1;
                combat_steps += 1;
            }
        }

        let next = if let Some(state) = continuation.as_deref_mut() {
            let result = {
                let _guard = state.coupled.enter();
                step_run(&run, &action, &mut observe)
            }?;
            result
        } else {
            step_run(&run, &action, &mut observe)?
        };
        steps += 1;
        credit_progress(&mut progress, &run, &next);
        count_decision(&mut decision_mix, &run, &action, &next);
        analytics.record(&run, &action, &next);

        if next.phase == RunPhase::Combat && run.phase != RunPhase::Combat {
            if let Some(rp) = replay.as_mut() {
                rp.enter_combat()?;
            }
            let next_combat_seed = combat_seeds.next53() as i64;
            combat_rng = Rng::new(next_combat_seed);
            if let Some(state) = continuation.as_deref_mut() {
                state.combat_count += 1;
                state.search_coord = None;
            }
            starting_deck_size = next.items.deck.len();
            combat_decisions.clear();
            combat_steps = 0;
            seen_combat_states.clear();
            trigger_memo.clear();
            active_combat_search = 0;
            active_combat_forced = 0;
            active_combat_belief_fallback = 0;
        }

        if let Some(state) = continuation.as_deref_mut() {
            if !matches!(next.phase, RunPhase::Won | RunPhase::Lost)
                && state.config.max_floors_after_fork.is_some_and(|h| {
                    progress.cleared.len().saturating_sub(state.initial_cleared) >= h
                })
            {
                state.horizon_reached = true;
                run = next;
                break RunStatus::DecisionLimit;
            }
        }

        run = next;
        left -= 1;
    };

    if let Some(rp) = replay.as_ref() {
        rp.finish_campaign()?;
    }

    let complete = status.is_complete();
    let won = status == RunStatus::Won
        && CAMPAIGN_ACTS
            .iter()
            .all(|act| progress.defeated_bosses.contains(act));
    let floors = progress.cleared.len();
    let boss_count = progress.defeated_bosses.len();
    let value = campaign_value(floors, boss_count, won, total_course_floors);
    let win_f = value[1];

    let (strategic, capped_strategic) = if complete {
        (
            label_decisions(
                strategic_decisions,
                floors,
                boss_count,
                total_course_floors,
                win_f,
            ),
            None,
        )
    } else {
        let selected: Vec<usize> = strategic_decisions
            .into_iter()
            .map(|d| d.selected)
            .collect();
        (Vec::new(), Some(selected))
    };

    let pending_combat = if run.phase == RunPhase::Combat {
        Some(combat_decisions.into_iter().map(|d| d.selected).collect())
    } else {
        None
    };

    let finished_analytics = analytics.finish_with(
        &run,
        &initial_relics,
        crate::analytics::AnalyticsMix {
            rests: decision_mix.rests,
            smiths: decision_mix.smiths,
            shop_buys: decision_mix.shop_buys,
            shop_removals: decision_mix.shop_removals,
        },
    );

    let unfinished_search = active_combat_search;
    let unfinished_forced = active_combat_forced;
    let unfinished_belief_fallback = active_combat_belief_fallback;
    let diagnostics = RolloutDiagnostics {
        status,
        run_phase: run.phase,
        combat_phase: run.combat.as_ref().map(|c| c.phase),
        tactical: TacticalDecisionCounts {
            search: completed_combat_search + unfinished_search,
            forced: completed_combat_forced + unfinished_forced,
            belief_fallback: completed_combat_belief_fallback + unfinished_belief_fallback,
            handoff: handoff_decisions as u64,
            trained_search,
            trained_forced,
            trained_belief_fallback,
            unfinished_search,
            unfinished_forced,
            unfinished_belief_fallback,
            repeated_states,
        },
        strategic: StrategicDecisionCounts {
            policy: strategic_policy,
            trained: strategic.len() as u64,
            forced: strategic_forced,
            combat_finishes,
        },
    };

    if let Some(state) = continuation.as_deref_mut() {
        state.progress = progress;
    }

    Ok(CampaignRunResult {
        status,
        final_run: run,
        steps,
        won,
        floors,
        strategic,
        capped_strategic,
        pending_combat,
        combats,
        decision_mix,
        analytics: finished_analytics,
        #[cfg(test)]
        preview_fallbacks,
        #[cfg(test)]
        handoff_decisions,
        diagnostics,
    })
}

fn step_run(
    run: &Run,
    action: &RunAction,
    observe: &mut Option<&mut dyn FnMut(&Run, &RunAction, &Run) -> Result<(), String>>,
) -> Result<Run, String> {
    let next = run.clone().step(action)?;
    if let Some(observer) = observe.as_deref_mut() {
        observer(run, action, &next)?;
    }
    // A known event or combat die face is a commitment in self-play. Rerolling reveals new
    // information, so the policy still gets to choose what to do afterward.
    let lock = match action {
        RunAction::Item(RunItemAction::Shared(CombatAction::DieControl { id, .. }))
            if run
                .items
                .state
                .die_controls
                .get(id)
                .is_some_and(|control| control.mode != "reroll") =>
        {
            Some(RunAction::Item(RunItemAction::LockEventDie))
        }
        RunAction::Combat(combat_action)
            if run
                .combat
                .as_ref()
                .is_some_and(|combat| position::commits_die_lock(combat, combat_action)) =>
        {
            Some(RunAction::Combat(CombatAction::LockDie))
        }
        _ => None,
    };

    if let Some(lock) = lock {
        if let Some(observer) = observe.as_deref_mut() {
            let locked = next.clone().step(&lock)?;
            observer(&next, &lock, &locked)?;
            Ok(locked)
        } else {
            next.step(&lock)
        }
    } else {
        Ok(next)
    }
}

fn label_decisions<S>(
    decisions: Vec<PendingStrategic<S>>,
    floors: usize,
    bosses: usize,
    course_floors: usize,
    win: f64,
) -> Vec<StrategicDecisionRecord<S>> {
    let mut rows = Vec::with_capacity(decisions.len());
    let mut next_floors = floors;
    let mut next_bosses = bosses;
    let mut done = true;

    for decision in decisions.into_iter().rev() {
        let step_progress = progress(
            next_floors.saturating_sub(decision.floors),
            next_bosses.saturating_sub(decision.boss_clears),
            course_floors,
        );
        let step_win = if done { win } else { 0.0 };
        next_floors = decision.floors;
        next_bosses = decision.boss_clears;
        rows.push(StrategicDecisionRecord {
            frame: decision.frame,
            selected: decision.selected,
            behavior: decision.behavior,
            floors: decision.floors,
            boss_clears: decision.boss_clears,
            done,
            step_progress,
            step_win,
        });
        done = false;
    }

    rows.reverse();
    rows
}

fn credit_progress(progress: &mut CampaignProgress, run: &Run, next: &Run) {
    if next.region == run.region && next.bosses_defeated > run.bosses_defeated {
        progress.defeated_bosses.insert(run.region);
    }
    if matches!(next.phase, RunPhase::Travel | RunPhase::BossDefeated) {
        progress.cleared.insert((next.region, next.floor));
    } else if next.phase != RunPhase::Lost
        && next.region == run.region
        && next.floor > run.floor
        && run.floor > 0
    {
        progress.cleared.insert((run.region, run.floor));
    }
}

fn count_decision(mix: &mut DecisionMix, run: &Run, action: &RunAction, next: &Run) {
    match decision_kind(action, run.items.pending.as_ref()) {
        Some(DecisionKind::CardClaims) => mix.card_claims += 1,
        Some(DecisionKind::CardSkips) => mix.card_skips += 1,
        Some(DecisionKind::GoldClaims) => mix.gold_claims += 1,
        Some(DecisionKind::GoldSkips) => mix.gold_skips += 1,
        Some(DecisionKind::Rests) => mix.rests += 1,
        Some(DecisionKind::Smiths) => mix.smiths += 1,
        Some(DecisionKind::ShopBuys) => mix.shop_buys += 1,
        Some(DecisionKind::ShopRemovals) => mix.shop_removals += 1,
        None => {}
    }

    if next.phase == RunPhase::Encounter && next.floor > run.floor && is_elite_room(next) {
        mix.elites_entered += 1;
    }
}

#[derive(Debug, Clone, Copy)]
enum DecisionKind {
    CardClaims,
    CardSkips,
    GoldClaims,
    GoldSkips,
    Rests,
    Smiths,
    ShopBuys,
    ShopRemovals,
}

fn is_card_reward_kind(kind: RewardKind) -> bool {
    matches!(
        kind,
        RewardKind::Normal | RewardKind::UpgradedNormal | RewardKind::Rare
    )
}

fn is_card_deck_kind(kind: RunItemDeckKind) -> bool {
    matches!(
        kind,
        RunItemDeckKind::Normal | RunItemDeckKind::Rare | RunItemDeckKind::Colorless
    )
}

fn decision_kind(action: &RunAction, pending: Option<&RunItemPending>) -> Option<DecisionKind> {
    match action {
        RunAction::Reward(RewardAction::ClaimReward(
            kind,
            RewardClaim::Item(RunItemAction::ClaimRunReward(_)),
        )) if is_card_reward_kind(*kind) => Some(DecisionKind::CardClaims),
        RunAction::Reward(RewardAction::SkipReward(kind)) if is_card_reward_kind(*kind) => {
            Some(DecisionKind::CardSkips)
        }
        RunAction::Item(RunItemAction::ClaimRunReward(_))
        | RunAction::CombatItem(RunItemAction::ClaimRunReward(_)) => match pending {
            Some(RunItemPending::Pack { kind, .. }) if is_card_deck_kind(*kind) => {
                Some(DecisionKind::CardClaims)
            }
            _ => None,
        },
        RunAction::Item(RunItemAction::SkipRunReward)
        | RunAction::CombatItem(RunItemAction::SkipRunReward) => match pending {
            Some(RunItemPending::Pack { kind, .. }) if is_card_deck_kind(*kind) => {
                Some(DecisionKind::CardSkips)
            }
            Some(RunItemPending::Gold { .. }) => Some(DecisionKind::GoldSkips),
            _ => None,
        },
        RunAction::Item(RunItemAction::SkipEncounterReward(EncounterRewardKind::Normal))
        | RunAction::CombatItem(RunItemAction::SkipEncounterReward(EncounterRewardKind::Normal)) => {
            Some(DecisionKind::CardSkips)
        }
        RunAction::Reward(RewardAction::ClaimGoldReward) => Some(DecisionKind::GoldClaims),
        RunAction::Reward(RewardAction::SkipReward(RewardKind::Gold)) => {
            Some(DecisionKind::GoldSkips)
        }
        RunAction::Item(RunItemAction::ClaimGold)
        | RunAction::CombatItem(RunItemAction::ClaimGold) => Some(DecisionKind::GoldClaims),
        RunAction::Item(RunItemAction::SkipEncounterGold)
        | RunAction::CombatItem(RunItemAction::SkipEncounterGold) => Some(DecisionKind::GoldSkips),
        RunAction::Rest => Some(DecisionKind::Rests),
        RunAction::Smith(_) => Some(DecisionKind::Smiths),
        RunAction::Shop(ShopAction::BuyShopItem(_)) => Some(DecisionKind::ShopBuys),
        RunAction::Shop(ShopAction::ShopRemove(_)) => Some(DecisionKind::ShopRemovals),
        _ => None,
    }
}

fn is_elite_room(run: &Run) -> bool {
    let Some(pos) = run.position.as_deref() else {
        return false;
    };
    let Some(map) = run.maps.get(&run.region) else {
        return false;
    };
    map.room(pos).is_ok_and(|r| r.kind == RoomKind::Elite)
}

pub(crate) fn strategic_action_pairs(
    run: &Run,
    cache: &StaticObservationCache,
) -> Result<StrategicActions, String> {
    let actions = strategic_run_actions(run)?;
    if actions.len() <= 1 {
        return Ok(match actions.into_iter().next() {
            Some(action) => StrategicActions::Forced(action),
            None => StrategicActions::Empty,
        });
    }
    let pairs = run_action_pairs_with_cache(run, actions, cache)?;
    match pairs.len() {
        0 => Ok(StrategicActions::Empty),
        1 => Ok(StrategicActions::Forced(
            pairs.into_iter().next().unwrap().engine_action,
        )),
        _ => Ok(StrategicActions::Choices(pairs)),
    }
}

pub(crate) enum StrategicActions {
    Empty,
    Forced(RunAction),
    Choices(Vec<StrategicActionPair>),
}

fn strategic_run_actions(run: &Run) -> Result<Vec<RunAction>, String> {
    let mut actions = run.legal_actions()?;
    actions.sort_by_cached_key(run_action_elixir_term);
    if let Some(a) = actions.iter().find(|a| {
        matches!(
            a,
            RunAction::Reward(RewardAction::ClaimGoldReward)
                | RunAction::Item(RunItemAction::ClaimGold)
        )
    }) {
        return Ok(vec![a.clone()]);
    }
    if let Some(a) = actions.iter().find(|a| {
        matches!(
            a,
            RunAction::Reward(RewardAction::RevealReward(_))
                | RunAction::Item(RunItemAction::RevealEncounterReward(_))
        )
    }) {
        return Ok(vec![a.clone()]);
    }
    if actions.contains(&RunAction::AdvanceRegion) {
        if let Some(pos) = actions.iter().position(|a| *a == RunAction::EndRun) {
            actions.remove(pos);
        }
    }
    Ok(actions)
}

/// Selects the deterministic combat-item handoff action matching
/// `SpireML.Strategic.Runner.bridge_action/1`.
pub fn bridge_action(actions: &[RunAction]) -> RunAction {
    actions
        .iter()
        .min_by_key(|action| (bridge_priority(action), run_action_elixir_term(action)))
        .expect("bridge_action called with non-empty actions")
        .clone()
}

fn bridge_priority(action: &RunAction) -> u8 {
    match action {
        RunAction::OpenCombatItem | RunAction::ResumeCombatItem => 0,
        RunAction::CombatItem(
            RunItemAction::Shared(CombatAction::ClaimPotionOffer(_))
            | RunItemAction::ClaimRunReward(_)
            | RunItemAction::BuyItem
            | RunItemAction::ClaimGold,
        ) => 1,
        RunAction::CombatItem(RunItemAction::Shared(
            CombatAction::SkipPotionOffer(_)
            | CombatAction::DiscardPotion(_)
            | CombatAction::UsePotion(_),
        )) => 3,
        _ => 2,
    }
}

// ---------------------------------------------------------------------------
// Exact Elixir Term Ordering for RunAction & RunActionRef
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use std::sync::Arc;

    fn load_catalog() -> Arc<BoardGameCatalog> {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));
        let _ = StaticObservationCache::init_global(&cat);
        cat
    }

    #[test]
    fn strategic_opening_observation_previews_and_frame_ignore_hidden_rng() {
        let cat = load_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let base = Run::board_game_seeded(
            Arc::clone(&cat),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        let mut expected: Option<(
            Value,
            Vec<RunActionRef>,
            Vec<crate::consequence::RunConsequence>,
            crate::tensor::PreparedFrame,
        )> = None;
        for seed in [17, 991, 42_101] {
            let mut run = base.clone();
            run.rng = Rng::new(seed);
            run.items.state.rng = Rng::new(seed.wrapping_mul(31));
            let observation = observe_run_with_cache(&run, cache).unwrap();
            let pairs = match strategic_action_pairs(&run, cache).unwrap() {
                StrategicActions::Choices(pairs) => pairs,
                _ => panic!("opening must present strategic choices"),
            };
            let refs: Vec<_> = pairs.iter().map(|pair| pair.public_ref.clone()).collect();
            let previews = pairs
                .iter()
                .map(
                    |pair| match Consequence::preview_run(&run, &pair.engine_action).unwrap() {
                        RunOrCombatConsequence::Run(preview) => preview,
                        RunOrCombatConsequence::Combat(_) => {
                            panic!("opening preview is run scoped")
                        }
                    },
                )
                .collect::<Vec<_>>();
            for pair in &pairs {
                assert!(run.legal_actions().unwrap().contains(&pair.engine_action));
                run.clone()
                    .step(&pair.engine_action)
                    .expect("paired action steps");
            }
            let frame = crate::run_features::prepare_run_frame(&observation, &refs, &previews)
                .expect("prepare strategic frame");
            let current = (observation, refs, previews, frame);
            if let Some(expected) = &expected {
                let changed_observation_fields = current
                    .0
                    .as_object()
                    .unwrap()
                    .iter()
                    .filter(|(key, value)| expected.0.get(*key) != Some(*value))
                    .map(|(key, _)| key.as_str())
                    .collect::<Vec<_>>();
                assert!(
                    changed_observation_fields.is_empty(),
                    "run observation changed: {changed_observation_fields:?}"
                );
                assert_eq!(&current.1, &expected.1, "public references changed");
                assert_eq!(&current.2, &expected.2, "run previews changed");
                assert_eq!(&current.3, &expected.3, "prepared frame changed");
            } else {
                expected = Some(current);
            }
        }
    }

    #[test]
    fn strategic_upgrade_choices_ignore_candidate_and_hidden_supply_order() {
        use crate::run_items::{RunItemPending, RunOfferCardOp};

        let cat = load_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let mut base = Run::board_game_seeded(
            Arc::clone(&cat),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        for _ in 0..12 {
            if base.items.settled() {
                break;
            }
            let legal = base.legal_actions().unwrap();
            base = base.step(&legal[0]).unwrap();
        }
        assert!(base.items.settled());
        base.opening = None;
        let campfire = base.maps[&base.region]
            .rooms
            .values()
            .find(|room| room.kind == RoomKind::Campfire)
            .unwrap()
            .clone();
        base.phase = RunPhase::Room;
        base.floor = campfire.row;
        base.position = Some(campfire.key);
        let candidates = base
            .items
            .deck
            .iter()
            .filter(|copy| {
                base.items
                    .catalog
                    .card_in_state(&base.items.state, copy)
                    .unwrap()
                    .upgrade
                    .is_some()
            })
            .take(4)
            .cloned()
            .collect::<Vec<_>>();
        assert_eq!(candidates.len(), 4);
        let mut expected: Option<(
            Value,
            Vec<RunActionRef>,
            Vec<crate::consequence::RunConsequence>,
            crate::tensor::PreparedFrame,
        )> = None;
        for reverse in [false, true] {
            let mut run = base.clone();
            let mut candidate_order = candidates.clone();
            if reverse {
                candidate_order.reverse();
                run.items.deck.reverse();
                run.items.state.rng = Rng::new(901);
                run.rng = Rng::new(902);
                for deck in run.items.decks.values_mut() {
                    deck.reverse();
                }
                if let Some(deck) = &mut run.items.state.potion_deck {
                    deck.make_mut().reverse();
                }
                for deck in run.event_decks.values_mut() {
                    deck.reverse();
                }
                for deck in run.encounter_decks.values_mut() {
                    deck.first.reverse();
                    deck.combat.reverse();
                    deck.elite.reverse();
                    if deck.boss.len() > 1 {
                        deck.boss[1..].reverse();
                    }
                }
            }
            run.items.pending = Some(RunItemPending::Cards {
                op: RunOfferCardOp::UpgradeCards,
                candidates: candidate_order,
                minimum: 2,
                maximum: 2,
            });
            let observation = observe_run_with_cache(&run, cache).unwrap();
            let pairs = match strategic_action_pairs(&run, cache).unwrap() {
                StrategicActions::Choices(pairs) => pairs,
                _ => panic!("multi-card upgrade must present choices"),
            };
            let refs = pairs
                .iter()
                .map(|pair| pair.public_ref.clone())
                .collect::<Vec<_>>();
            let previews = pairs
                .iter()
                .map(
                    |pair| match Consequence::preview_run(&run, &pair.engine_action).unwrap() {
                        RunOrCombatConsequence::Run(preview) => preview,
                        RunOrCombatConsequence::Combat(_) => {
                            panic!("upgrade preview is run scoped")
                        }
                    },
                )
                .collect::<Vec<_>>();
            for pair in &pairs {
                assert!(run.legal_actions().unwrap().contains(&pair.engine_action));
                run.clone()
                    .step(&pair.engine_action)
                    .expect("candidate ordered action steps");
            }
            let frame = crate::run_features::prepare_run_frame(&observation, &refs, &previews)
                .expect("prepare multi-card strategic frame");
            let current = (observation, refs, previews, frame);
            if let Some(expected) = &expected {
                let changed_observation_fields = current
                    .0
                    .as_object()
                    .unwrap()
                    .iter()
                    .filter(|(key, value)| expected.0.get(*key) != Some(*value))
                    .map(|(key, _)| key.as_str())
                    .collect::<Vec<_>>();
                assert!(
                    changed_observation_fields.is_empty(),
                    "run observation changed: {changed_observation_fields:?}"
                );
                assert_eq!(&current.1, &expected.1, "public references changed");
                assert_eq!(&current.2, &expected.2, "run previews changed");
                assert_eq!(&current.3, &expected.3, "prepared frame changed");
            } else {
                expected = Some(current);
            }
        }
    }

    #[test]
    fn remaining_deck_is_public_but_hidden_order_and_rng_are_invariant() {
        let bg = load_catalog();
        let cache = StaticObservationCache::get_or_init_global(&bg).unwrap();
        let mut run = Run::board_game_seeded(
            Arc::clone(&bg),
            crate::run_decks::Character::Ironclad,
            crate::run::BoardGameOptions {
                seed: 101,
                ascension: 0,
                ..Default::default()
            },
        )
        .unwrap();
        for _ in 0..25 {
            if run.phase == RunPhase::Combat {
                break;
            }
            let acts = run.legal_actions().unwrap();
            let act = acts
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom(_) | RunAction::BeginCombat))
                .unwrap_or(&acts[0])
                .clone();
            run = run.step(&act).unwrap();
        }
        let mut c = run.combat.expect("active combat");
        while c.phase != CombatPhase::Play {
            let acts = c.legal_actions().unwrap();
            let (next, _) = c.step(&acts[0]).unwrap();
            c = next;
        }
        use crate::experience::TokenDictionary;
        use crate::features::{prepare_combat_fast_frame, prepare_combat_frame_direct};

        let mut zones = c.state.zones(&c.player).unwrap().clone();
        assert!(zones.draw.len() >= 4);
        zones.known_top = zones.draw.iter().rev().take(2).cloned().collect();
        zones.discard.extend(zones.hand.drain(..3));
        c.state.put_zones(&c.player, zones.clone()).unwrap();

        let raw = crate::model_observation::observe_combat_with_cache(&c, cache).unwrap();
        let frame = position::previews_with_cache(&c, cache, FrameOptions::default()).unwrap();
        let prepared =
            prepare_combat_frame_direct(&c, &frame.actions, &frame.previews, cache).unwrap();
        let fast = prepare_combat_fast_frame(&c, &frame.actions, &frame.previews, cache).unwrap();
        assert_eq!(frame.actions.len(), frame.previews.len());
        assert!(frame.actions.windows(2).all(|pair| pair[0] < pair[1]));
        assert_eq!(prepared.entities[0].fields[0], 1.0, "context is slot 0");
        assert_eq!(prepared.actors.len(), 1 + c.enemy_order.len());
        assert!(prepared
            .actors
            .iter()
            .all(|&slot| slot > 0 && (slot as usize) < prepared.entities.len()));
        assert!(prepared.actions.iter().flat_map(|a| &a.joins).all(|join| {
            join.channel >= 0
                && join.channel < 3
                && join.slot >= 0
                && (join.slot as usize) < prepared.entities.len()
        }));
        let mut dictionary = TokenDictionary::new();
        let recording = dictionary.encode_shared_frame(&prepared);
        let mut memo = TriggerMemo::new();
        let key = combat_obs_key(&c, cache, &mut memo).unwrap();
        let potions = crate::campaign_self_play::default_potion_pool(&bg).unwrap();
        let belief = belief::prepare(&c, Some(&potions)).unwrap();
        assert_eq!(belief.top, zones.known_top);
        assert_eq!(belief.hidden.len() + belief.top.len(), zones.draw.len());
        let public = &raw["state"]["zones"][&c.player];
        assert_eq!(
            public["known_draw"]["items"],
            serde_json::json!(belief.hidden)
        );
        assert_eq!(public["known_top"]["items"], serde_json::json!(belief.top));

        let tail_len = zones.draw.len() - zones.known_top.len();
        for (reverse_draw, reverse_discard, change_rng) in [
            (true, false, false),
            (false, true, false),
            (false, false, true),
            (true, true, true),
        ] {
            let mut variant = c.clone();
            let mut variant_zones = zones.clone();
            if reverse_draw {
                variant_zones.draw[..tail_len].reverse();
            }
            if reverse_discard {
                variant_zones.discard.swap(0, 1);
            }
            if change_rng {
                variant.state.rng = Rng::new(783);
            }
            variant.state.put_zones(&c.player, variant_zones).unwrap();
            assert_ne!(variant.state, c.state);
            assert_eq!(
                raw,
                crate::model_observation::observe_combat_with_cache(&variant, cache).unwrap()
            );
            let other_frame =
                position::previews_with_cache(&variant, cache, FrameOptions::default()).unwrap();
            assert_eq!(frame, other_frame);
            assert_eq!(key, combat_obs_key(&variant, cache, &mut memo).unwrap());
            let other_belief = belief::prepare(&variant, Some(&potions)).unwrap();
            assert_eq!(belief, other_belief);
            assert_eq!(
                belief::sample_prepared(&c, &belief, &mut Rng::new(32)).unwrap(),
                belief::sample_prepared(&variant, &other_belief, &mut Rng::new(32)).unwrap()
            );
            let recorded = prepare_combat_frame_direct(
                &variant,
                &other_frame.actions,
                &other_frame.previews,
                cache,
            )
            .unwrap();
            assert_eq!(prepared, recorded);
            let mut other_dictionary = TokenDictionary::new();
            assert_eq!(recording, other_dictionary.encode_shared_frame(&recorded));
            assert_eq!(dictionary.entries(), other_dictionary.entries());
            assert_eq!(
                fast,
                prepare_combat_fast_frame(
                    &variant,
                    &other_frame.actions,
                    &other_frame.previews,
                    cache,
                )
                .unwrap()
            );
        }

        // A multi-card discard choice must also present the same selections in both states.
        use crate::ast::{CardFilter, ChooseCards, Condition, Quantity, Rule, Target};
        let spec = ChooseCards {
            owner: Target::Id(c.player.clone()),
            zone: "discard".to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", 2),
            maximum: Quantity::literal("count", 2),
            order_by: "source".to_owned(),
            timing: "immediate".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::empty_sequence()),
            after_selection: None,
        };
        let mut choice = c.clone();
        let mut choice_permuted = c.clone();
        let mut choice_zones = zones.clone();
        choice_zones.discard.swap(0, 1);
        choice_permuted
            .state
            .put_zones(&c.player, choice_zones)
            .unwrap();
        for combat in [&mut choice, &mut choice_permuted] {
            (combat.state, _) = crate::choices::Choices::suspend_choose_cards(
                combat.state.clone(),
                &spec,
                Some(&combat.catalog),
                &crate::enemies::m2b_host(),
            )
            .unwrap();
            assert_eq!(combat.legal_actions().unwrap().len(), 3);
        }
        assert_eq!(
            crate::model_observation::observe_combat_with_cache(&choice, cache).unwrap(),
            crate::model_observation::observe_combat_with_cache(&choice_permuted, cache).unwrap()
        );
        assert_eq!(
            position::previews_with_cache(&choice, cache, FrameOptions::default()).unwrap(),
            position::previews_with_cache(&choice_permuted, cache, FrameOptions::default())
                .unwrap(),
        );

        // Public order is significant. The two known cards stay out of the unordered tail.
        let mut reordered = c.clone();
        zones.known_top.reverse();
        zones.draw[tail_len..].reverse();
        reordered.state.put_zones(&c.player, zones).unwrap();
        assert_ne!(key, combat_obs_key(&reordered, cache, &mut memo).unwrap());
        let reordered_frame =
            position::previews_with_cache(&reordered, cache, FrameOptions::default()).unwrap();
        assert_ne!(
            raw,
            crate::model_observation::observe_combat_with_cache(&reordered, cache).unwrap()
        );
        assert_ne!(
            prepared,
            prepare_combat_frame_direct(
                &reordered,
                &reordered_frame.actions,
                &reordered_frame.previews,
                cache
            )
            .unwrap()
        );
        assert_ne!(
            fast,
            prepare_combat_fast_frame(
                &reordered,
                &reordered_frame.actions,
                &reordered_frame.previews,
                cache,
            )
            .unwrap()
        );

        let mut partial = c.clone();
        let mut zones = partial.state.zones(&c.player).unwrap().clone();
        let unavailable = zones.draw[0].clone();
        zones.known_draw.retain(|copy| copy != &unavailable);
        partial.state.put_zones(&c.player, zones.clone()).unwrap();
        let partial_frame =
            position::previews_with_cache(&partial, cache, FrameOptions::default()).unwrap();
        let partial_prepared = prepare_combat_frame_direct(
            &partial,
            &partial_frame.actions,
            &partial_frame.previews,
            cache,
        )
        .unwrap();
        let partial_fast = prepare_combat_fast_frame(
            &partial,
            &partial_frame.actions,
            &partial_frame.previews,
            cache,
        )
        .unwrap();
        assert_eq!(partial_prepared.entities.len() + 1, prepared.entities.len());
        assert!(!belief::accounted(&partial).unwrap());
        assert!(belief::prepare(&partial, Some(&potions)).is_err());
        assert!(
            crate::model_observation::observe_combat_with_cache(&partial, cache).unwrap()["cards"]
                .get(&unavailable)
                .is_none()
        );

        let mut other_hidden = partial.clone();
        let hidden_card = other_hidden
            .catalog
            .instantiate(&mut other_hidden.state, bg.cards["BGDazed"].clone())
            .unwrap();
        zones.draw[0] = hidden_card.clone();
        other_hidden.state.put_zones(&c.player, zones).unwrap();
        let other_frame =
            position::previews_with_cache(&other_hidden, cache, FrameOptions::default()).unwrap();
        let other_prepared = prepare_combat_frame_direct(
            &other_hidden,
            &other_frame.actions,
            &other_frame.previews,
            cache,
        )
        .unwrap();
        let other_fast = prepare_combat_fast_frame(
            &other_hidden,
            &other_frame.actions,
            &other_frame.previews,
            cache,
        )
        .unwrap();
        assert_eq!(partial_frame, other_frame);
        assert_eq!(partial_prepared, other_prepared);
        assert_eq!(partial_fast, other_fast);
        assert_eq!(
            crate::model_observation::observe_combat_with_cache(&partial, cache).unwrap(),
            crate::model_observation::observe_combat_with_cache(&other_hidden, cache).unwrap()
        );
        assert!(
            crate::model_observation::observe_combat_with_cache(&other_hidden, cache).unwrap()
                ["cards"]
                .get(&hidden_card)
                .is_none()
        );
        assert_eq!(
            combat_obs_key(&partial, cache, &mut memo).unwrap(),
            combat_obs_key(&other_hidden, cache, &mut memo).unwrap(),
        );
    }
}
