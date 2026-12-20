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
use crate::features::prepare_combat_fast_frame;
use crate::model_observation::{
    combat_obs_key, CombatActionRef, CombatObsKey, StaticObservationCache, TriggerMemo,
};
use crate::nn::{FastInferenceContext, Prediction, Stw2Model};
use crate::position::{self, ActionPreview, DirectPositionFrame, FrameOptions, PositionFrame};
use crate::rng::Rng;
use crate::types::Combat;

/// Default MCTS search depth (`@depth` in `CampaignSelfPlay`).
pub const DEFAULT_SEARCH_DEPTH: usize = 32;

/// Default PUCT exploration constant (`1.4` in `SpireML.Tactical.Search`).
pub const DEFAULT_EXPLORATION: f64 = 1.4;

/// Maximum consecutive mid-combat run-item suspensions resumed in a single search step.
const MAX_CONSECUTIVE_SUSPENSIONS: usize = 4;

/// Explicit tactical search boundary for a settled combat position.
///
/// Chance boundaries are resolved separately: root hidden state and engine RNG
/// are determinized per rollout via [`belief::sample_prepared`], and stepping an
/// action advances through any engine chance events to the next public boundary.
#[derive(Debug)]
enum SearchBoundary {
    /// Genuinely terminal combat (`CombatPhase::Won` or `CombatPhase::Lost`).
    Terminal,
    /// Live combat paused for an external run-item handoff (`state.run_item_request.is_some()`).
    Suspended,
    /// Live combat with exactly one legal public action.
    Forced {
        key: CombatObsKey,
        action: CombatActionRef,
    },
    /// Live combat with multiple legal public actions.
    Decision { key: CombatObsKey },
    /// Unexpected non-terminal, non-suspended combat with no legal actions.
    ClosedNonTerminal,
}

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
    let mut ctx = FastInferenceContext::new();
    let root_direct = root_frame.map(|f| DirectPositionFrame {
        actions: f.actions.clone(),
        previews: f.previews.clone(),
    });
    let mut guide = |c: &Combat,
                     actions: &[CombatActionRef],
                     previews: &[ActionPreview]|
     -> Result<SearchGuideOutput, String> {
        let prepared = prepare_combat_fast_frame(c, actions, previews, cache)?;
        let pred = model.predict_fast_frame(&prepared, &mut ctx)?;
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
        || position::is_suspended(combat)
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
            0,
            config.exploration,
            cache,
            config.frame_options,
            &mut trigger_memo,
        )?;
    }

    let root_node = tree
        .get(&root_key)
        .ok_or_else(|| "search tree missing root observation".to_owned())?;
    let total_visits: usize = root_node.edges.iter().map(|e| e.visits).sum();
    if total_visits != config.simulations {
        return Err(format!(
            "search root visits ({total_visits}) disagreed with simulation budget ({})",
            config.simulations
        ));
    }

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

fn classify_boundary(
    combat: &Combat,
    cache: &StaticObservationCache,
    trigger_memo: &mut TriggerMemo,
) -> Result<SearchBoundary, String> {
    if position::is_terminal(combat) {
        return Ok(SearchBoundary::Terminal);
    }
    if position::is_suspended(combat) {
        return Ok(SearchBoundary::Suspended);
    }
    let (key, mut actions) = combat_obs_key(combat, cache, trigger_memo)?;
    match actions.len() {
        0 => Ok(SearchBoundary::ClosedNonTerminal),
        1 => Ok(SearchBoundary::Forced {
            key,
            action: actions.pop().unwrap(),
        }),
        _ => Ok(SearchBoundary::Decision { key }),
    }
}

/// Resumes a determinized suspended combat under the conservative no-purchase
/// continuation (clearing `run_item_request` and running `Combat::resume_run_item`).
///
/// Because `combat` has already been determinized by [`belief::sample_prepared`],
/// resuming uses only public state and sampled uncertainty rather than live
/// concealed deck/discard/potion orders or live root RNG.
fn resume_suspended_combat(mut combat: Combat) -> Result<Combat, String> {
    combat.state.run_item_request = None;
    let (resumed, _) = combat.resume_run_item()?;
    Ok(resumed)
}

