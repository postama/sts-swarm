//! Single-player PUCT MCTS search over public observation keys, matching
//! `SpireML.Tactical.Search` (`ml/portable/tactical/search.ex`).
//!
//! Each simulation samples one hidden deck/discard/potion order and one engine
//! chance stream via [`crate::belief`]. Different outcomes of an action reach
//! different public observation nodes; tree nodes are keyed strictly by
//! [`crate::model_observation::ObservationKey`] (never hidden state or RNG).

use std::collections::HashMap;

use crate::baseline;
use crate::belief::{self, KnownDeck};
use crate::features::prepare_combat_frame_direct;
use crate::model_observation::{
    combat_obs_key, CombatActionRef, CombatObsKey, StaticObservationCache,
};
use crate::nn::{Prediction, Stw2Model};
use crate::position::{self, ActionPreview, DirectPositionFrame, FrameOptions, PositionFrame};
use crate::rng::Rng;
use crate::tensor::tactical_vocab;
use crate::types::Combat;

/// Default MCTS search depth (`@depth` in `CampaignSelfPlay`).
pub const DEFAULT_SEARCH_DEPTH: usize = 32;

/// Default PUCT exploration constant (`1.4` in `SpireML.Tactical.Search`).
pub const DEFAULT_EXPLORATION: f64 = 1.4;

/// Configuration for single-player PUCT search.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SearchConfig {
    pub simulations: usize,
    pub depth: usize,
    pub exploration: f64,
    pub dirichlet_noise: bool,
    pub frame_options: FrameOptions,
}

impl Default for SearchConfig {
    fn default() -> Self {
        Self {
            simulations: 32,
            depth: DEFAULT_SEARCH_DEPTH,
            exploration: DEFAULT_EXPLORATION,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        }
    }
}

/// Policy and two-head value (`[win, hp_fraction]`) returned by a tactical guide.
#[derive(Debug, Clone, PartialEq)]
pub struct SearchGuideOutput {
    pub policy: Vec<f64>,
    pub value: [f64; 2],
}

impl From<Prediction> for SearchGuideOutput {
    fn from(pred: Prediction) -> Self {
        Self {
            policy: pred.policy.into_iter().map(f64::from).collect(),
            value: [f64::from(pred.value[0]), f64::from(pred.value[1])],
        }
    }
}

/// Result of running PUCT search from a combat decision root.
#[derive(Debug, Clone, PartialEq)]
pub struct SearchResult {
    pub action: CombatActionRef,
    pub visits: Vec<(CombatActionRef, usize)>,
    pub policy: Vec<f64>,
}

#[derive(Debug, Clone)]
struct SearchEdge {
    action: CombatActionRef,
    prior: f64,
    visits: usize,
    total: f64,
}

#[derive(Debug, Clone)]
struct SearchNode {
    edges: Vec<SearchEdge>,
    visits: usize,
    total: f64,
    initial: f64,
}

/// Scalarized tactical utility matching `SpireML.Tactical.Search.utility/1`.
#[inline]
pub fn utility(value: [f64; 2]) -> f64 {
    0.8 * value[0] + 0.2 * value[1]
}

/// Runs single-player PUCT search using the process-global [`StaticObservationCache`]
/// (or an empty cache if uninitialized).
pub fn run_search<F>(
    combat: &Combat,
    known: &KnownDeck,
    root_frame: Option<&PositionFrame>,
    rng: &mut Rng,
    guide: &mut F,
    config: &SearchConfig,
) -> Result<SearchResult, String>
where
    F: FnMut(&PositionFrame) -> Result<SearchGuideOutput, String>,
{
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    run_search_with_cache(combat, known, root_frame, rng, guide, config, cache)
}

/// Runs single-player PUCT search directly against an in-memory [`Stw2Model`],
/// avoiding any `STI2` base64/JSON round-trip and JSON observation materialization.
pub fn run_search_with_model(
    combat: &Combat,
    known: &KnownDeck,
    root_frame: Option<&PositionFrame>,
    rng: &mut Rng,
    model: &Stw2Model,
    config: &SearchConfig,
    cache: &StaticObservationCache,
) -> Result<SearchResult, String> {
    let vocab = tactical_vocab();
    let root_direct = root_frame.map(|f| DirectPositionFrame {
        actions: f.actions.clone(),
        previews: f.previews.clone(),
    });
    let mut guide = |c: &Combat,
                     actions: &[CombatActionRef],
                     previews: &[ActionPreview]|
     -> Result<SearchGuideOutput, String> {
        let prepared = prepare_combat_frame_direct(c, actions, previews, cache)?;
        let pred = model.try_predict_frame(&prepared, vocab)?;
        Ok(SearchGuideOutput::from(pred))
    };
    run_search_direct(
        combat,
        known,
        root_direct.as_ref(),
        rng,
        &mut guide,
        config,
        cache,
    )
}

