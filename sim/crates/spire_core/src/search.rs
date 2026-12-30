//! Single-player PUCT MCTS search over public observation keys.
//!
//! Each simulation samples one hidden deck/discard/potion order and one engine
//! chance stream via [`crate::belief`]. Different outcomes of an action reach
//! different public observation nodes; tree nodes are keyed strictly by
//! [`CombatObsKey`] (never hidden state or RNG).

#[cfg(test)]
use crate::ast::CardRef;
#[cfg(test)]
use crate::features::prepare_combat_fast_frame;
#[cfg(test)]
use crate::nn::{FastInferenceContext, Stw2Model};
use std::collections::HashMap;

use crate::baseline;
use crate::belief;
use crate::catalog::Potion;
use crate::model_observation::{
    combat_action_refs_with_legal, combat_obs_key_with_actions, engine_combat_action_with_cache,
    CombatActionRef, CombatObsKey, HeldCardModifiers, StaticObservationCache, TriggerMemo,
};
use crate::nn::Prediction;
use crate::position::{self, ActionPreview, DirectPositionFrame, FrameOptions};
use crate::rng::Rng;
use crate::types::{Combat, CombatAction};

/// Default MCTS search depth (`@depth` in `CampaignSelfPlay`).
pub const DEFAULT_SEARCH_DEPTH: usize = 32;

/// Default PUCT exploration constant (`1.4` in `SpireML.Tactical.Search`).
pub const DEFAULT_EXPLORATION: f64 = 1.4;

/// Maximum consecutive mid-combat run-item suspensions resumed in a single search step.
const MAX_CONSECUTIVE_SUSPENSIONS: usize = 4;
/// Bound segments with no decision depth cost, even if their public state changes each step.
const MAX_FORCED_TRANSITIONS: usize = 256;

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
    Forced(CombatAction),
    /// Live combat with multiple legal public actions.
    Decision(Vec<CombatAction>),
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

/// Zero-JSON-observation PUCT search using typed [`CombatObsKey`] transposition keys
/// and direct `(Combat, actions, previews)` guide evaluation.
#[cfg(test)]
pub fn run_search_direct<F>(
    combat: &Combat,
    potion_pool: Option<&[Potion]>,
    root_frame: Option<&DirectPositionFrame>,
    rng: &mut Rng,
    guide: &mut F,
    config: &SearchConfig,
    cache: &StaticObservationCache,
) -> Result<SearchResult, String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    run_search_direct_with_bottled(
        combat,
        potion_pool,
        root_frame,
        rng,
        guide,
        config,
        cache,
        &[],
    )
}

/// Campaign search also knows the physical copies designated as bottled by the run.
#[allow(clippy::too_many_arguments)]
pub(crate) fn run_search_direct_with_bottled<F>(
    combat: &Combat,
    potion_pool: Option<&[Potion]>,
    root_frame: Option<&DirectPositionFrame>,
    rng: &mut Rng,
    guide: &mut F,
    config: &SearchConfig,
    cache: &StaticObservationCache,
    bottled: &[String],
) -> Result<SearchResult, String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    if config.simulations == 0
        || config.depth == 0
        || position::is_terminal(combat)
        || position::is_suspended(combat)
    {
        return Err(
            "search requires a decision and positive simulation and depth limits".to_owned(),
        );
    }
    let owned_actions;
    let actions = match root_frame {
        Some(frame) => &frame.actions,
        None => {
            owned_actions = position::action_references_with_cache(combat, cache)?;
            &owned_actions
        }
    };
    let groups = ActionGroups::new(combat, actions, bottled, cache)?;
    match groups.representatives.as_slice() {
        [] => return Err("search requires a decision with legal actions".to_owned()),
        [index] => {
            return Ok(one_hot_result(
                actions,
                &actions[*index],
                config.simulations,
            ))
        }
        _ => {}
    }

    let owned_root;
    let root = match root_frame {
        Some(frame) => frame,
        None => {
            owned_root = position::previews_with_cache(combat, cache, config.frame_options)?;
            &owned_root
        }
    };

    if !belief::accounted(combat)? {
        let best = baseline::greedy_action_direct(&combat.player, &root.actions, &root.previews)?;
        return Ok(one_hot_result(&root.actions, &best, config.simulations));
    }

    let prepared_belief = belief::prepare(combat, potion_pool)?;

    let shuffle_seed = rng.next53() as i64;
    let root_pred = guide(combat, &root.actions, &root.previews)?;
    let priors = groups.sum_priors(&root_pred.policy)?;
    let priors = if config.dirichlet_noise {
        noisy_priors(&priors, rng)
    } else {
        floor_priors(&priors)
    };

    let mut trigger_memo = HashMap::new();
    let root_key =
        combat_obs_key_with_actions(combat, root.actions.clone(), cache, &mut trigger_memo)?;
    let mut tree: HashMap<CombatObsKey, SearchNode> = HashMap::new();
    let mut root_shuffle_rng = Rng::new(shuffle_seed);
    tree.insert(
        root_key.clone(),
        make_node(
            &groups.actions(&root.actions),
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
            bottled,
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
        // The original action list is the replay and training index space.
        // Credit every group visit to its first legal action.
        let count = visits_by_action.get(action).copied().unwrap_or(0);
        visits.push((action.clone(), count));
        policy.push((count as f64) / budget_f);
    }

    Ok(SearchResult {
        action: best_action,
        visits,
        policy,
    })
}

fn one_hot_result(
    actions: &[CombatActionRef],
    selected: &CombatActionRef,
    budget: usize,
) -> SearchResult {
    SearchResult {
        action: selected.clone(),
        visits: actions
            .iter()
            .map(|a| (a.clone(), usize::from(a == selected) * budget))
            .collect(),
        policy: actions.iter().map(|a| f64::from(a == selected)).collect(),
    }
}