#[allow(clippy::too_many_arguments)]
fn visit_direct<F>(
    combat: Combat,
    tree: &mut HashMap<CombatObsKey, SearchNode>,
    guide: &mut F,
    local_rng: &mut Rng,
    depth: usize,
    suspended_hops: usize,
    exploration: f64,
    cache: &StaticObservationCache,
    frame_options: FrameOptions,
    trigger_memo: &mut TriggerMemo,
) -> Result<[f64; 2], String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    match classify_boundary(&combat, cache, trigger_memo)? {
        SearchBoundary::Terminal => outcome_value(&combat),
        SearchBoundary::ClosedNonTerminal => Err(
            "non-terminal combat has no legal actions and no pending run-item handoff".to_owned(),
        ),
        SearchBoundary::Suspended => {
            if suspended_hops >= MAX_CONSECUTIVE_SUSPENSIONS {
                return Err(
                    "exceeded consecutive combat suspension limit during search".to_owned()
                );
            }
            let resumed = resume_suspended_combat(combat)?;
            visit_direct(
                resumed,
                tree,
                guide,
                local_rng,
                depth,
                suspended_hops + 1,
                exploration,
                cache,
                frame_options,
                trigger_memo,
            )
        }
        SearchBoundary::Forced { key, action } => {
            if depth == 0 {
                let frame = position::previews_with_cache(&combat, cache, frame_options)?;
                let pred = guide(&combat, &frame.actions, &frame.previews)?;
                return Ok(pred.value);
            }

            if let Some(current) = tree.get(&key) {
                let mut updated = current.clone();
                let next_combat = position::step_owned_with_cache(combat, &action, cache)?;
                let value = visit_direct(
                    next_combat,
                    tree,
                    guide,
                    local_rng,
                    depth - 1,
                    0,
                    exploration,
                    cache,
                    frame_options,
                    trigger_memo,
                )?;
                let score = utility(value);

                let edge = &mut updated.edges[0];
                edge.visits += 1;
                edge.total += score;
                updated.visits += 1;
                updated.total += score;
                tree.insert(key, updated);
                Ok(value)
            } else {
                expand_node(
                    &combat,
                    key,
                    tree,
                    guide,
                    local_rng,
                    cache,
                    frame_options,
                )
            }
        }
        SearchBoundary::Decision { key } => {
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
                    let score =
                        mean + exploration * edge.prior * parent_sqrt / ((edge.visits + 1) as f64);
                    if idx == 0 || score > best_score {
                        best_score = score;
                        best_idx = idx;
                    }
                }

                // Snapshot the node before recursing so that on unwind we write back our own
                // single +1 update (matching Elixir's immutable Map.put/3 in SpireML.Tactical.Search).
                // This guarantees a same-observation cycle never double-counts visits on the root.
                let mut updated = current.clone();
                let action = updated.edges[best_idx].action.clone();
                let next_combat = position::step_owned_with_cache(combat, &action, cache)?;
                let value = visit_direct(
                    next_combat,
                    tree,
                    guide,
                    local_rng,
                    depth - 1,
                    0,
                    exploration,
                    cache,
                    frame_options,
                    trigger_memo,
                )?;
                let score = utility(value);

                let edge = &mut updated.edges[best_idx];
                edge.visits += 1;
                edge.total += score;
                updated.visits += 1;
                updated.total += score;
                tree.insert(key, updated);
                Ok(value)
            } else {
                expand_node(
                    &combat,
                    key,
                    tree,
                    guide,
                    local_rng,
                    cache,
                    frame_options,
                )
            }
        }
    }
}