/// Runs single-player PUCT search with an explicit [`StaticObservationCache`].
///
/// If `!belief::accounted(combat, known)?`, falls back to
/// [`baseline::greedy_action`] with a 1-hot policy without consuming `rng`.
pub fn run_search_with_cache<F>(
    combat: &Combat,
    known: &KnownDeck,
    root_frame: Option<&PositionFrame>,
    rng: &mut Rng,
    guide: &mut F,
    config: &SearchConfig,
    cache: &StaticObservationCache,
) -> Result<SearchResult, String>
where
    F: FnMut(&PositionFrame) -> Result<SearchGuideOutput, String>,
{
    let owned_root;
    let root = match root_frame {
        Some(frame) => frame,
        None => {
            owned_root = position::frame_with_cache(combat, cache, config.frame_options)?;
            &owned_root
        }
    };

    let root_direct = DirectPositionFrame {
        actions: root.actions.clone(),
        previews: root.previews.clone(),
    };
    let mut is_root = true;
    let mut direct_guide = |c: &Combat,
                            _actions: &[CombatActionRef],
                            _previews: &[ActionPreview]|
     -> Result<SearchGuideOutput, String> {
        if is_root {
            is_root = false;
            return guide(root);
        }
        let frame = position::frame_with_cache(c, cache, config.frame_options)?;
        guide(&frame)
    };
    run_search_direct(
        combat,
        known,
        Some(&root_direct),
        rng,
        &mut direct_guide,
        config,
        cache,
    )
}

/// Zero-JSON-observation PUCT search using typed [`CombatObsKey`] transposition keys
/// and direct `(Combat, actions, previews)` guide evaluation.
pub fn run_search_direct<F>(
    combat: &Combat,
    known: &KnownDeck,
    root_frame: Option<&DirectPositionFrame>,
    rng: &mut Rng,
    guide: &mut F,
    config: &SearchConfig,
    cache: &StaticObservationCache,
) -> Result<SearchResult, String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    let owned_root;
    let root = match root_frame {
        Some(frame) => frame,
        None => {
            owned_root = position::previews_with_cache(combat, cache, config.frame_options)?;
            &owned_root
        }
    };

    if config.simulations == 0
        || config.depth == 0
        || root.actions.is_empty()
        || position::is_terminal(combat)
    {
        return Err(
            "search requires a decision and positive simulation and depth limits".to_owned(),
        );
    }

    if !belief::accounted(combat, known)? {
        let best = baseline::greedy_action_direct(&combat.player, &root.actions, &root.previews)?;
        let visits: Vec<(CombatActionRef, usize)> = root
            .actions
            .iter()
            .map(|a| {
                let count = if *a == best { config.simulations } else { 0 };
                (a.clone(), count)
            })
            .collect();
        let policy: Vec<f64> = root
            .actions
            .iter()
            .map(|a| if *a == best { 1.0 } else { 0.0 })
            .collect();
        return Ok(SearchResult {
            action: best,
            visits,
            policy,
        });
    }

    let prepared_belief = belief::prepare(combat, known)?;

    // Exact RNG stream parity with `SpireML.Tactical.Search.run/5`:
    // 1) Draw 1 next53 for root edge shuffle.
    // 2) Evaluate root guide.
    // 3) Apply Dirichlet(1.0) noise (consuming N rng.random() draws) or floor_priors.
    let shuffle_seed = rng.next53() as i64;
    let root_pred = guide(combat, &root.actions, &root.previews)?;
    if root_pred.policy.len() != root.actions.len() {
        return Err(format!(
            "tactical guide returned {} priors for {} actions",
            root_pred.policy.len(),
            root.actions.len()
        ));
    }

    let priors = if config.dirichlet_noise {
        noisy_priors(&root_pred.policy, rng)
    } else {
        floor_priors(&root_pred.policy)
    };

    let mut trigger_memo = HashMap::new();
    let (root_key, _) = combat_obs_key(combat, cache, &mut trigger_memo)?;
    let mut tree: HashMap<CombatObsKey, SearchNode> = HashMap::new();
    let mut root_shuffle_rng = Rng::new(shuffle_seed);
    tree.insert(
        root_key.clone(),
        make_node(
            &root.actions,
            &priors,
            root_pred.value,
            &mut root_shuffle_rng,
        ),
    );

    // 4) Run `simulations` determinized rollouts.
    for _ in 0..config.simulations {
        let sim_seed = rng.next53() as i64;
        let mut local_rng = Rng::new(sim_seed);
        let sample = belief::sample_prepared(combat, &prepared_belief, &mut local_rng)?;
        let _value = visit_direct(
            sample,
            &mut tree,
            guide,
            &mut local_rng,
            config.depth,
            config.exploration,
            cache,
            config.frame_options,
            &mut trigger_memo,
        )?;
    }

    let root_node = tree
        .get(&root_key)
        .ok_or_else(|| "search tree missing root observation".to_owned())?;

    // First-wins argmax on `(edge.visits, edge.total)`, matching Elixir `Enum.max_by`.
    let mut best_edge = &root_node.edges[0];
    for edge in root_node.edges.iter().skip(1) {
        if edge.visits > best_edge.visits
            || (edge.visits == best_edge.visits && edge.total > best_edge.total)
        {
            best_edge = edge;
        }
    }
    let best_action = best_edge.action.clone();

    let visits_by_action: HashMap<&CombatActionRef, usize> = root_node
        .edges
        .iter()
        .map(|edge| (&edge.action, edge.visits))
        .collect();

    let budget_f = config.simulations as f64;
    let mut visits = Vec::with_capacity(root.actions.len());
    let mut policy = Vec::with_capacity(root.actions.len());
    for action in &root.actions {
        let count = *visits_by_action
            .get(action)
            .ok_or_else(|| "search root missing edge for legal action".to_owned())?;
        visits.push((action.clone(), count));
        policy.push((count as f64) / budget_f);
    }

    Ok(SearchResult {
        action: best_action,
        visits,
        policy,
    })
}