fn classify_boundary(combat: &Combat) -> Result<SearchBoundary, String> {
    if position::is_terminal(combat) {
        return Ok(SearchBoundary::Terminal);
    }
    if position::is_suspended(combat) {
        return Ok(SearchBoundary::Suspended);
    }
    let mut actions = combat.legal_actions()?;
    match actions.len() {
        0 => Ok(SearchBoundary::ClosedNonTerminal),
        1 => Ok(SearchBoundary::Forced(actions.pop().unwrap())),
        _ => Ok(SearchBoundary::Decision(actions)),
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
    mut combat: Combat,
    tree: &mut HashMap<CombatObsKey, SearchNode>,
    guide: &mut F,
    local_rng: &mut Rng,
    depth: usize,
    exploration: f64,
    cache: &StaticObservationCache,
    frame_options: FrameOptions,
    bottled: &[String],
    trigger_memo: &mut TriggerMemo,
) -> Result<[f64; 2], String>
where
    F: FnMut(&Combat, &[CombatActionRef], &[ActionPreview]) -> Result<SearchGuideOutput, String>,
{
    let mut suspended_hops = 0;
    let mut forced_hops = 0;
    let (actions, groups) = loop {
        let forced_action = match classify_boundary(&combat)? {
            SearchBoundary::Terminal => return outcome_value(&combat),
            SearchBoundary::ClosedNonTerminal => {
                return Err(
                    "non-terminal combat has no legal actions and no pending run-item handoff"
                        .to_owned(),
                );
            }
            SearchBoundary::Suspended => {
                if suspended_hops == MAX_CONSECUTIVE_SUSPENSIONS {
                    return Err(
                        "exceeded consecutive combat suspension limit during search".to_owned()
                    );
                }
                suspended_hops += 1;
                combat = resume_suspended_combat(combat)?;
                continue;
            }
            SearchBoundary::Forced(action) => action,
            SearchBoundary::Decision(legal) => {
                let actions = combat_action_refs_with_legal(&combat, &legal, cache)?;
                let groups = ActionGroups::new(&combat, &actions, bottled, cache)?;
                match groups.representatives.as_slice() {
                    [i] => engine_combat_action_with_cache(&combat, &actions[*i], cache)?,
                    _ => break (actions, groups),
                }
            }
        };
        if forced_hops == MAX_FORCED_TRANSITIONS {
            return Err("exceeded forced combat transition limit during search".to_owned());
        }
        forced_hops += 1;
        suspended_hops = 0;
        combat = position::step_engine_action(combat, &forced_action)?;
    };

    let key = (depth > 0)
        .then(|| combat_obs_key_with_actions(&combat, actions, cache, trigger_memo))
        .transpose()?;
    let current = key.as_ref().and_then(|k| tree.get(k));
    match (key, current) {
        (Some(key), Some(current)) => {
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
                exploration,
                cache,
                frame_options,
                bottled,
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
        }
        (key, _) => {
            let frame = position::previews_with_cache(&combat, cache, frame_options)?;
            let pred = guide(&combat, &frame.actions, &frame.previews)?;
            if let Some(key) = key {
                let priors = groups.sum_priors(&pred.policy)?;
                let node = make_node(
                    &groups.actions(&frame.actions),
                    &floor_priors(&priors),
                    pred.value,
                    local_rng,
                );
                tree.insert(key, node);
            }
            Ok(pred.value)
        }
    }
}

/// Only substitute copies that agree on public mechanics and location. A copy
/// tied to a particular effect keeps its identity, even within a selection.
#[derive(Clone, PartialEq, Eq, Hash)]
enum CardGroup<'a> {
    Copy(&'a str),
    Equivalent(u32, &'static str, bool, HeldCardModifiers),
}

#[derive(PartialEq, Eq, Hash)]
enum ActionGroup<'a> {
    Play(CardGroup<'a>, Option<&'a str>, Option<i64>),
    Discard(CardGroup<'a>),
    ChooseCards(Vec<CardGroup<'a>>),
    Potion(&'static str, usize),
}

pub(crate) struct ActionGroups {
    pub(crate) representatives: Vec<usize>,
    group_indices: Vec<usize>,
}

impl ActionGroups {
    pub(crate) fn new(
        combat: &Combat,
        actions: &[CombatActionRef],
        bottled: &[String],
        cache: &StaticObservationCache,
    ) -> Result<Self, String> {
        if actions.len() <= 1 {
            let indices: Vec<_> = (0..actions.len()).collect();
            return Ok(Self {
                representatives: indices.clone(),
                group_indices: indices,
            });
        }
        let state = &combat.state;
        let zones = state.zones(&combat.player)?;
        let card_group = |copy| {
            let singleton = CardGroup::Copy(copy);
            let zone = crate::state::Zones::ALL_ZONES.into_iter().find(|z| {
                zones
                    .zone(z)
                    .is_ok_and(|pile| pile.iter().any(|c| c == copy))
            });
            if zone.is_none()
                || matches!(zone, Some("playing" | "scry"))
                || (zone == Some("draw") && !zones.known_draw.iter().any(|c| c == copy))
                || bottled.iter().any(|c| c == copy)
                || crate::card_play::CardMoveOps::copy_has_special_binding(
                    state,
                    Some(&combat.catalog),
                    Some(&combat.enemy_rules),
                    zones,
                    copy,
                )
            {
                return Ok::<_, String>(singleton);
            }
            let card = combat.catalog.card_in_state(state, copy)?;
            Ok(CardGroup::Equivalent(
                cache.cached_card(card)?.id,
                zone.expect("copy has a public zone"),
                zones.discard.last().is_some_and(|c| c == copy),
                HeldCardModifiers::new(combat, zones, copy),
            ))
        };

        let choice_order: HashMap<_, _> = state
            .pending_choice
            .iter()
            .flat_map(|choice| choice.candidates.iter())
            .enumerate()
            .filter_map(|(rank, candidate)| match candidate {
                crate::types::ChoiceCandidate::Id(copy) => Some((copy.as_str(), rank)),
                crate::types::ChoiceCandidate::Index(_) => None,
            })
            .collect();
        let inventory = state
            .potions
            .get(&combat.player)
            .map_or(&[][..], |p| &p.items);
        let offers = crate::subsystems::PotionInventoryOps::offers(state, &combat.player);
        let potion_group = |action: &CombatActionRef, potions: &[Potion], slot: usize| {
            // Removing either end of a run of identical slots leaves the same
            // ordered belt or offers. A different potion between them matters.
            let potion = potions.get(slot)?;
            let first = slot
                - potions[..slot]
                    .iter()
                    .rev()
                    .take_while(|p| *p == potion)
                    .count();
            Some(ActionGroup::Potion(action.kind(), first))
        };

        let mut by_key = HashMap::new();
        let mut by_copy: HashMap<&str, CardGroup<'_>> = HashMap::new();
        let mut representatives = Vec::new();
        let mut group_indices = Vec::with_capacity(actions.len());
        let mut card_key = |copy| match by_copy.entry(copy) {
            std::collections::hash_map::Entry::Occupied(entry) => Ok(entry.get().clone()),
            std::collections::hash_map::Entry::Vacant(entry) => {
                Ok(entry.insert(card_group(copy)?).clone())
            }
        };
        for (i, action) in actions.iter().enumerate() {
            let key = match action {
                CombatActionRef::Play(play) => Some(ActionGroup::Play(
                    card_key(&play.copy)?,
                    play.target.as_deref(),
                    play.x_energy,
                )),
                CombatActionRef::Discard(copy) => Some(ActionGroup::Discard(card_key(copy)?)),
                CombatActionRef::ChooseCards(copies) => {
                    // Public selections are unordered. Preserve the source
                    // order used to apply their effects (and to break cost ties).
                    let mut ordered: Vec<_> = copies.iter().map(String::as_str).collect();
                    ordered.sort_by_key(|copy| choice_order.get(copy).copied());
                    Some(ActionGroup::ChooseCards(
                        ordered
                            .into_iter()
                            .map(&mut card_key)
                            .collect::<Result<_, String>>()?,
                    ))
                }
                CombatActionRef::UsePotion(slot) | CombatActionRef::DiscardPotion(slot) => {
                    potion_group(action, inventory, *slot)
                }
                CombatActionRef::ClaimPotionOffer(slot)
                | CombatActionRef::SkipPotionOffer(slot) => potion_group(action, offers, *slot),
                _ => None,
            };
            let next_group = representatives.len();
            let group = key.map_or(next_group, |key| *by_key.entry(key).or_insert(next_group));
            if group == next_group {
                representatives.push(i);
            }
            group_indices.push(group);
        }
        Ok(Self {
            representatives,
            group_indices,
        })
    }

    fn sum_priors(&self, policy: &[f64]) -> Result<Vec<f64>, String> {
        if policy.len() != self.group_indices.len() {
            return Err(format!(
                "tactical guide returned {} priors for {} actions",
                policy.len(),
                self.group_indices.len()
            ));
        }
        let mut priors = vec![0.0; self.representatives.len()];
        for (&group, &prior) in self.group_indices.iter().zip(policy) {
            priors[group] += prior;
        }
        Ok(priors)
    }

    fn actions(&self, actions: &[CombatActionRef]) -> Vec<CombatActionRef> {
        self.representatives
            .iter()
            .map(|&i| actions[i].clone())
            .collect()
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

#[cfg(test)]
pub(crate) mod tests {
    use super::*;
    use crate::catalog::BoardGameCatalog;
    use crate::model_observation::combat_obs_key;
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

        let mut potion_pool = combat
            .state
            .potion_deck
            .as_deref()
            .cloned()
            .unwrap_or_default();
        if let Some(inv) = combat.state.potions.get(&combat.player) {
            potion_pool.extend(inv.items.iter().cloned());
        }
        let config = SearchConfig {
            simulations: 6,
            depth: 8,
            ..SearchConfig::default()
        };
        let mut rng = Rng::new(123);
        let mut guide = |_combat: &Combat,
                         actions: &[CombatActionRef],
                         _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            let n = actions.len().max(1);
            Ok(SearchGuideOutput {
                policy: vec![1.0 / n as f64; actions.len()],
                value: [0.5, 0.5],
            })
        };
        // Exercise run_search_direct with an explicitly empty cache to test cache-miss stability.
        let empty_cache = StaticObservationCache::new();
        let result = run_search_direct(
            &combat,
            Some(&potion_pool),
            None,
            &mut rng,
            &mut guide,
            &config,
            &empty_cache,
        )
        .expect("run_search_direct");
        let total_visits: usize = result.visits.iter().map(|(_, v)| *v).sum();
        assert_eq!(total_visits, 6);
        assert!(result.policy.iter().sum::<f64>() > 0.99);
    }

    #[test]
    fn inactive_coupling_seed_does_not_change_observation_preview_or_search() {
        let catalog = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (combat, potions) = courier_combat_fixture(
            &catalog,
            &["BGStrike_R", "BGDefend_R", "BGStrike_R", "BGDefend_R"],
            10,
            None,
        );
        let first_context = crate::coupled_rng::CoupledRunContext::new(100);
        let second_context = crate::coupled_rng::CoupledRunContext::new(200);
        let first_observation =
            crate::model_observation::observe_combat_with_cache(&combat, &cache).unwrap();
        let second_observation =
            crate::model_observation::observe_combat_with_cache(&combat, &cache).unwrap();
        assert_eq!(first_observation, second_observation);
        let preview_a = combat
            .clone()
            .preview_transition(&CombatAction::EndTurn)
            .unwrap();
        let preview_b = combat
            .clone()
            .preview_transition(&CombatAction::EndTurn)
            .unwrap();
        assert_eq!(preview_a, preview_b);

        let config = SearchConfig {
            simulations: 3,
            depth: 4,
            ..SearchConfig::default()
        };
        let guide = |_combat: &Combat, actions: &[CombatActionRef], _previews: &[ActionPreview]| {
            let count = actions.len().max(1);
            Ok(SearchGuideOutput {
                policy: vec![1.0 / count as f64; actions.len()],
                value: [0.5, 0.5],
            })
        };
        let mut first_rng = Rng::new(999);
        let mut second_rng = Rng::new(999);
        let first = run_search_direct(
            &combat,
            Some(&potions),
            None,
            &mut first_rng,
            &mut guide.clone(),
            &config,
            &cache,
        )
        .unwrap();
        let second = run_search_direct(
            &combat,
            Some(&potions),
            None,
            &mut second_rng,
            &mut guide.clone(),
            &config,
            &cache,
        )
        .unwrap();
        assert_eq!(first, second);
        assert_eq!(first_rng, second_rng);
        assert_ne!(first_context.seed(), second_context.seed());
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

        let mut potion_pool = combat
            .state
            .potion_deck
            .as_deref()
            .cloned()
            .unwrap_or_default();
        if let Some(inv) = combat.state.potions.get(&combat.player) {
            potion_pool.extend(inv.items.iter().cloned());
        }
        let config = SearchConfig {
            simulations: 1,
            depth: 3,
            dirichlet_noise: false,
            ..SearchConfig::default()
        };
        let mut rng = Rng::new(42);
        let mut guide = |_combat: &Combat,
                         actions: &[CombatActionRef],
                         _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            let mut policy = vec![0.01; actions.len()];
            if let Some(idx) = actions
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
        let result = run_search_direct(
            &combat,
            Some(&potion_pool),
            None,
            &mut rng,
            &mut guide,
            &config,
            cache,
        )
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

    pub(crate) fn load_board_game_catalog() -> BoardGameCatalog {
        let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        BoardGameCatalog::from_json(&raw).expect("parse catalog")
    }

    /// Builds a started Courier combat modeled on
    /// `run_items.rs::combat_item_courier_handoff_roundtrip_with_full_potion_belt`.
    pub(crate) fn courier_combat_fixture(
        cat: &BoardGameCatalog,
        deck_keys: &[&str],
        player_hp: i64,
        enemy_hp_override: Option<i64>,
    ) -> (Combat, Vec<Potion>) {
        use crate::catalog::Catalog;
        use crate::run_decks::DeckItem;
        use crate::run_items::{RelicSource, RunEncounter, RunItems, RunItemsOptions};
        use crate::state::State;
        use crate::subsystems::PotionInventoryOps;
        use crate::types::{Actor, ActorRole, CombatPhase, PotionInventory};
        use std::collections::{BTreeMap, BTreeSet};

        let mut defs = Vec::new();
        let mut seen = BTreeSet::new();
        let mut copies = BTreeMap::new();
        let mut deck = Vec::new();
        for (idx, key) in deck_keys.iter().enumerate() {
            let card = cat.card(key).unwrap().clone();
            if seen.insert(card.key.clone()) {
                defs.push(card);
            }
            let copy = format!("c{}", idx + 1);
            copies.insert(copy.clone(), (*key).to_owned());
            deck.push(copy);
        }
        let deck_catalog = Catalog::new(defs, copies).unwrap();

        let courier = cat.relic("BGTheCourier").unwrap().clone();
        let vajra = cat.relic("BGVajra").unwrap().clone();
        let anchor = cat.relic("BGAnchor").unwrap().clone();
        let fire_potion = cat.potion("BGFire Potion").unwrap().clone();
        let block_potion = cat.potion("BGBlock Potion").unwrap().clone();
        let swift_potion = cat.potion("BGSwift Potion").unwrap().clone();

        let mut actors = BTreeMap::new();
        let mut p = Actor::new(ActorRole::Player, player_hp, 10).unwrap();
        p.gold = 20;
        actors.insert("p".to_owned(), p);
        let mut run_state = State::new(actors, 42).unwrap();
        run_state = PotionInventoryOps::put(
            run_state,
            "p",
            PotionInventory::new(vec![fire_potion.clone(), block_potion.clone()], 2).unwrap(),
        )
        .unwrap();

        let mut decks = BTreeMap::new();
        decks.insert(
            "relic".to_owned(),
            vec![DeckItem::Relic(vajra), DeckItem::Relic(anchor)],
        );

        let potion_deck = vec![swift_potion.clone()];
        let items = RunItems::new(
            run_state,
            "p",
            deck_catalog,
            deck.clone(),
            RunItemsOptions {
                decks,
                relics: vec![(courier, Some(RelicSource::Relic))],
                potion_deck: Some(potion_deck.clone()),
                ..RunItemsOptions::default()
            },
        )
        .unwrap();

        let (_items, combat) = items
            .begin_encounter(RunEncounter {
                members: vec![(cat.monster("BGAcidSlime_L_hard_4SW").unwrap().clone(), 0)],
                boss_indices: Vec::new(),
                reward: None,
                ascension: 0,
                seed: 7,
                carry_event_die_uses: false,
            })
            .unwrap();

        let (mut combat, _) = combat.start().unwrap();
        assert_eq!(combat.phase, CombatPhase::Play);
        if let Some(hp) = enemy_hp_override {
            let enemy_id = combat.enemy_order[0].clone();
            let mut enemy = combat.state.actor(&enemy_id).unwrap().clone();
            enemy.hp = hp;
            combat.state.put_actor(&enemy_id, enemy).unwrap();
        }
        let potion_pool = vec![fire_potion, block_potion, swift_potion];
        (combat, potion_pool)
    }

    #[test]
    fn equivalent_plays_use_the_first_action_for_search_targets_and_replay() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(
            &cat,
            &[
                "BGStrike_R",
                "BGStrike_R",
                "BGDefend_R",
                "BGDefend_R",
                "BGStrike_R+",
            ],
            10,
            None,
        );
        combat.state.potions.clear();
        combat.state.potion_deck = None;
        combat.state.powers.clear();
        let actions = position::action_references_with_cache(&combat, &cache).unwrap();
        let policy = vec![1.0 / actions.len() as f64; actions.len()];
        let groups = ActionGroups::new(&combat, &actions, &[], &cache).unwrap();
        let reps = groups.actions(&actions);
        let priors = groups.sum_priors(&policy).unwrap();
        let plays = |actions: &[CombatActionRef]| {
            actions
                .iter()
                .filter_map(|action| match action {
                    CombatActionRef::Play(play) => Some(play.copy.clone()),
                    _ => None,
                })
                .collect::<Vec<_>>()
        };
        assert_eq!(plays(&actions), ["c1", "c2", "c3", "c4", "c5"]);
        assert_eq!(plays(&reps), ["c1", "c3", "c5"]);
        assert_eq!(priors, [1.0 / 6.0, 2.0 / 6.0, 2.0 / 6.0, 1.0 / 6.0]);

        let config = SearchConfig {
            simulations: 16,
            dirichlet_noise: true,
            ..Default::default()
        };
        let search = || {
            let mut rng = Rng::new(42);
            let result = run_search_direct(
                &combat,
                None,
                None,
                &mut rng,
                &mut |_, actions, _| {
                    Ok(SearchGuideOutput {
                        policy: vec![1.0 / actions.len() as f64; actions.len()],
                        value: [0.5, 0.5],
                    })
                },
                &config,
                &cache,
            )
            .unwrap();
            (result, rng)
        };
        let (result, rng) = search();
        assert_eq!((result.clone(), rng), search());
        assert_eq!(
            result
                .visits
                .iter()
                .map(|(action, _)| action.clone())
                .collect::<Vec<_>>(),
            actions
        );
        assert_eq!(
            result.visits.iter().map(|(_, n)| n).sum::<usize>(),
            config.simulations
        );
        for (i, (action, n)) in result.visits.iter().enumerate() {
            assert_eq!(result.policy[i], *n as f64 / config.simulations as f64);
            if !reps.contains(action) {
                assert_eq!(*n, 0);
            }
        }
        assert!(reps.contains(&result.action));
        let recorded_index = actions
            .iter()
            .position(|action| action == &result.action)
            .unwrap();
        let recorded = position::take_recorded_action(&actions, recorded_index).unwrap();
        assert_eq!(
            position::step(&combat, &recorded).unwrap(),
            position::step(&combat, &result.action).unwrap()
        );
    }

    #[test]
    fn play_groups_respect_copy_specific_rules() {
        use crate::types::{AttachmentPhase, CardAttachmentEntry};
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (combat, _) = courier_combat_fixture(&cat, &["BGStrike_R", "BGStrike_R"], 10, None);
        let play_groups = |c: &Combat, bottled: &[String]| {
            let actions = position::action_references_with_cache(c, &cache).unwrap();
            let groups = ActionGroups::new(c, &actions, bottled, &cache).unwrap();
            groups
                .actions(&actions)
                .iter()
                .filter(|a| matches!(a, CombatActionRef::Play(_)))
                .count()
        };
        assert_eq!(play_groups(&combat, &[]), 1);
        assert_eq!(play_groups(&combat, &["c2".to_owned()]), 2);

        let mut modified = combat.clone();
        let mut zones = combat.state.zones("p").unwrap().clone();
        zones.cost_discounts.insert("c2".to_owned(), 1);
        modified.state.put_zones("p", zones).unwrap();
        assert_eq!(play_groups(&modified, &[]), 2, "discount");

        for (label, set_marker) in [
            (
                "retained",
                (|z: &mut crate::state::Zones| &mut z.retained)
                    as fn(&mut crate::state::Zones) -> &mut Vec<String>,
            ),
            ("retain grant", |z| &mut z.retain_grants),
            ("free grant", |z| &mut z.free_grants),
        ] {
            let mut modified = combat.clone();
            let mut zones = combat.state.zones("p").unwrap().clone();
            set_marker(&mut zones).push("c2".to_owned());
            modified.state.put_zones("p", zones).unwrap();
            assert_eq!(play_groups(&modified, &[]), 2, "{label}");
        }

        let mut modified = combat.clone();
        modified.end_protected.push("c2".to_owned());
        assert_eq!(play_groups(&modified, &[]), 2, "end-turn protection");

        let mut modified = combat.clone();
        modified.state.card_attachments.insert(
            "c2".to_owned(),
            CardAttachmentEntry {
                id: 1,
                owner: modified.player.clone(),
                target: modified.enemy_order[0].clone(),
                phase: AttachmentPhase::Released,
                power: cat.relic("BGVajra").unwrap().abilities.clone(),
                damage: 1,
            },
        );
        assert_eq!(play_groups(&modified, &[]), 2, "attachment");

        let mut modified = combat.clone();
        let card = combat.catalog.card("c2").unwrap();
        modified.state = crate::card_play::CardHistoryOps::record(
            modified.state,
            "p",
            Some("c2"),
            card,
            0,
            false,
        )
        .unwrap();
        assert_eq!(play_groups(&modified, &[]), 2, "history source");

        let mut modified = combat.clone();
        let mut actions = position::action_references_with_cache(&modified, &cache).unwrap();
        actions.retain(|a| matches!(a, CombatActionRef::Play(_)));
        let CombatActionRef::Play(second) = &mut actions[1] else {
            unreachable!()
        };
        second.target = Some("another enemy".to_owned());
        assert_eq!(
            ActionGroups::new(&modified, &actions, &[], &cache)
                .unwrap()
                .representatives
                .len(),
            2
        );
        modified
            .catalog
            .copies
            .insert("c2".to_owned(), "BGStrike_R+".to_owned());
        modified.catalog.definitions.insert(
            "BGStrike_R+".to_owned(),
            cat.card("BGStrike_R+").unwrap().clone(),
        );
        assert_eq!(play_groups(&modified, &[]), 2, "upgraded copy");
    }

    #[test]
    fn single_group_roots_return_full_targets_and_rollouts_keep_their_ply() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(&cat, &["BGDefend_R"; 5], 10, None);
        combat.state.potions.clear();
        combat.state.powers.clear();
        combat.state.potion_deck = None;
        let discard =
            position::step_owned_with_cache(combat.clone(), &CombatActionRef::EndTurn, &cache)
                .unwrap();
        set_card_choice(&mut combat, "hand", 2);

        for root in [&combat, &discard] {
            let actions = position::action_references_with_cache(root, &cache).unwrap();
            assert!(actions.len() > 1);
            let mut rng = Rng::new(27);
            let result = run_search_direct(
                root,
                None,
                None,
                &mut rng,
                &mut |_, _, _| panic!("single-group root must skip inference"),
                &SearchConfig {
                    simulations: 8,
                    dirichlet_noise: true,
                    ..Default::default()
                },
                &cache,
            )
            .unwrap();
            assert_eq!(rng, Rng::new(27));
            assert_eq!(result.action, actions[0]);
            for (i, action) in actions.iter().enumerate() {
                assert_eq!(
                    result.visits[i],
                    (action.clone(), if i == 0 { 8 } else { 0 })
                );
                assert_eq!(result.policy[i], f64::from(i == 0));
            }
        }

        let mut expected = discard.clone();
        while expected.phase == crate::types::CombatPhase::Discard {
            let actions = position::action_references_with_cache(&expected, &cache).unwrap();
            expected = position::step_owned_with_cache(expected, &actions[0], &cache).unwrap();
        }

        let mut memo = HashMap::new();
        let (expected_key, _) = combat_obs_key(&expected, &cache, &mut memo).unwrap();
        let mut tree = HashMap::new();
        let mut guide_calls = 0;
        let value = visit_direct(
            discard,
            &mut tree,
            &mut |c, actions, _| {
                guide_calls += 1;
                assert_eq!(c.turn, expected.turn);
                assert_eq!(c.state.zones("p"), expected.state.zones("p"));
                assert!(actions
                    .iter()
                    .any(|a| matches!(a, CombatActionRef::Play(_))));
                Ok(SearchGuideOutput {
                    policy: vec![1.0 / actions.len() as f64; actions.len()],
                    value: [0.6, 0.8],
                })
            },
            &mut Rng::new(27),
            1,
            DEFAULT_EXPLORATION,
            &cache,
            FrameOptions::default(),
            &[],
            &mut memo,
        )
        .unwrap();
        assert_eq!(value, [0.6, 0.8]);
        assert_eq!(guide_calls, 1);
        assert_eq!(tree.len(), 1);
        assert!(
            tree.contains_key(&expected_key),
            "only the next real decision expands"
        );
    }

    #[test]
    fn tactical_groups_discard_choices_and_generated_cards_by_mechanics() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) =
            courier_combat_fixture(&cat, &["BGDefend_R", "BGDefend_R", "BGStrike_R"], 10, None);
        let mut zones = combat.state.zones("p").unwrap().clone();
        let generated = combat
            .catalog
            .instantiate(&mut combat.state, cat.card("BGDefend_R").unwrap().clone())
            .unwrap();
        zones.hand.push(generated.clone());
        combat.state.put_zones("p", zones).unwrap();

        let actions = position::action_references_with_cache(&combat, &cache).unwrap();
        let groups = ActionGroups::new(&combat, &actions, &[], &cache).unwrap();
        let play_index = |copy: &str| {
            actions
                .iter()
                .position(|a| matches!(a, CombatActionRef::Play(p) if p.copy == copy))
                .unwrap()
        };
        assert_eq!(
            groups.group_indices[play_index(&generated)],
            groups.group_indices[play_index("c1")]
        );

        let discard =
            position::step_owned_with_cache(combat, &CombatActionRef::EndTurn, &cache).unwrap();
        let actions = position::action_references_with_cache(&discard, &cache).unwrap();
        let groups = ActionGroups::new(&discard, &actions, &[], &cache).unwrap();
        assert_eq!(actions.len(), 4);
        assert_eq!(
            groups.actions(&actions),
            [
                CombatActionRef::Discard(generated.clone()),
                CombatActionRef::Discard("c3".to_owned()),
            ]
        );
        let after = position::step_owned_with_cache(discard, &actions[0], &cache).unwrap();
        assert_eq!(
            after.state.zones("p").unwrap().discard.last().unwrap(),
            &generated
        );
    }

    #[test]
    fn tactical_groups_card_subsets_and_preserves_ordered_zones() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(&cat, &["BGDefend_R"; 5], 10, None);
        let count_groups = |c: &Combat, actions: &[CombatActionRef]| {
            ActionGroups::new(c, actions, &[], &cache)
                .unwrap()
                .representatives
                .len()
        };
        set_card_choice(&mut combat, "hand", 2);
        let actions = position::action_references_with_cache(&combat, &cache).unwrap();
        assert_eq!(actions.len(), 10);
        assert_eq!(count_groups(&combat, &actions), 1);
        let chosen = position::step(&combat, &actions[0]).unwrap();
        assert_eq!(chosen.state.zones("p").unwrap().discard.len(), 2);

        let before = combat_obs_key(&combat, &cache, &mut HashMap::new()).unwrap();
        combat
            .state
            .pending_choice
            .as_mut()
            .unwrap()
            .candidates
            .reverse();
        let after = combat_obs_key(&combat, &cache, &mut HashMap::new()).unwrap();
        assert_eq!(before.1, after.1);
        assert_ne!(before.0, after.0);

        let mut zones = combat.state.zones("p").unwrap().clone();
        zones.hand.clear();
        zones.discard = ["c1", "c2", "c3"].map(str::to_owned).to_vec();
        zones.draw = ["c4", "c5"].map(str::to_owned).to_vec();
        zones.known_top = vec!["c5".to_owned()];
        zones.known_draw = zones.draw.clone();
        combat.state.put_zones("p", zones).unwrap();
        combat.state.pending_choice = None;
        set_card_choice(&mut combat, "discard", 1);
        let actions = position::action_references_with_cache(&combat, &cache).unwrap();
        assert_eq!(actions.len(), 3);
        assert_eq!(
            count_groups(&combat, &actions),
            2,
            "discard top and buried copies differ"
        );

        combat.state.pending_choice = None;
        set_card_choice(&mut combat, "draw", 1);
        let actions = position::action_references_with_cache(&combat, &cache).unwrap();
        assert_eq!(actions.len(), 2);
        assert_eq!(
            count_groups(&combat, &actions),
            2,
            "known prefix preserves identity"
        );

        let scry = ["c1", "c2"].map(|c| CombatActionRef::ChooseScryDiscards(vec![c.to_owned()]));
        assert_eq!(count_groups(&combat, &scry), 2);
    }

    fn set_card_choice(combat: &mut Combat, zone: &str, count: i64) {
        use crate::ast::{CardFilter, CardMove, ChooseCards, Condition, Quantity, Rule, Target};
        let owner = Target::Id(combat.player.clone());
        let spec = ChooseCards {
            owner: owner.clone(),
            zone: zone.to_owned(),
            filter: CardFilter::All(Vec::new()),
            minimum: Quantity::literal("count", count),
            maximum: Quantity::literal("count", count),
            order_by: "source".to_owned(),
            timing: "ordered".to_owned(),
            condition: Condition::always(),
            body: Box::new(Rule::CardMove(CardMove {
                owner,
                card: CardRef::Binding("chosen".to_owned()),
                from: zone.to_owned(),
                to: (if zone == "hand" { "discard" } else { "hand" }).to_owned(),
                reason: "effect".to_owned(),
            })),
            after_selection: None,
        };
        let (state, _) = crate::choices::Choices::suspend_choose_cards(
            combat.state.clone(),
            &spec,
            Some(&combat.catalog),
            &crate::enemies::m2b_host(),
        )
        .unwrap();
        combat.state = state;
    }

    #[test]
    fn tactical_groups_duplicate_potion_slots_by_operation() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(&cat, &[], 10, None);
        let block = cat.potion("BGBlock Potion").unwrap().clone();
        let swift = cat.potion("BGSwift Potion").unwrap().clone();
        combat.state.potions.get_mut("p").unwrap().items = vec![block.clone(), block.clone()];
        let play = position::action_references_with_cache(&combat, &cache).unwrap();
        let groups = ActionGroups::new(&combat, &play, &[], &cache).unwrap();
        assert!(play.contains(&CombatActionRef::UsePotion(1)));
        assert!(!groups
            .actions(&play)
            .contains(&CombatActionRef::UsePotion(1)));
        let first = position::step(&combat, &CombatActionRef::UsePotion(0)).unwrap();
        let second = position::step(&combat, &CombatActionRef::UsePotion(1)).unwrap();
        assert_eq!(
            combat_obs_key(&first, &cache, &mut HashMap::new()).unwrap(),
            combat_obs_key(&second, &cache, &mut HashMap::new()).unwrap()
        );

        combat
            .state
            .potion_offers
            .insert("p".to_owned(), vec![block.clone(), block.clone()]);
        let rewards = crate::subsystems::PotionInventoryOps::reward_actions(&combat.state, "p");
        assert!(rewards.contains(&CombatAction::DiscardPotion(1)));
        let actions = [
            CombatActionRef::DiscardPotion(0),
            CombatActionRef::DiscardPotion(1),
            CombatActionRef::ClaimPotionOffer(0),
            CombatActionRef::ClaimPotionOffer(1),
            CombatActionRef::SkipPotionOffer(0),
            CombatActionRef::SkipPotionOffer(1),
        ];
        let grouped = ActionGroups::new(&combat, &actions, &[], &cache).unwrap();
        assert_eq!(grouped.group_indices, [0, 0, 1, 1, 2, 2]);

        combat.state.potions.get_mut("p").unwrap().items = vec![block.clone(), swift, block];
        let actions = [CombatActionRef::UsePotion(0), CombatActionRef::UsePotion(2)];
        assert_eq!(
            ActionGroups::new(&combat, &actions, &[], &cache)
                .unwrap()
                .representatives,
            [0, 1]
        );
    }

    #[test]
    fn public_search_keys_share_commutative_lines_and_preserve_public_distinctions() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(
            &cat,
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGStrike_R",
                "BGDefend_R",
                "BGStrike_R",
            ],
            10,
            None,
        );
        let belt = combat.state.potions.get_mut("p").unwrap();
        belt.items = vec![
            cat.potion("BGBlock Potion").unwrap().clone(),
            cat.potion("BGSwift Potion").unwrap().clone(),
        ];
        let step = |c: &Combat, slot| {
            position::step_owned_with_cache(c.clone(), &CombatActionRef::UsePotion(slot), &cache)
                .unwrap()
        };
        let block_then_swift = step(&step(&combat, 0), 0);
        let swift_then_block = step(&step(&combat, 1), 0);
        let mut memo = HashMap::new();
        let mut key = |c: &Combat| combat_obs_key(c, &cache, &mut memo).unwrap();
        assert_eq!(key(&block_then_swift), key(&swift_then_block));

        let mut changed = combat.clone();
        let mut zones = combat.state.zones("p").unwrap().clone();
        assert!(zones.known_top.is_empty());
        zones.draw.reverse();
        changed.state.rng = Rng::new(19);
        changed.state.put_zones("p", zones.clone()).unwrap();
        assert_eq!(key(&combat), key(&changed), "hidden order and RNG");

        let old = zones.draw.pop().unwrap();
        let replacement = "public replacement".to_owned();
        changed
            .catalog
            .copies
            .insert(replacement.clone(), "BGBash".to_owned());
        zones.draw.push(replacement.clone());
        zones.known_draw.retain(|copy| copy != &old);
        zones.known_draw.push(replacement);
        changed.state.put_zones("p", zones).unwrap();
        let original = key(&combat);
        let other_deck = key(&changed);
        assert_eq!(
            original.1, other_deck.1,
            "the current legal actions are identical"
        );
        assert_ne!(
            original.0, other_deck.0,
            "same-size draw piles with different membership"
        );

        let mut changed = combat.clone();
        changed.state.actors.get_mut("p").unwrap().energy = 0;
        let no_energy = key(&changed);
        assert_ne!(original.1, no_energy.1);
        assert_ne!(original.0, no_energy.0);

        let mut changed = combat.clone();
        for copy in ["c1", "c2"] {
            changed.state = crate::card_play::CardHistoryOps::record(
                changed.state,
                "p",
                Some(copy),
                combat.catalog.card(copy).unwrap(),
                0,
                false,
            )
            .unwrap();
        }
        let ordered_history = key(&changed);
        changed.state.card_history.reverse();
        let reversed_history = key(&changed);
        assert_eq!(ordered_history.1, reversed_history.1);
        assert_ne!(
            ordered_history.0, reversed_history.0,
            "history queries observe play order"
        );
    }

    #[test]
    fn commutative_card_lines_share_a_key_after_turn_history_expires() {
        use crate::types::Action;

        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(
            &cat,
            &[
                "BGDefend_R",
                "BGDefend_R",
                "BGDefend_R",
                "BGDefend_R",
                "BGDefend_R",
            ],
            10,
            None,
        );
        combat.state.potions.clear();
        combat.state.powers.clear();
        let play = |c: &Combat, copy| {
            let action = CombatActionRef::Play(Action::play_card(copy, None, None).unwrap());
            position::step_owned_with_cache(c.clone(), &action, &cache).unwrap()
        };
        let a = play(&play(&combat, "c1"), "c2");
        let b = play(&play(&combat, "c2"), "c1");
        let mut memo = HashMap::new();
        assert_ne!(
            combat_obs_key(&a, &cache, &mut memo).unwrap(),
            combat_obs_key(&b, &cache, &mut memo).unwrap(),
        );
        let next_turn = |c| {
            let mut next =
                position::step_owned_with_cache(c, &CombatActionRef::EndTurn, &cache).unwrap();
            for _ in 0..8 {
                if next.turn > combat.turn {
                    return next;
                }
                let actions = position::action_references_with_cache(&next, &cache).unwrap();
                assert!(matches!(
                    actions[0],
                    CombatActionRef::Discard(_) | CombatActionRef::LockDie
                ));
                next = position::step_owned_with_cache(next, &actions[0], &cache).unwrap();
            }
            panic!("combat did not reach the next turn")
        };
        let a = next_turn(a);
        let b = next_turn(b);
        assert!(a.state.card_history.is_empty());
        assert_eq!(
            combat_obs_key(&a, &cache, &mut memo).unwrap(),
            combat_obs_key(&b, &cache, &mut memo).unwrap(),
        );
    }

    #[test]
    fn public_search_key_distinguishes_active_card_play_history_snapshots() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(&cat, &["BGStrike_R"], 10, None);
        combat.state.card_play_snapshots.insert(
            "c1".to_owned(),
            crate::types::CardPlaySnapshot {
                owner: "p".to_owned(),
                card: combat.catalog.card("c1").unwrap().clone(),
                x_energy: 0,
                entered: false,
                fixed_zero: false,
            },
        );
        let mut memo = HashMap::new();
        let before = combat_obs_key(&combat, &cache, &mut memo).unwrap();
        combat
            .state
            .card_play_snapshots
            .get_mut("c1")
            .unwrap()
            .fixed_zero = true;
        let after = combat_obs_key(&combat, &cache, &mut memo).unwrap();
        assert_eq!(before.1, after.1);
        assert_ne!(before.0, after.0);
    }

    #[test]
    fn tactical_search_preserves_root_invariants_and_looks_ahead() {
        use crate::nn::{expected_weight_count, ModelConfig};
        use crate::tensor::tactical_vocab;

        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let vocab_size = tactical_vocab().vocab_size();
        let model = Stw2Model::from_weights(
            ModelConfig {
                width: 16,
                heads: 2,
                layers: 1,
                vocab_size,
                adam_step: 0,
            },
            &vec![0.0; expected_weight_count(16, 1, vocab_size)],
        )
        .unwrap();

        // Count card plays and completed turns at each inference leaf. The history
        // sequence number persists across turns even though the entries are cleared.
        for enemy_hp in [1, 30] {
            let (mut combat, _) = courier_combat_fixture(
                &cat,
                &[
                    "BGStrike_R",
                    "BGStrike_R",
                    "BGStrike_R",
                    "BGDefend_R",
                    "BGDefend_R",
                ],
                10,
                None,
            );
            combat.state.potions.clear();
            combat.state.potion_deck = None;
            combat.state.powers.clear();
            let enemy = combat.state.actors.get_mut(&combat.enemy_order[0]).unwrap();
            enemy.max_hp = enemy.max_hp.max(enemy_hp);
            enemy.hp = enemy_hp;

            if enemy_hp == 30 {
                combat.state.actors.get_mut("p").unwrap().energy = 1;
                combat.energy_per_turn = 1;
            }

            let mut ctx = FastInferenceContext::new();
            let mut evals = 0;
            let mut forced_evals = 0;
            let mut max_plies = 0;
            let mut guide =
                |c: &Combat, actions: &[CombatActionRef], previews: &[ActionPreview]| {
                    evals += 1;
                    forced_evals += usize::from(actions.len() == 1);
                    let plays = c.state.next_card_history - combat.state.next_card_history;
                    max_plies = max_plies.max(c.turn - combat.turn + plays as usize);
                    let frame = prepare_combat_fast_frame(c, actions, previews, cache)?;
                    let pred = model.predict_fast_frame(&frame, &mut ctx)?;
                    Ok(SearchGuideOutput::from(pred))
                };
            let result = run_search_direct(
                &combat,
                None,
                None,
                &mut Rng::new(42),
                &mut guide,
                &SearchConfig {
                    simulations: 64,
                    depth: 4,
                    ..Default::default()
                },
                cache,
            )
            .unwrap();
            let effective_branching = 1.0 / result.policy.iter().map(|p| p * p).sum::<f64>();
            // The extra root copies in this fixture are Strike c2/c3 and Defend c5.
            let duplicate_visit_mass: f64 = result
                .visits
                .iter()
                .zip(&result.policy)
                .filter_map(|((action, _), p)| match action {
                    CombatActionRef::Play(play)
                        if matches!(play.copy.as_str(), "c2" | "c3" | "c5") =>
                    {
                        Some(p)
                    }
                    _ => None,
                })
                .sum();
            let total_visits: usize = result.visits.iter().map(|(_, n)| n).sum();
            assert_eq!(total_visits, 64, "HP {enemy_hp}: root visit budget");
            assert_eq!(
                duplicate_visit_mass, 0.0,
                "HP {enemy_hp}: duplicate policy mass"
            );
            assert!(
                result.visits.iter().all(|(action, visits)| {
                    !matches!(action, CombatActionRef::Play(play)
                        if matches!(play.copy.as_str(), "c2" | "c3" | "c5"))
                        || *visits == 0
                }),
                "HP {enemy_hp}: duplicate root copies received visits"
            );
            assert_eq!(forced_evals, 0, "HP {enemy_hp}: forced-action inference");
            assert!(
                max_plies >= if enemy_hp == 1 { 2 } else { 3 },
                "HP {enemy_hp}: expected multi-ply lookahead, got {max_plies}"
            );

            if enemy_hp == 1 {
                let lethal_visits = result
                    .visits
                    .iter()
                    .find_map(|(action, visits)| match action {
                        CombatActionRef::Play(play) if play.copy == "c1" => Some(*visits),
                        _ => None,
                    })
                    .expect("lethal Strike representative c1 must be a root action");
                assert!(
                    result.visits.iter().all(|(action, visits)| {
                        matches!(action, CombatActionRef::Play(play) if play.copy == "c1")
                            || lethal_visits >= *visits
                    }),
                    "lethal Strike representative c1 must be preferred"
                );
                assert!(evals < 64, "terminal wins should prune NN evaluations");
            } else {
                assert!(
                    effective_branching > 1.0,
                    "search should explore multiple root actions"
                );
                assert!(
                    evals <= 65,
                    "NN evaluations should stay bounded by root + simulations"
                );
            }
        }
    }

    #[test]
    fn courier_suspension_backs_up_continuation_estimate_and_never_terminal_loss() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let (combat, potion_pool) = courier_combat_fixture(&cat, &["BGStrike_R"], 10, None);

        let frame = position::previews_with_cache(&combat, cache, FrameOptions::default()).unwrap();
        let courier_action = frame
            .actions
            .iter()
            .find(|a| matches!(a, CombatActionRef::UseRelic(_)))
            .expect("Courier UseRelic must be legal")
            .clone();

        // Confirm stepping the real Courier activation produces a live suspended combat.
        let suspended = position::step_owned_with_cache(combat.clone(), &courier_action, cache)
            .expect("step Courier");
        assert!(!position::is_terminal(&suspended));
        assert!(position::is_suspended(&suspended));
        assert!(suspended.legal_actions().unwrap().is_empty());

        // Search refuses to start at an already-suspended root (handled by Run::OpenCombatItem).
        let mut root_err_guide = |_combat: &Combat,
                                  _actions: &[CombatActionRef],
                                  _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            Ok(SearchGuideOutput {
                policy: Vec::new(),
                value: [0.5, 0.5],
            })
        };
        assert!(run_search_direct(
            &suspended,
            Some(&potion_pool),
            None,
            &mut Rng::new(1),
            &mut root_err_guide,
            &SearchConfig {
                simulations: 1,
                depth: 4,
                ..SearchConfig::default()
            },
            cache,
        )
        .is_err());

        // 1) Depth-1 continuation estimate: selecting UseRelic(Courier) resumes the
        // determinized combat and backs up the guide's continuation value [0.75, 0.85]
        // (utility = 0.77), instead of baseline's terminal-loss [0.0, 1.0] (utility = 0.20).
        let mut trigger_memo = HashMap::new();
        let (root_key, _) = combat_obs_key(&combat, cache, &mut trigger_memo).unwrap();
        let mut priors = vec![0.01; frame.actions.len()];
        let courier_idx = frame
            .actions
            .iter()
            .position(|a| *a == courier_action)
            .unwrap();
        priors[courier_idx] = 0.99;
        let sum: f64 = priors.iter().sum();
        for p in &mut priors {
            *p /= sum;
        }
        let mut tree: HashMap<CombatObsKey, SearchNode> = HashMap::new();
        tree.insert(
            root_key.clone(),
            make_node(&frame.actions, &priors, [0.5, 0.5], &mut Rng::new(7)),
        );
        let mut guide = |_c: &Combat,
                         actions: &[CombatActionRef],
                         _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            let n = actions.len().max(1);
            Ok(SearchGuideOutput {
                policy: vec![1.0 / n as f64; actions.len()],
                value: [0.75, 0.85],
            })
        };
        let backed_up = visit_direct(
            combat.clone(),
            &mut tree,
            &mut guide,
            &mut Rng::new(99),
            1,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        let root_node = tree.get(&root_key).unwrap();
        let courier_edge = root_node
            .edges
            .iter()
            .find(|e| e.action == courier_action)
            .unwrap();
        assert_eq!(courier_edge.visits, 1);
        assert_eq!(backed_up, [0.75, 0.85]);
        assert!(
            (courier_edge.total - utility([0.75, 0.85])).abs() < 1e-12,
            "expected continuation utility 0.77, got {}",
            courier_edge.total
        );

        // 2) Deeper continuation search: when lethal Strike is in hand after Courier,
        // visit 1 expands the resumed combat with guide value [0.75, 0.85] and visit 2
        // continues through the resumed combat to the exact terminal win [1.0, 1.0].
        let (lethal_combat, _lethal_known) =
            courier_combat_fixture(&cat, &["BGStrike_R"], 10, Some(1));
        let lethal_frame =
            position::previews_with_cache(&lethal_combat, cache, FrameOptions::default()).unwrap();
        let (lethal_root_key, _) =
            combat_obs_key(&lethal_combat, cache, &mut trigger_memo).unwrap();
        let mut lethal_priors = vec![0.001; lethal_frame.actions.len()];
        let lethal_courier_idx = lethal_frame
            .actions
            .iter()
            .position(|a| *a == courier_action)
            .unwrap();
        lethal_priors[lethal_courier_idx] = 0.999;
        let lsum: f64 = lethal_priors.iter().sum();
        for p in &mut lethal_priors {
            *p /= lsum;
        }
        let mut lethal_tree: HashMap<CombatObsKey, SearchNode> = HashMap::new();
        lethal_tree.insert(
            lethal_root_key.clone(),
            make_node(
                &lethal_frame.actions,
                &lethal_priors,
                [0.5, 0.5],
                &mut Rng::new(7),
            ),
        );
        let mut lethal_guide = |_c: &Combat,
                                actions: &[CombatActionRef],
                                _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            let mut policy = vec![0.001; actions.len()];
            if let Some(play_idx) = actions
                .iter()
                .position(|a| matches!(a, CombatActionRef::Play { .. }))
            {
                policy[play_idx] = 0.999;
            }
            let s: f64 = policy.iter().sum();
            for p in &mut policy {
                *p /= s;
            }
            Ok(SearchGuideOutput {
                policy,
                value: [0.75, 0.85],
            })
        };
        let mut local_rng = Rng::new(99);
        let v1 = visit_direct(
            lethal_combat.clone(),
            &mut lethal_tree,
            &mut lethal_guide,
            &mut local_rng,
            4,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        let v2 = visit_direct(
            lethal_combat.clone(),
            &mut lethal_tree,
            &mut lethal_guide,
            &mut local_rng,
            4,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        assert_eq!(v1, [0.75, 0.85]);
        assert_eq!(v2, [1.0, 1.0]);
    }

    #[test]
    fn terminal_win_and_loss_leaves_back_up_exact_outcome_values() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let mut trigger_memo = HashMap::new();

        // 1) Genuinely terminal win at 7/10 HP -> exact [1.0, 0.7] (utility = 0.94).
        let (win_combat, _known) = courier_combat_fixture(&cat, &["BGStrike_R"], 7, Some(1));
        let win_frame =
            position::previews_with_cache(&win_combat, cache, FrameOptions::default()).unwrap();
        let strike_action = win_frame
            .actions
            .iter()
            .find(|a| matches!(a, CombatActionRef::Play { .. }))
            .expect("Strike must be legal")
            .clone();
        let (win_root_key, _) = combat_obs_key(&win_combat, cache, &mut trigger_memo).unwrap();
        let mut win_priors = vec![0.001; win_frame.actions.len()];
        let strike_idx = win_frame
            .actions
            .iter()
            .position(|a| *a == strike_action)
            .unwrap();
        win_priors[strike_idx] = 0.999;
        let s: f64 = win_priors.iter().sum();
        for p in &mut win_priors {
            *p /= s;
        }
        let mut win_tree = HashMap::new();
        win_tree.insert(
            win_root_key,
            make_node(
                &win_frame.actions,
                &win_priors,
                [0.5, 0.5],
                &mut Rng::new(3),
            ),
        );
        let mut dummy_guide = |_c: &Combat,
                               actions: &[CombatActionRef],
                               _previews: &[ActionPreview]|
         -> Result<SearchGuideOutput, String> {
            Ok(SearchGuideOutput {
                policy: vec![1.0 / actions.len().max(1) as f64; actions.len()],
                value: [0.25, 0.25],
            })
        };
        let win_val = visit_direct(
            win_combat,
            &mut win_tree,
            &mut dummy_guide,
            &mut Rng::new(11),
            4,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        assert_eq!(win_val, [1.0, 0.7]);
        assert!((utility(win_val) - 0.94).abs() < 1e-12);

        // 2) Genuinely terminal loss -> exact [0.0, 0.0] (utility = 0.0).
        let (mut loss_combat, _) = courier_combat_fixture(&cat, &["BGStrike_R"], 1, None);
        // Clear potions and hand so EndTurn is the only legal play and enemy attack kills player.
        loss_combat.state.potions.clear();
        let mut z = loss_combat.state.zones("p").unwrap().clone();
        z.hand.clear();
        z.draw.clear();
        loss_combat.state.put_zones("p", z).unwrap();
        // Force enemy intent to deal lethal damage on turn 1.
        let enemy_id = loss_combat.enemy_order[0].clone();
        let mut rules = (*loss_combat.enemy_rules).clone();
        let lethal_move = crate::catalog::EnemyMove {
            struct_tag: crate::ast::StructTag::default(),
            body: Box::new(crate::ast::Rule::Program(crate::ast::Program::Hits {
                source: crate::ast::Target::Binding("self".to_owned()),
                targets: crate::ast::HitTargets::Targets(vec![crate::ast::Target::Binding(
                    "row_player".to_owned(),
                )]),
                amounts: vec![crate::ast::Quantity::literal("damage", 5)],
                count: crate::ast::Quantity::literal("count", 1),
                kind: "ordinary".to_owned(),
            })),
            next_index: None,
            facing: None,
            sleep_until: None,
            faces: vec![1, 2, 3, 4, 5, 6],
            intent: Box::new(crate::ast::Rule::empty_sequence()),
            branches: Vec::new(),
            acts_last: false,
        };
        let lethal_pattern = crate::catalog::EnemyPattern {
            struct_tag: crate::ast::StructTag::default(),
            script: vec![lethal_move],
            die_moves: Vec::new(),
            loop_start: Some(0),
            setup: Box::new(crate::ast::Rule::empty_sequence()),
        };
        let track = crate::enemies::EnemyPatternOps::select(
            &lethal_pattern,
            &crate::types::EnemyTrack::default(),
            loss_combat.state.die.face,
        )
        .unwrap();
        rules.insert(enemy_id.clone(), lethal_pattern);
        loss_combat.enemy_rules = crate::types::SharedEnemyRules::new(rules);
        loss_combat.enemy_tracks.insert(enemy_id, track);
        crate::enemies::EnemyIntentOps::sync(&mut loss_combat).unwrap();
        let end_turn_combat =
            position::step_owned_with_cache(loss_combat, &CombatActionRef::EndTurn, cache)
                .expect("end turn into lethal enemy attack");
        assert_eq!(end_turn_combat.phase, crate::types::CombatPhase::Lost);
        let mut loss_tree = HashMap::new();
        let loss_val = visit_direct(
            end_turn_combat,
            &mut loss_tree,
            &mut dummy_guide,
            &mut Rng::new(13),
            4,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        assert_eq!(loss_val, [0.0, 0.0]);
        assert!((utility(loss_val) - 0.0).abs() < 1e-12);

        // 3) Unexpected non-terminal closed window (no run_item_request) returns Err,
        // never a silent terminal loss.
        let (mut broken_combat, _) = courier_combat_fixture(&cat, &["BGStrike_R"], 8, None);
        broken_combat.phase = crate::types::CombatPhase::DieLock;
        assert!(matches!(
            classify_boundary(&broken_combat).unwrap(),
            SearchBoundary::ClosedNonTerminal
        ));
        let mut broken_tree = HashMap::new();
        assert!(visit_direct(
            broken_combat,
            &mut broken_tree,
            &mut dummy_guide,
            &mut Rng::new(17),
            4,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .is_err());
    }

    #[test]
    fn forced_moves_and_post_chance_decisions_are_preserved() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let (mut combat, potion_pool) = courier_combat_fixture(
            &cat,
            &[
                "BGStrike_R",
                "BGStrike_R",
                "BGDefend_R",
                "BGDefend_R",
                "BGBash",
                "BGStrike_R",
            ],
            10,
            None,
        );
        // Remove Courier and potions and empty hand so turn 1 has a genuine forced EndTurn
        // (1 legal action), followed by a chance boundary (die roll + draw pile draw)
        // leading into a multi-action turn-2 Decision.
        combat.state.potions.clear();
        combat.state.powers.clear();
        let mut z = combat.state.zones("p").unwrap().clone();
        z.discard.extend(z.hand.drain(..));
        z.discard.append(&mut z.draw);
        z.known_top.clear();
        z.known_draw.clear();
        combat.state.put_zones("p", z).unwrap();

        let mut trigger_memo = HashMap::new();
        assert!(matches!(
            classify_boundary(&combat).unwrap(),
            SearchBoundary::Forced(CombatAction::EndTurn)
        ));

        let config = SearchConfig {
            simulations: 8,
            depth: 6,
            dirichlet_noise: false,
            ..SearchConfig::default()
        };
        let mut rng = Rng::new(77);
        let result = run_search_direct(
            &combat,
            Some(&potion_pool),
            None,
            &mut rng,
            &mut |_, _, _| panic!("forced root must skip inference"),
            &config,
            cache,
        )
        .unwrap();
        assert_eq!(result.action, CombatActionRef::EndTurn);
        assert_eq!(result.visits, vec![(CombatActionRef::EndTurn, 8)]);
        assert_eq!(rng, Rng::new(77));

        let sample = belief::sample(&combat, Some(&potion_pool), &mut rng).unwrap();
        let mut tree = HashMap::new();
        let mut guide_calls = 0;
        let value = visit_direct(
            sample,
            &mut tree,
            &mut |c, actions, _| {
                guide_calls += 1;
                assert_eq!(c.turn, combat.turn + 1);
                assert!(actions.len() > 1);
                Ok(SearchGuideOutput {
                    policy: vec![1.0 / actions.len() as f64; actions.len()],
                    value: [0.6, 0.8],
                })
            },
            &mut rng,
            1,
            DEFAULT_EXPLORATION,
            cache,
            FrameOptions::default(),
            &[],
            &mut trigger_memo,
        )
        .unwrap();
        assert_eq!(value, [0.6, 0.8]);
        assert_eq!(guide_calls, 1);
        assert_eq!(
            tree.len(),
            1,
            "the decision still has a ply available to expand"
        );
    }

    #[test]
    fn forced_only_combat_has_a_transition_bound() {
        use crate::ast::Rule;
        use crate::types::SharedEnemyRules;

        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::new();
        let (mut combat, _) = courier_combat_fixture(&cat, &[], 10, None);
        combat.state.potions.clear();
        combat.state.powers.clear();
        let mut rules = (*combat.enemy_rules).clone();
        for pattern in rules.values_mut() {
            for mv in pattern.script.iter_mut().chain(&mut pattern.die_moves) {
                *mv.body = Rule::empty_sequence();
                *mv.intent = Rule::empty_sequence();
            }
        }
        combat.enemy_rules = SharedEnemyRules::new(rules);
        let mut tree = HashMap::new();
        let result = visit_direct(
            combat,
            &mut tree,
            &mut |_, _, _| panic!("forced chain must skip inference"),
            &mut Rng::new(1),
            0,
            DEFAULT_EXPLORATION,
            &cache,
            FrameOptions::default(),
            &[],
            &mut HashMap::new(),
        );
        assert_eq!(
            result.unwrap_err(),
            "exceeded forced combat transition limit during search"
        );
        assert!(tree.is_empty());
    }

    #[test]
    fn courier_continuation_does_not_leak_concealed_order_or_live_rng() {
        let cat = load_board_game_catalog();
        let cache = StaticObservationCache::get_or_init_global(&cat).unwrap();
        let (mut combat_a, _) = courier_combat_fixture(
            &cat,
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGStrike_R",
                "BGDefend_R",
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
            ],
            10,
            None,
        );
        // Put 3 concealed cards in draw and 3 cards in discard (keeping discard_top fixed),
        // and 3 concealed potions in potion_deck.
        let mut z = combat_a.state.zones("p").unwrap().clone();
        let all_cards: Vec<String> = z
            .hand
            .drain(..)
            .chain(z.draw.drain(..))
            .chain(z.discard.drain(..))
            .collect();
        z.hand = all_cards[0..2].to_vec();
        z.draw = all_cards[2..5].to_vec();
        z.discard = all_cards[5..8].to_vec();
        z.known_top.clear();
        z.known_draw = z.draw.clone();
        z.known_draw.sort();
        combat_a.state.put_zones("p", z).unwrap();

        let p_fire = cat.potion("BGFire Potion").unwrap().clone();
        let p_block = cat.potion("BGBlock Potion").unwrap().clone();
        let p_swift = cat.potion("BGSwift Potion").unwrap().clone();
        let extra_potions: Vec<crate::catalog::Potion> = cat
            .potions
            .values()
            .filter(|p| p.key != p_fire.key && p.key != p_block.key && p.key != p_swift.key)
            .take(2)
            .cloned()
            .collect();
        let p_extra_1 = extra_potions[0].clone();
        let p_extra_2 = extra_potions[1].clone();
        combat_a.state.potion_deck =
            Some(vec![p_swift.clone(), p_extra_1.clone(), p_extra_2.clone()].into());
        let potion_pool = vec![
            p_fire,
            p_block,
            p_swift.clone(),
            p_extra_1.clone(),
            p_extra_2.clone(),
        ];
        combat_a.state.rng = Rng::new(11111);

        // Build combat_b with identical public state, but reversed concealed draw order,
        // permuted concealed discard order below discard_top, reversed potion_deck order,
        // and a completely different live RNG seed.
        let mut combat_b = combat_a.clone();
        let mut zb = combat_b.state.zones("p").unwrap().clone();
        zb.draw.reverse();
        zb.discard.swap(0, 1); // preserve discard.last() (public discard_top)
        combat_b.state.put_zones("p", zb).unwrap();
        combat_b.state.potion_deck = Some(vec![p_extra_2, p_extra_1, p_swift].into());
        combat_b.state.rng = Rng::new(99999);

        let config = SearchConfig {
            simulations: 6,
            depth: 6,
            dirichlet_noise: false,
            ..SearchConfig::default()
        };
        let make_guide = || {
            move |_combat: &Combat,
                  actions: &[CombatActionRef],
                  _previews: &[ActionPreview]|
                  -> Result<SearchGuideOutput, String> {
                let mut policy = vec![0.01; actions.len()];
                if let Some(idx) = actions
                    .iter()
                    .position(|a| matches!(a, CombatActionRef::UseRelic(_)))
                {
                    policy[idx] = 0.99;
                }
                let s: f64 = policy.iter().sum();
                for p in &mut policy {
                    *p /= s;
                }
                Ok(SearchGuideOutput {
                    policy,
                    value: [0.72, 0.88],
                })
            }
        };

        let mut guide_a = make_guide();
        let mut guide_b = make_guide();
        let res_a = run_search_direct(
            &combat_a,
            Some(&potion_pool),
            None,
            &mut Rng::new(1234),
            &mut guide_a,
            &config,
            cache,
        )
        .expect("search combat_a");
        let res_b = run_search_direct(
            &combat_b,
            Some(&potion_pool),
            None,
            &mut Rng::new(1234),
            &mut guide_b,
            &config,
            cache,
        )
        .expect("search combat_b");

        assert_eq!(
            res_a, res_b,
            "concealed draw/discard/potion order and live RNG must not leak into Courier search"
        );
        let courier_visits = res_a
            .visits
            .iter()
            .find(|(a, _)| matches!(a, CombatActionRef::UseRelic(_)))
            .map(|(_, v)| *v)
            .unwrap_or(0);
        assert!(
            courier_visits > 0,
            "regression must actually explore the Courier branch"
        );
    }
}