fn expand_node<F>(
    combat: &Combat,
    key: CombatObsKey,
    tree: &mut HashMap<CombatObsKey, SearchNode>,
    guide: &mut F,
    local_rng: &mut Rng,
    cache: &StaticObservationCache,
    frame_options: FrameOptions,
) -> Result<[f64; 2], String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    let frame = position::previews_with_cache(combat, cache, frame_options)?;
    let pred = guide(combat, &frame.actions, &frame.previews)?;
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
    use crate::run_decks::Character;
    use std::sync::Arc;

    #[test]
    fn standalone_run_search_with_uncached_pattern_and_potion_sums_to_budget() {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));

        let mut run = Run::board_game_seeded(
            Arc::clone(&cat),
            Character::Ironclad,
            BoardGameOptions {
                seed: 7,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        for _ in 0..10 {
            if run.phase == RunPhase::Combat {
                break;
            }
            let actions = run.legal_actions().expect("legal_actions");
            let chosen = actions
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom { .. }))
                .unwrap_or(&actions[0])
                .clone();
            run = run.step(&chosen).expect("step");
        }
        let mut combat = run.combat.expect("combat");
        let mut custom_potion = cat.potions.values().next().unwrap().clone();
        custom_potion.key = "uncached_search_potion".to_owned();
        combat
            .state
            .potions
            .entry(combat.player.clone())
            .or_default()
            .items
            .push(custom_potion.clone());
        if let Some(enemy_id) = combat.enemy_order.first().cloned() {
            let mut rules = (*combat.enemy_rules).clone();
            if let Some(pattern) = rules.get_mut(&enemy_id) {
                if let Some(mv) = pattern.script.first_mut() {
                    mv.next_index = Some(0);
                }
            }
            combat.enemy_rules = crate::types::SharedEnemyRules::new(rules);
        }

        let z = &combat.state.zones[&combat.player];
        let mut deck = Vec::new();
        deck.extend(z.draw.iter().cloned());
        deck.extend(z.hand.iter().cloned());
        deck.extend(z.discard.iter().cloned());
        let mut potion_pool = combat
            .state
            .potion_deck
            .as_deref()
            .cloned()
            .unwrap_or_default();
        if let Some(inv) = combat.state.potions.get(&combat.player) {
            potion_pool.extend(inv.items.iter().cloned());
        }
        let known = KnownDeck::with_potion_pool(deck, potion_pool);
        let config = SearchConfig {
            simulations: 6,
            depth: 8,
            ..SearchConfig::default()
        };
        let mut rng = Rng::new(123);
        let mut guide = |frame: &PositionFrame| -> Result<SearchGuideOutput, String> {
            let n = frame.actions.len().max(1);
            Ok(SearchGuideOutput {
                policy: vec![1.0 / n as f64; frame.actions.len()],
                value: [0.5, 0.5],
            })
        };
        // Exercise run_search_with_cache with an explicitly empty cache to test cache-miss stability.
        let empty_cache = StaticObservationCache::new();
        let result = run_search_with_cache(
            &combat,
            &known,
            None,
            &mut rng,
            &mut guide,
            &config,
            &empty_cache,
        )
        .expect("run_search_with_cache");
        let total_visits: usize = result.visits.iter().map(|(_, v)| *v).sum();
        assert_eq!(total_visits, 6);
        assert!(result.policy.iter().sum::<f64>() > 0.99);
    }

    #[test]
    fn root_revisit_cycle_counts_exactly_one_visit_per_simulation() {
        use crate::ast::Rule;
        use crate::model_observation::CombatActionRef;
        use crate::types::PowerEntry;

        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));

        let mut run = Run::board_game_seeded(
            Arc::clone(&cat),
            Character::Ironclad,
            BoardGameOptions {
                seed: 7,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        for _ in 0..10 {
            if run.phase == RunPhase::Combat {
                break;
            }
            let actions = run.legal_actions().expect("legal_actions");
            let chosen = actions
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom(_)))
                .unwrap_or(&actions[0])
                .clone();
            run = run.step(&chosen).expect("step");
        }
        let mut combat = run.combat.expect("combat");
        // Clone an existing active relic power and make it an unlimited no-op so UseRelic
        // returns to the exact same public observation (reproducing a depth-3 root cycle).
        let mut noop_power = cat
            .relics
            .values()
            .find(|r| r.abilities.active.is_some())
            .expect("catalog has an active relic")
            .abilities
            .clone();
        noop_power.key = "@relic/noop_cycle_test".to_owned();
        if let Some(active) = noop_power.active.as_mut() {
            *active.body = Rule::empty_sequence();
            active.max_per_turn = None;
            active.max_per_combat = None;
            active.condition = crate::ast::Condition::always();
            active.resolution_condition = crate::ast::Condition::always();
        }
        combat
            .state
            .powers
            .entry(combat.player.clone())
            .or_default()
            .insert(
                "@relic/noop_cycle_test".to_owned(),
                PowerEntry {
                    definition: crate::types::Shared::new(noop_power),
                    stacks: 1,
                },
            );

        let z = &combat.state.zones[&combat.player];
        let mut deck = Vec::new();
        deck.extend(z.draw.iter().cloned());
        deck.extend(z.hand.iter().cloned());
        deck.extend(z.discard.iter().cloned());
        let mut potion_pool = combat
            .state
            .potion_deck
            .as_deref()
            .cloned()
            .unwrap_or_default();
        if let Some(inv) = combat.state.potions.get(&combat.player) {
            potion_pool.extend(inv.items.iter().cloned());
        }
        let known = KnownDeck::with_potion_pool(deck, potion_pool);
        let config = SearchConfig {
            simulations: 1,
            depth: 3,
            dirichlet_noise: false,
            ..SearchConfig::default()
        };
        let mut rng = Rng::new(42);
        let mut guide = |frame: &PositionFrame| -> Result<SearchGuideOutput, String> {
            let mut policy = vec![0.01; frame.actions.len()];
            if let Some(idx) = frame
                .actions
                .iter()
                .position(|a| matches!(a, CombatActionRef::UseRelic(_)))
            {
                policy[idx] = 0.99;
            }
            let sum: f64 = policy.iter().sum();
            for p in &mut policy {
                *p /= sum;
            }
            Ok(SearchGuideOutput {
                policy,
                value: [0.5, 0.5],
            })
        };
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let result =
            run_search_with_cache(&combat, &known, None, &mut rng, &mut guide, &config, cache)
                .expect("cycle search must succeed");
        let total_visits: usize = result.visits.iter().map(|(_, v)| *v).sum();
        assert_eq!(
            total_visits, 1,
            "one simulation must credit exactly 1 root visit"
        );
        let policy_sum: f64 = result.policy.iter().sum();
        assert!(
            (policy_sum - 1.0).abs() < 1e-12,
            "visit policy must sum to 1.0, got {policy_sum}"
        );
    }
}