type TriggerMemo = HashMap<(usize, Vec<String>, Vec<(String, i64)>, Vec<(String, i64)>), String>;

#[allow(clippy::too_many_arguments)]
fn visit_direct<F>(
    combat: Combat,
    tree: &mut HashMap<CombatObsKey, SearchNode>,
    guide: &mut F,
    local_rng: &mut Rng,
    depth: usize,
    exploration: f64,
    cache: &StaticObservationCache,
    frame_options: FrameOptions,
    trigger_memo: &mut TriggerMemo,
) -> Result<[f64; 2], String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    if position::is_terminal(&combat) {
        return outcome_value(&combat);
    }

    let (key, actions) = combat_obs_key(&combat, cache, trigger_memo)?;
    if actions.is_empty() {
        return outcome_value(&combat);
    }

    if depth == 0 {
        let frame = position::previews_with_cache(&combat, cache, frame_options)?;
        let pred = guide(&combat, &frame.actions, &frame.previews)?;
        return Ok(pred.value);
    }

    if let Some(current) = tree.get(&key) {
        let first_play_value = if current.visits == 0 {
            current.initial
        } else {
            current.total / (current.visits as f64)
        };
        let parent_sqrt = ((current.visits + 1) as f64).sqrt();

        // First-wins argmax over edges, matching Elixir `Enum.max_by`.
        let mut best_idx = 0usize;
        let mut best_score = f64::NEG_INFINITY;
        for (idx, edge) in current.edges.iter().enumerate() {
            let mean = if edge.visits == 0 {
                first_play_value
            } else {
                edge.total / (edge.visits as f64)
            };
            let score = mean + exploration * edge.prior * parent_sqrt / ((edge.visits + 1) as f64);
            if idx == 0 || score > best_score {
                best_score = score;
                best_idx = idx;
            }
        }

        let action = current.edges[best_idx].action.clone();
        let next_combat = position::step_owned_with_cache(combat, &action, cache)?;
        let value = visit_direct(
            next_combat,
            tree,
            guide,
            local_rng,
            depth - 1,
            exploration,
            cache,
            frame_options,
            trigger_memo,
        )?;
        let score = utility(value);

        let node = tree
            .get_mut(&key)
            .ok_or_else(|| "search tree lost visited node".to_owned())?;
        let edge = &mut node.edges[best_idx];
        edge.visits += 1;
        edge.total += score;
        node.visits += 1;
        node.total += score;
        Ok(value)
    } else {
        let frame = position::previews_with_cache(&combat, cache, frame_options)?;
        let pred = guide(&combat, &frame.actions, &frame.previews)?;
        if pred.policy.len() != frame.actions.len() {
            return Err(format!(
                "tactical guide returned {} priors for {} actions",
                pred.policy.len(),
                frame.actions.len()
            ));
        }
        let priors = floor_priors(&pred.policy);
        let node = make_node(&frame.actions, &priors, pred.value, local_rng);
        tree.insert(key, node);
        Ok(pred.value)
    }
}

fn floor_priors(priors: &[f64]) -> Vec<f64> {
    let uniform = 0.1 / (priors.len() as f64);
    priors.iter().map(|&p| 0.9 * p + uniform).collect()
}

fn noisy_priors(priors: &[f64], rng: &mut Rng) -> Vec<f64> {
    let mut samples = Vec::with_capacity(priors.len());
    let mut total = 0.0;
    for _ in 0..priors.len() {
        let draw = rng.random();
        let s = -(draw.max(1.0e-12)).ln();
        total += s;
        samples.push(s);
    }
    priors
        .iter()
        .zip(samples.iter())
        .map(|(&p, &s)| 0.75 * p + 0.25 * s / total)
        .collect()
}

fn make_node(
    actions: &[CombatActionRef],
    priors: &[f64],
    value: [f64; 2],
    rng: &mut Rng,
) -> SearchNode {
    let mut edges: Vec<SearchEdge> = actions
        .iter()
        .zip(priors.iter())
        .map(|(action, &prior)| SearchEdge {
            action: action.clone(),
            prior,
            visits: 0,
            total: 0.0,
        })
        .collect();
    rng.shuffle(&mut edges);
    SearchNode {
        edges,
        visits: 0,
        total: 0.0,
        initial: utility(value),
    }
}

fn outcome_value(combat: &Combat) -> Result<[f64; 2], String> {
    let out = position::outcome(combat)?;
    Ok([if out.won { 1.0 } else { 0.0 }, out.hp_fraction])
}
