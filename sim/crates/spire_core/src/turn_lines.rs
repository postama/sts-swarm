//! Deterministic, public-information enumeration of full-turn play lines.

use std::collections::{HashSet, VecDeque};

use serde::{Deserialize, Serialize};

use crate::combat::{CombatTransition, DecisionWindow};
use crate::events::EventType;
use crate::model_observation::{
    combat_action_pairs_from_legal, combat_action_pairs_with_cache, combat_action_refs_with_legal,
    combat_obs_key_with_actions, CombatActionRef, CombatObsKey, StaticObservationCache,
    TriggerMemo,
};
use crate::position;
use crate::resolver::BlockedEffect;
use crate::search::ActionGroups;
use crate::types::{Combat, CombatPhase, Outcome};

pub const DEFAULT_TURN_MAX_DEPTH: usize = 24;
pub const DEFAULT_TURN_BEAM_WIDTH: usize = 64;
pub const DEFAULT_TURN_MAX_TRANSITIONS: usize = 512;
pub const DEFAULT_TURN_MAX_LINES: usize = 128;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TurnLineConfig {
    /// Maximum decision plies; inert end-of-turn discard cleanup occupies one ply,
    /// while each individual discard step counts toward `stats.transitions`.
    pub max_depth: usize,
    pub beam_width: usize,
    pub max_transitions: usize,
    pub max_lines: usize,
}

impl Default for TurnLineConfig {
    fn default() -> Self {
        Self {
            max_depth: DEFAULT_TURN_MAX_DEPTH,
            beam_width: DEFAULT_TURN_BEAM_WIDTH,
            max_transitions: DEFAULT_TURN_MAX_TRANSITIONS,
            max_lines: DEFAULT_TURN_MAX_LINES,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TurnLineBoundary {
    TurnComplete,
    Terminal(Outcome),
    Chance(BlockedEffect),
    Suspended,
}

#[derive(Clone)]
pub struct TurnPlayLine {
    pub actions: Vec<CombatActionRef>,
    pub(crate) combat: Combat,
    pub obs_key: CombatObsKey,
    pub boundary: TurnLineBoundary,
}

impl std::fmt::Debug for TurnPlayLine {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("TurnPlayLine")
            .field("actions", &self.actions)
            .field("obs_key", &self.obs_key)
            .field("boundary", &self.boundary)
            .finish()
    }
}

impl PartialEq for TurnPlayLine {
    fn eq(&self, other: &Self) -> bool {
        (self.actions.as_slice(), &self.obs_key, &self.boundary)
            == (other.actions.as_slice(), &other.obs_key, &other.boundary)
    }
}

impl TurnPlayLine {
    /// Returns the public combat observation at this line boundary.
    pub fn observe(&self, cache: &StaticObservationCache) -> Result<serde_json::Value, String> {
        if matches!(self.boundary, TurnLineBoundary::Chance(_)) {
            crate::model_observation::observe_combat_with_legal(&self.combat, &[], cache)
        } else {
            crate::model_observation::observe_combat_with_cache(&self.combat, cache)
        }
    }

    /// Samples a fresh public-belief determinization and advances the resolved turn.
    pub fn sample_next_turn(
        &self,
        potion_pool: Option<&[crate::catalog::Potion]>,
        rng: &mut crate::rng::Rng,
    ) -> Result<SampledTurn, String> {
        if self.boundary != TurnLineBoundary::TurnComplete {
            return Err("line must end at a completed turn".to_owned());
        }
        let belief = crate::belief::prepare(&self.combat, potion_pool)?;
        let combat = crate::belief::sample_prepared(&self.combat, &belief, rng)?;
        Ok(SampledTurn {
            combat: combat.advance_turn_start()?,
        })
    }

    /// Returns a terminal outcome, if this line ends combat.
    pub fn outcome(&self) -> Result<Option<crate::position::PositionOutcome>, String> {
        if matches!(self.boundary, TurnLineBoundary::Terminal(_)) {
            Ok(Some(position::outcome(&self.combat)?))
        } else {
            Ok(None)
        }
    }
}

#[derive(Clone)]
pub struct SampledTurn {
    combat: Combat,
}

impl std::fmt::Debug for SampledTurn {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("SampledTurn")
            .field("turn", &self.combat.turn)
            .field("phase", &self.combat.phase)
            .field("decision_window", &self.combat.decision_window())
            .finish()
    }
}

impl SampledTurn {
    pub fn turn(&self) -> usize {
        self.combat.turn
    }
    pub fn phase(&self) -> CombatPhase {
        self.combat.phase
    }
    pub fn observe(&self, cache: &StaticObservationCache) -> Result<serde_json::Value, String> {
        crate::model_observation::observe_combat_with_cache(&self.combat, cache)
    }
    pub fn obs_key(&self, cache: &StaticObservationCache) -> Result<CombatObsKey, String> {
        let mut memo = TriggerMemo::new();
        Ok(crate::model_observation::combat_obs_key(&self.combat, cache, &mut memo)?.0)
    }
    pub fn outcome(&self) -> Result<Option<crate::position::PositionOutcome>, String> {
        if position::is_terminal(&self.combat) {
            Ok(Some(position::outcome(&self.combat)?))
        } else {
            Ok(None)
        }
    }
    pub fn enumerate_lines(
        &self,
        bottled: &[String],
        config: &TurnLineConfig,
        cache: &StaticObservationCache,
    ) -> Result<TurnLineEnumeration, String> {
        enumerate_turn_lines(&self.combat, bottled, config, cache)
    }
    pub fn replay_actions(
        mut self,
        actions: &[CombatActionRef],
        cache: &StaticObservationCache,
    ) -> Result<Self, String> {
        let root_turn = self.combat.turn;
        for action in actions {
            self.combat =
                position::step_turn_owned_with_cache(self.combat, action, root_turn, cache)?;
            if self.combat.turn > root_turn {
                break;
            }
        }
        Ok(self)
    }
    pub fn advance_turn_start(self) -> Result<Self, String> {
        Ok(Self {
            combat: self.combat.advance_turn_start()?,
        })
    }
}

/// Replays a turn from one fresh public-belief sample to its pre-draw checkpoint.
pub fn replay_sampled_turn(
    combat: &Combat,
    actions: &[CombatActionRef],
    potion_pool: Option<&[crate::catalog::Potion]>,
    rng: &mut crate::rng::Rng,
    cache: &StaticObservationCache,
) -> Result<SampledTurn, String> {
    let belief = crate::belief::prepare(combat, potion_pool)?;
    let sampled = crate::belief::sample_prepared(combat, &belief, rng)?;
    SampledTurn { combat: sampled }.replay_actions(actions, cache)
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TurnLineStats {
    /// Number of engine preview transitions, including automatic die-lock steps.
    pub transitions: usize,
    pub states_expanded: usize,
    pub deduplicated: usize,
    pub beam_pruned: usize,
    pub truncated: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct TurnLineEnumeration {
    pub lines: Vec<TurnPlayLine>,
    pub stats: TurnLineStats,
}

struct Node {
    combat: Combat,
    actions: Vec<CombatActionRef>,
    dedup_key: CombatObsKey,
}

struct DeferredCleanup {
    depth: usize,
    node: Node,
    pairs: Vec<(CombatActionRef, crate::types::CombatAction)>,
    representatives: Vec<usize>,
    next: usize,
    expanded: bool,
}

fn unique_action_pairs(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<Vec<(CombatActionRef, crate::types::CombatAction)>, String> {
    let mut pairs = combat_action_pairs_with_cache(combat, cache)?;
    pairs.dedup_by(|a, b| a.0 == b.0);
    Ok(pairs)
}

fn bounded_action_pairs(
    combat: &Combat,
    limit: usize,
    cache: &StaticObservationCache,
) -> Result<(Vec<(CombatActionRef, crate::types::CombatAction)>, bool), String> {
    let (mut pairs, truncated) = if combat.decision_window() == DecisionWindow::Choice {
        let (actions, truncated) = crate::choices::Choices::available_bounded(&combat.state, limit);
        (combat_action_pairs_from_legal(&actions)?, truncated)
    } else {
        (unique_action_pairs(combat, cache)?, false)
    };
    pairs.sort_by(|a, b| a.0.cmp(&b.0));
    pairs.dedup_by(|a, b| a.0 == b.0);
    Ok((pairs, truncated))
}

fn beam_priority(root: &Combat, state: &Combat) -> f64 {
    let mut score = 0.0;
    for id in &root.enemy_order {
        let Some(before) = root.state.actors.get(id) else {
            continue;
        };
        let Some(after) = state.state.actors.get(id) else {
            score += 100.0;
            continue;
        };
        score += (before.hp - after.hp) as f64 * 2.0;
        score += (before.block - after.block) as f64 * 0.25;
        score += (after.hp <= 0) as u8 as f64 * 100.0;
        score += state.state.poison.get(id).copied().unwrap_or_default() as f64 * 1.2;
        score += after.weak as f64 * 2.0 + after.vulnerable as f64 * 2.5;
    }
    for id in &state.enemy_order {
        if root.enemy_order.contains(id) {
            continue;
        }
        if let Some(enemy) = state.state.actors.get(id).filter(|enemy| enemy.hp > 0) {
            score -= enemy.hp as f64 * 2.0 + 20.0;
        }
    }
    if let (Some(before), Some(after)) = (
        root.state.actors.get(&root.player),
        state.state.actors.get(&state.player),
    ) {
        score += (after.hp - before.hp) as f64 * 3.0;
        score += after.block as f64 * 0.5;
        score += after.strength as f64 * 2.0;
        score += after.orbs.len() as f64 * 1.5;
        score += state
            .state
            .shivs
            .get(&state.player)
            .copied()
            .unwrap_or_default() as f64;
        score += after.energy as f64 * 0.5 + after.miracles as f64 * 0.5;
    }
    score += state
        .state
        .powers
        .get(&state.player)
        .into_iter()
        .flat_map(|powers| powers.values())
        .map(|power| power.stacks)
        .sum::<i64>() as f64;
    score += state
        .state
        .zones
        .get(&state.player)
        .map_or(0, |zones| zones.hand.len()) as f64
        * 0.1;
    score
}

pub fn enumerate_turn_lines(
    combat: &Combat,
    bottled: &[String],
    config: &TurnLineConfig,
    cache: &StaticObservationCache,
) -> Result<TurnLineEnumeration, String> {
    if config.max_depth == 0
        || config.beam_width == 0
        || config.max_transitions == 0
        || config.max_lines == 0
    {
        return Err("turn line limits must be greater than zero".to_owned());
    }
    if position::is_terminal(combat) {
        return Err("cannot enumerate a terminal combat".to_owned());
    }
    if position::is_suspended(combat) {
        return Err("cannot enumerate a suspended combat".to_owned());
    }
    if bounded_action_pairs(combat, 1, cache)?.0.is_empty() {
        return Err("combat has no legal actions".to_owned());
    }

    let mut search = TurnEnumerator {
        root: combat,
        root_turn: combat.turn,
        bottled,
        config,
        cache,
        lines: Vec::new(),
        seen_lines: HashSet::new(),
        seen_chance: HashSet::new(),
        visited_mid: HashSet::new(),
        stats: TurnLineStats::default(),
        trigger_memo: TriggerMemo::new(),
    };
    let root_dedup_key = if combat.decision_window() == DecisionWindow::Choice {
        combat_obs_key_with_actions(combat, Vec::new(), cache, &mut search.trigger_memo)?
    } else {
        let (root_pairs, root_truncated) =
            bounded_action_pairs(combat, config.max_transitions, cache)?;
        search.stats.truncated |= root_truncated;
        let root_refs = root_pairs
            .iter()
            .map(|(reference, _)| reference.clone())
            .collect();
        combat_obs_key_with_actions(combat, root_refs, cache, &mut search.trigger_memo)?
    };
    search.visited_mid.insert(root_dedup_key.clone());

    let root_node = Node {
        combat: combat.clone(),
        actions: Vec::new(),
        dedup_key: root_dedup_key,
    };
    let mut deferred_cleanup = Vec::new();
    search.expand_active_layers(vec![root_node], 0, &mut deferred_cleanup)?;
    let mut cleanup = VecDeque::new();
    let mut ranked_cleanup = deferred_cleanup
        .into_iter()
        .enumerate()
        .filter_map(|(index, entry)| {
            if entry.depth >= config.max_depth {
                search.stats.truncated = true;
                None
            } else {
                Some((index, entry))
            }
        })
        .collect::<Vec<_>>();
    ranked_cleanup.sort_by(|(ai, a), (bi, b)| {
        beam_priority(search.root, &b.node.combat)
            .total_cmp(&beam_priority(search.root, &a.node.combat))
            .then_with(|| ai.cmp(bi))
    });
    cleanup.extend(ranked_cleanup.into_iter().map(|(_, entry)| entry));
    while let Some(mut entry) = cleanup.pop_front() {
        if entry.next >= entry.representatives.len() {
            continue;
        }
        if entry.depth >= config.max_depth {
            search.stats.truncated = true;
            continue;
        }
        if search.stats.transitions >= config.max_transitions
            || search.lines.len() >= config.max_lines
        {
            search.stats.truncated = true;
            break;
        }
        if !entry.expanded {
            search.stats.states_expanded += 1;
            entry.expanded = true;
        }
        let rep_ix = entry.representatives[entry.next];
        entry.next += 1;
        let cleanup_depth = entry.depth;
        let mut routed = Vec::new();
        search.collapse_discard_rep(&entry.node, &entry.pairs, rep_ix, &mut routed)?;
        if entry.next < entry.representatives.len() {
            cleanup.push_back(entry);
        }
        if !routed.is_empty() {
            if cleanup_depth + 1 >= config.max_depth {
                search.stats.truncated = true;
            } else {
                let mut nested_cleanup = Vec::new();
                search.expand_active_layers(routed, cleanup_depth + 1, &mut nested_cleanup)?;
                cleanup.extend(nested_cleanup);
            }
        }
    }
    Ok(TurnLineEnumeration {
        lines: search.lines,
        stats: search.stats,
    })
}

fn can_collapse_discard(combat: &Combat, root_turn: usize) -> bool {
    combat.turn == root_turn
        && combat.decision_window() == DecisionWindow::Discard
        && !combat.state.reactions.triggers.values().any(|trigger| {
            trigger.event == EventType::CardDiscarded.as_str()
                || trigger.event == EventType::CardMoved.as_str()
        })
}

struct TurnEnumerator<'a> {
    root: &'a Combat,
    root_turn: usize,
    bottled: &'a [String],
    config: &'a TurnLineConfig,
    cache: &'a StaticObservationCache,
    lines: Vec<TurnPlayLine>,
    seen_lines: HashSet<(CombatObsKey, TurnLineBoundary)>,
    seen_chance: HashSet<(CombatObsKey, CombatActionRef)>,
    visited_mid: HashSet<CombatObsKey>,
    stats: TurnLineStats,
    trigger_memo: TriggerMemo,
}

impl TurnEnumerator<'_> {
    fn prepare_cleanup(&self, depth: usize, node: Node) -> Result<DeferredCleanup, String> {
        let pairs = unique_action_pairs(&node.combat, self.cache)?
            .into_iter()
            .filter(|(reference, _)| matches!(reference, CombatActionRef::Discard(_)))
            .collect::<Vec<_>>();
        if pairs.is_empty() {
            return Err("discard window has no legal discard actions".to_owned());
        }
        let refs = pairs
            .iter()
            .map(|(reference, _)| reference.clone())
            .collect::<Vec<_>>();
        let representatives =
            ActionGroups::new(&node.combat, &refs, self.bottled, self.cache)?.representatives;
        Ok(DeferredCleanup {
            depth,
            node,
            pairs,
            representatives,
            next: 0,
            expanded: false,
        })
    }

    fn expand_active_layers(
        &mut self,
        mut frontier: Vec<Node>,
        start_depth: usize,
        deferred_cleanup: &mut Vec<DeferredCleanup>,
    ) -> Result<(), String> {
        for depth in start_depth..self.config.max_depth {
            if frontier.is_empty() {
                break;
            }
            let mut active = Vec::new();
            let mut discard_nodes = Vec::new();
            for node in std::mem::take(&mut frontier) {
                if can_collapse_discard(&node.combat, self.root_turn) {
                    discard_nodes.push(node);
                } else {
                    active.push(node);
                }
            }
            let mut next = Vec::new();
            let has_resolved_line = self
                .lines
                .iter()
                .any(|line| !matches!(line.boundary, TurnLineBoundary::Chance(_)));
            if !has_resolved_line && !discard_nodes.is_empty() {
                let first = self.prepare_cleanup(depth, discard_nodes.remove(0))?;
                let mut first = first;
                let mut baseline_routed = Vec::new();
                if let Some(&rep_ix) = first.representatives.first() {
                    self.stats.states_expanded += 1;
                    first.expanded = true;
                    first.next = 1;
                    self.collapse_discard_rep(
                        &first.node,
                        &first.pairs,
                        rep_ix,
                        &mut baseline_routed,
                    )?;
                }
                if first.next < first.representatives.len() {
                    deferred_cleanup.push(first);
                }
                for node in discard_nodes {
                    deferred_cleanup.push(self.prepare_cleanup(depth, node)?);
                }
                if !baseline_routed.is_empty() {
                    if depth + 1 >= self.config.max_depth {
                        self.stats.truncated = true;
                    } else {
                        self.expand_active_layers(baseline_routed, depth + 1, deferred_cleanup)?;
                    }
                }
            } else {
                for node in discard_nodes {
                    deferred_cleanup.push(self.prepare_cleanup(depth, node)?);
                }
            }
            let active_len = active.len();
            for (node_index, node) in active.into_iter().enumerate() {
                if self.stats.transitions >= self.config.max_transitions
                    || self.lines.len() >= self.config.max_lines
                {
                    self.stats.truncated = true;
                    break;
                }
                self.stats.states_expanded += 1;
                let remaining = self
                    .config
                    .max_transitions
                    .saturating_sub(self.stats.transitions)
                    .max(1);
                let (pairs, choice_truncated) =
                    bounded_action_pairs(&node.combat, remaining, self.cache)?;
                self.stats.truncated |= choice_truncated;
                let refs = pairs
                    .iter()
                    .map(|(reference, _)| reference.clone())
                    .collect::<Vec<_>>();
                let groups = ActionGroups::new(&node.combat, &refs, self.bottled, self.cache)?;
                for (action_index, &ix) in groups.representatives.iter().enumerate() {
                    if self.stats.transitions >= self.config.max_transitions
                        || self.lines.len() >= self.config.max_lines
                    {
                        self.stats.truncated = true;
                        break;
                    }
                    let (action_ref, action) = &pairs[ix];
                    let engine_steps = if position::commits_die_lock(&node.combat, action) {
                        2
                    } else {
                        1
                    };
                    if self.stats.transitions + engine_steps > self.config.max_transitions {
                        self.stats.truncated = true;
                        continue;
                    }
                    let mut path = node.actions.clone();
                    path.push(action_ref.clone());
                    let (transition, engine_steps) =
                        position::preview_turn_action(&node.combat, action, self.root_turn)?;
                    self.stats.transitions += engine_steps;
                    self.route_transition(
                        transition,
                        path,
                        &mut next,
                        Some((node.dedup_key.clone(), action_ref.clone())),
                    )?;
                    if self.lines.len() >= self.config.max_lines {
                        if action_index + 1 < groups.representatives.len()
                            || node_index + 1 < active_len
                            || !next.is_empty()
                            || !deferred_cleanup.is_empty()
                        {
                            self.stats.truncated = true;
                        }
                        break;
                    }
                }
            }
            if next.len() > self.config.beam_width {
                let dropped = next.len() - self.config.beam_width;
                let mut ranked = next.drain(..).enumerate().collect::<Vec<_>>();
                ranked.sort_by(|(ai, a), (bi, b)| {
                    beam_priority(self.root, &b.combat)
                        .total_cmp(&beam_priority(self.root, &a.combat))
                        .then_with(|| ai.cmp(bi))
                });
                next = ranked
                    .into_iter()
                    .map(|(_, node)| node)
                    .take(self.config.beam_width)
                    .collect();
                self.stats.beam_pruned += dropped;
                self.stats.truncated = true;
            }
            frontier = next;
        }
        if !frontier.is_empty() {
            self.stats.truncated = true;
        }
        Ok(())
    }

    fn route_transition(
        &mut self,
        transition: CombatTransition,
        path: Vec<CombatActionRef>,
        next_frontier: &mut Vec<Node>,
        chance_identity: Option<(CombatObsKey, CombatActionRef)>,
    ) -> Result<(), String> {
        match transition {
            CombatTransition::RequiresChance {
                combat,
                blocked_effect,
                ..
            } => self.emit(
                combat,
                path,
                TurnLineBoundary::Chance(blocked_effect),
                chance_identity,
            ),
            CombatTransition::RequiresRunChoice { combat, .. } => {
                self.emit(combat, path, TurnLineBoundary::Suspended, None)
            }
            CombatTransition::RequiresChoice { combat, .. }
            | CombatTransition::Resolved { combat, .. } => {
                let boundary = if combat.phase == CombatPhase::Won {
                    Some(TurnLineBoundary::Terminal(Outcome::Won))
                } else if combat.phase == CombatPhase::Lost {
                    Some(TurnLineBoundary::Terminal(Outcome::Lost))
                } else if position::is_suspended(&combat) {
                    Some(TurnLineBoundary::Suspended)
                } else if combat.turn > self.root_turn {
                    Some(TurnLineBoundary::TurnComplete)
                } else {
                    None
                };
                if let Some(boundary) = boundary {
                    return self.emit(combat, path, boundary, None);
                }
                {
                    let choice_window = combat.decision_window() == DecisionWindow::Choice;
                    let (pairs, truncated) = bounded_action_pairs(
                        &combat,
                        if choice_window {
                            1
                        } else {
                            self.config.max_transitions
                        },
                        self.cache,
                    )?;
                    self.stats.truncated |= !choice_window && truncated;
                    if pairs.is_empty() {
                        return Err("non-terminal combat has no legal actions and no pending run-item handoff".to_owned());
                    }
                    let actions: Vec<_> = pairs
                        .iter()
                        .map(|(reference, _)| reference.clone())
                        .collect();
                    let dedup_key = combat_obs_key_with_actions(
                        &combat,
                        if choice_window {
                            Vec::new()
                        } else {
                            actions.clone()
                        },
                        self.cache,
                        &mut self.trigger_memo,
                    )?;
                    if self.visited_mid.insert(dedup_key.clone()) {
                        next_frontier.push(Node {
                            combat,
                            actions: path,
                            dedup_key,
                        });
                    } else {
                        self.stats.deduplicated += 1;
                    }
                }
                Ok(())
            }
        }
    }

    fn collapse_discard_rep(
        &mut self,
        node: &Node,
        pairs: &[(CombatActionRef, crate::types::CombatAction)],
        last_ix: usize,
        post_cleanup: &mut Vec<Node>,
    ) -> Result<(), String> {
        let sequence = pairs
            .iter()
            .enumerate()
            .filter_map(|(ix, _)| (ix != last_ix).then_some(ix))
            .chain(std::iter::once(last_ix))
            .collect::<Vec<_>>();
        let mut current = node.combat.clone();
        let mut path = node.actions.clone();
        let mut final_transition = None;
        for ix in sequence {
            let (action_ref, action) = &pairs[ix];
            let steps = if position::commits_die_lock(&current, action) {
                2
            } else {
                1
            };
            if self.stats.transitions + steps > self.config.max_transitions
                || self.lines.len() >= self.config.max_lines
            {
                self.stats.truncated = true;
                return Ok(());
            }
            path.push(action_ref.clone());
            let (transition, engine_steps) =
                position::preview_turn_action(&current, action, self.root_turn)?;
            self.stats.transitions += engine_steps;
            match transition {
                CombatTransition::Resolved { combat: after, .. }
                    if after.decision_window() == DecisionWindow::Discard
                        && after.turn == self.root_turn =>
                {
                    current = after
                }
                other => {
                    final_transition = Some(other);
                    break;
                }
            }
        }
        if let Some(transition) = final_transition {
            let mut routed = Vec::new();
            self.route_transition(
                transition,
                path.clone(),
                &mut routed,
                path.last().map(|act| (node.dedup_key.clone(), act.clone())),
            )?;
            post_cleanup.extend(routed);
        }
        Ok(())
    }

    fn emit(
        &mut self,
        combat: Combat,
        actions: Vec<CombatActionRef>,
        boundary: TurnLineBoundary,
        chance_identity: Option<(CombatObsKey, CombatActionRef)>,
    ) -> Result<(), String> {
        if self.lines.len() >= self.config.max_lines {
            self.stats.truncated = true;
            return Ok(());
        }
        let legal = if matches!(boundary, TurnLineBoundary::Chance(_)) {
            Vec::new()
        } else {
            let engine_legal = combat.legal_actions()?;
            combat_action_refs_with_legal(&combat, &engine_legal, self.cache)?
        };
        let key = combat_obs_key_with_actions(&combat, legal, self.cache, &mut self.trigger_memo)?;
        let dedup = key.clone();
        if matches!(boundary, TurnLineBoundary::Chance(_)) {
            if let Some(identity) = chance_identity {
                if !self.seen_chance.insert(identity) {
                    self.stats.deduplicated += 1;
                    return Ok(());
                }
            }
        } else if !self.seen_lines.insert((dedup, boundary.clone())) {
            self.stats.deduplicated += 1;
            return Ok(());
        }
        self.lines.push(TurnPlayLine {
            actions,
            combat,
            obs_key: key,
            boundary,
        });
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::ast::{RunItemEffect, RunItemHandoff, StructTag, Target};
    use crate::catalog::BoardGameCatalog;
    use crate::combat::tests::{bg_catalog, catalog_play_combat};
    use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
    use crate::run_decks::Character;
    use crate::search::tests::{courier_combat_fixture, load_board_game_catalog};
    use crate::types::RuntimeRule;

    fn simple_combat(cards: &[&str]) -> (BoardGameCatalog, Combat) {
        let catalog = load_board_game_catalog();
        let combat = catalog_play_combat(cards, &[], &[("e", 20, 0)]);
        (catalog, combat)
    }

    fn assert_turn_line_replay(
        combat: &Combat,
        line: &TurnPlayLine,
        cache: &StaticObservationCache,
    ) {
        let replayed = line
            .actions
            .iter()
            .try_fold(combat.clone(), |state, action| {
                position::step_turn_owned_with_cache(state, action, combat.turn, cache)
            })
            .unwrap();
        let legal =
            combat_action_refs_with_legal(&replayed, &replayed.legal_actions().unwrap(), cache)
                .unwrap();
        let replayed_key =
            combat_obs_key_with_actions(&replayed, legal, cache, &mut TriggerMemo::new()).unwrap();
        assert_eq!(replayed_key, line.obs_key);
        assert_eq!(
            crate::model_observation::observe_combat_with_cache(&replayed, cache).unwrap(),
            line.observe(cache).unwrap()
        );
    }

    #[test]
    fn deterministic_turn_enumerates_distinct_afterstates() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(&["BGStrike_R", "BGDefend_R"], &[], &[("e", 20, 0)]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(result.lines.len(), 6);
        assert_eq!(result.stats.deduplicated, 0);
        let sequences: HashSet<Vec<String>> = result
            .lines
            .iter()
            .map(|line| {
                line.actions
                    .iter()
                    .filter_map(|action| match action {
                        CombatActionRef::Play(play) => Some(play.copy.clone()),
                        _ => None,
                    })
                    .collect()
            })
            .collect();
        assert_eq!(
            sequences,
            HashSet::from([
                Vec::new(),
                vec!["BGDefend_R".to_owned()],
                vec!["BGStrike_R".to_owned()],
                vec!["BGDefend_R".to_owned(), "BGStrike_R".to_owned()],
                vec!["BGStrike_R".to_owned(), "BGDefend_R".to_owned()],
            ])
        );
        for line in &result.lines {
            assert_eq!(line.boundary, TurnLineBoundary::TurnComplete);
            assert!(line.actions.contains(&CombatActionRef::EndTurn));
            assert_eq!(line.combat.phase, CombatPhase::Draw);
            assert_eq!(line.combat.turn, combat.turn + 1);
            line.combat.validate().unwrap();
            assert_turn_line_replay(&combat, line, &cache);
            let replayed = line
                .actions
                .iter()
                .try_fold(combat.clone(), |state, action| {
                    position::step_turn_owned_with_cache(state, action, combat.turn, &cache)
                })
                .unwrap();
            assert_eq!(replayed.turn, line.combat.turn);
            assert!(replayed.validate().is_ok());
        }
        let no_play = result
            .lines
            .iter()
            .find(|line| {
                line.actions
                    .iter()
                    .all(|action| !matches!(action, CombatActionRef::Play(_)))
            })
            .unwrap();
        assert_eq!(
            no_play.combat.state.actor("p").unwrap().hp,
            combat.state.actor("p").unwrap().hp - 1
        );
    }

    #[test]
    fn identical_cards_are_grouped() {
        let catalog = load_board_game_catalog();
        let (combat, _) = courier_combat_fixture(
            &catalog,
            &["BGStrike_R", "BGStrike_R", "BGDefend_R"],
            10,
            None,
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.stats.deduplicated > 0);
        let pairs = unique_action_pairs(&combat, &cache).unwrap();
        let refs: Vec<_> = pairs
            .iter()
            .map(|(reference, _)| reference.clone())
            .collect();
        let groups = ActionGroups::new(&combat, &refs, &[], &cache).unwrap();
        assert_eq!(groups.representatives.iter().filter(|&&ix| matches!(&pairs[ix].0, CombatActionRef::Play(play) if play.copy == "c1" || play.copy == "c2")).count(), 1);
    }

    #[test]
    fn three_play_lethal_survives_deferred_discard_cleanup() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(
            &[
                "BGTwin Strike",
                "BGStrike_R",
                "BGSlice",
                "BGDefend_R",
                "BGLeap",
                "BGDeflect",
            ],
            &[],
            &[("e", 4, 0)],
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_depth: 8,
                beam_width: 1000,
                max_transitions: 120,
                max_lines: 128,
            },
            &cache,
        )
        .unwrap();
        assert!(
            result
                .lines
                .iter()
                .any(|line| line.boundary == TurnLineBoundary::Terminal(Outcome::Won)),
            "stats={:?}",
            result.stats
        );
    }

    #[test]
    fn trigger_condition_copy_reference_preserves_distinct_attack_afterstates() {
        let catalog = bg_catalog().clone();
        let (mut combat, _) =
            courier_combat_fixture(&catalog, &["BGStrike_R", "BGStrike_R"], 10, None);
        let enemy_id = combat.enemy_order[0].clone();
        let mut enemy = combat.state.actor(&enemy_id).unwrap().clone();
        enemy.hp = 20;
        enemy.max_hp = 20;
        combat.state.put_actor(&enemy_id, enemy).unwrap();
        combat.state.actor_mut(&combat.player).unwrap().energy = 1;
        let trigger = crate::events::simple_trigger(
            EventType::CardPlayed,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", 8),
                source: None,
            })),
            None,
            None,
        );
        let mut trigger = trigger;
        trigger.condition = crate::ast::Condition::CardIn(
            Target::Id(combat.player.clone()),
            crate::ast::CardRef::Copy("c2".to_owned()),
            "hand".to_owned(),
        );
        combat
            .state
            .reactions
            .triggers
            .insert("copy_cond".into(), trigger);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(!result.stats.truncated, "stats={:?}", result.stats);
        let attacks = result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .filter(|line| {
                line.actions
                    .iter()
                    .any(|action| matches!(action, CombatActionRef::Play(_)))
            })
            .map(|line| {
                (
                    line.combat.state.actor(&combat.player).unwrap().hp,
                    line.combat.state.actor(&combat.player).unwrap().block,
                )
            })
            .collect::<HashSet<_>>();
        assert!(attacks.contains(&(10, 0)), "afterstates={attacks:?}");
        assert!(attacks.contains(&(6, 0)), "afterstates={attacks:?}");
    }

    #[test]
    fn conditional_quantity_copy_references_preserve_both_attack_afterstates() {
        use crate::ast::{CardRef, Condition, Effect, EffectTarget, Quantity, QuantityExpr, Rule};

        let catalog = bg_catalog().clone();
        let (mut combat, _) =
            courier_combat_fixture(&catalog, &["BGStrike_R", "BGStrike_R"], 10, None);
        let enemy_id = combat.enemy_order[0].clone();
        let mut enemy = combat.state.actor(&enemy_id).unwrap().clone();
        enemy.hp = 20;
        enemy.max_hp = 20;
        combat.state.put_actor(&enemy_id, enemy).unwrap();
        combat.state.actor_mut(&combat.player).unwrap().energy = 1;
        let player_id = combat.player.clone();
        let copy_condition = || {
            Condition::CardIn(
                Target::Id(player_id.clone()),
                CardRef::Copy("c2".to_owned()),
                "hand".to_owned(),
            )
        };
        let conditional_quantity = || Quantity {
            struct_tag: Default::default(),
            unit: "block".to_owned(),
            expression: QuantityExpr::Conditional(
                Box::new(copy_condition()),
                Box::new(Quantity::literal("block", 8)),
                Box::new(Quantity::literal("block", 1)),
            ),
        };
        let effect_trigger = crate::events::simple_trigger(
            EventType::CardPlayed,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: conditional_quantity(),
                source: None,
            })),
            None,
            None,
        );
        combat
            .state
            .reactions
            .triggers
            .insert("conditional_amount".into(), effect_trigger);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(!result.stats.truncated, "stats={:?}", result.stats);
        let afterstates = attack_afterstates(&result, &combat);
        assert!(afterstates.len() >= 2, "afterstates={afterstates:?}");

        let mut comparison_combat = combat;
        comparison_combat.state.potions.clear();
        comparison_combat
            .state
            .reactions
            .triggers
            .remove("conditional_amount");
        let mut comparison_trigger = crate::events::simple_trigger(
            EventType::CardPlayed,
            RuntimeRule::Ast(Rule::Effect(Effect {
                op: "gain_block".to_owned(),
                target: EffectTarget::Target(Target::Id(comparison_combat.player.clone())),
                amount: Quantity::literal("block", 8),
                source: None,
            })),
            None,
            None,
        );
        comparison_trigger.condition =
            Condition::Eq(conditional_quantity(), Quantity::literal("block", 8));
        comparison_combat
            .state
            .reactions
            .triggers
            .insert("conditional_eq".into(), comparison_trigger);
        let result =
            enumerate_turn_lines(&comparison_combat, &[], &TurnLineConfig::default(), &cache)
                .unwrap();
        assert!(!result.stats.truncated, "stats={:?}", result.stats);
        assert_eq!(
            player_hp_afterstates(&result, &comparison_combat),
            HashSet::from([6, 10])
        );
    }

    fn two_strike_combat(catalog: &BoardGameCatalog, cards: &[&str]) -> Combat {
        let (mut combat, _) = courier_combat_fixture(catalog, cards, 10, None);
        let enemy_id = combat.enemy_order[0].clone();
        let mut enemy = combat.state.actor(&enemy_id).unwrap().clone();
        enemy.hp = 30;
        enemy.max_hp = 30;
        combat.state.put_actor(&enemy_id, enemy).unwrap();
        combat.state.actor_mut(&combat.player).unwrap().energy = 1;
        combat
    }

    fn player_hp_afterstates(result: &TurnLineEnumeration, combat: &Combat) -> HashSet<i64> {
        result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .filter(|line| {
                line.actions
                    .iter()
                    .any(|a| matches!(a, CombatActionRef::Play(_)))
            })
            .map(|line| line.combat.state.actor(&combat.player).unwrap().hp)
            .collect()
    }

    fn copy_in_zone(player: &str, zone: &str) -> crate::ast::Condition {
        crate::ast::Condition::CardIn(
            Target::Id(player.to_owned()),
            crate::ast::CardRef::Copy("c2".to_owned()),
            zone.to_owned(),
        )
    }

    fn block_effect(player: &str, amount: i64) -> crate::ast::Rule {
        crate::ast::Rule::Effect(crate::ast::Effect {
            op: "gain_block".to_owned(),
            target: crate::ast::EffectTarget::Target(Target::Id(player.to_owned())),
            amount: crate::ast::Quantity::literal("block", amount),
            source: None,
        })
    }

    #[test]
    fn summon_roster_setup_copy_reference_keeps_both_strike_lines() {
        use crate::ast::{Program, Quantity, Rule, Summon};

        let catalog = bg_catalog().clone();
        let mut combat = two_strike_combat(&catalog, &["BGStrike_R", "BGStrike_R"]);
        let condition = copy_in_zone(&combat.player, "hand");
        let pattern = crate::catalog::EnemyPattern {
            setup: Box::new(Rule::Program(Program::Conditional {
                condition,
                yes: Box::new(block_effect(&combat.player, 1)),
                no: Box::new(block_effect(&combat.player, 8)),
            })),
            ..bg_catalog().monsters["BGGremlinFat"].pattern.clone()
        };
        let mut definition = bg_catalog().monsters["BGGremlinFat"].clone();
        definition.pattern = pattern;
        let summon = Rule::Summon(Summon {
            owner: Target::Id(combat.enemy_order[0].clone()),
            roster: vec![definition],
            count: Quantity::literal("count", 1),
            limit: None,
            group: None,
            pool: None,
            placement: "right".to_owned(),
            hidden_roster: false,
            inherit_boss: false,
            on_arrival: None,
        });
        combat.state.reactions.triggers.insert(
            "copy_summon".into(),
            crate::events::simple_trigger(
                EventType::CardPlayed,
                RuntimeRule::Ast(summon),
                None,
                None,
            ),
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(player_hp_afterstates(&result, &combat).is_superset(&HashSet::from([7, 10])));
    }

    #[test]
    fn held_potion_copy_reference_keeps_both_strike_lines() {
        use crate::ast::{Effect, EffectTarget, Quantity, QuantityExpr, Rule};
        use crate::types::PotionInventory;

        let catalog = bg_catalog().clone();
        let mut combat = two_strike_combat(&catalog, &["BGStrike_R", "BGStrike_R"]);
        let condition = copy_in_zone(&combat.player, "hand");
        let amount = Quantity {
            struct_tag: Default::default(),
            unit: "block".to_owned(),
            expression: QuantityExpr::Conditional(
                Box::new(condition),
                Box::new(Quantity::literal("block", 0)),
                Box::new(Quantity::literal("block", 8)),
            ),
        };
        let mut potion = catalog.potions["BGBlock Potion"].clone();
        potion.body = Some(Box::new(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Id(combat.player.clone())),
            amount,
            source: None,
        })));
        combat.state.potions.insert(
            combat.player.clone(),
            PotionInventory {
                limit: 3,
                items: vec![potion],
            },
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(player_hp_afterstates(&result, &combat).is_superset(&HashSet::from([6, 10])));
    }

    #[test]
    fn fairy_lethal_revival_copy_reference_keeps_both_strike_lines() {
        use crate::ast::{Quantity, QuantityExpr};
        use crate::types::PotionInventory;

        let catalog = bg_catalog().clone();
        let mut combat = two_strike_combat(&catalog, &["BGStrike_R", "BGStrike_R"]);
        combat.state.actor_mut(&combat.player).unwrap().hp = 1;
        combat.state.potions.clear();

        let fairy = crate::catalog::Potion {
            struct_tag: Default::default(),
            key: "test_fairy".to_owned(),
            body: None,
            lethal_revival: Some(Quantity {
                struct_tag: Default::default(),
                unit: "hp".to_owned(),
                expression: QuantityExpr::Conditional(
                    Box::new(copy_in_zone(&combat.player, "exhaust")),
                    Box::new(Quantity::literal("hp", 8)),
                    Box::new(Quantity::literal("hp", 1)),
                ),
            }),
            die_control: None,
            price: None,
            outside_combat: false,
        };
        combat.state.potions.insert(
            combat.player.clone(),
            PotionInventory {
                limit: 3,
                items: vec![fairy],
            },
        );
        combat
            .catalog
            .definitions
            .make_mut()
            .get_mut("BGStrike_R")
            .unwrap()
            .destination = "exhaust".to_owned();

        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(!result.stats.truncated, "stats={:?}", result.stats);
        assert_eq!(result.stats.beam_pruned, 0, "stats={:?}", result.stats);
        assert_eq!(
            player_hp_afterstates(&result, &combat),
            HashSet::from([1, 8])
        );
    }

    #[test]
    fn held_defend_cost_copy_reference_keeps_both_strike_lines() {
        use crate::ast::{CardCostSpec, Quantity, QuantityExpr};

        let catalog = bg_catalog().clone();
        let mut combat = two_strike_combat(&catalog, &["BGStrike_R", "BGStrike_R", "BGDefend_R"]);
        combat.state.potions.clear();
        let cost = Quantity {
            struct_tag: Default::default(),
            unit: "energy".to_owned(),
            expression: QuantityExpr::Conditional(
                Box::new(copy_in_zone(&combat.player, "hand")),
                Box::new(Quantity::literal("energy", 2)),
                Box::new(Quantity::literal("energy", 0)),
            ),
        };
        let defend = combat
            .catalog
            .definitions
            .make_mut()
            .get_mut("BGDefend_R")
            .unwrap();
        defend.cost = CardCostSpec::Fixed(cost);
        defend.body = Box::new(crate::ast::Rule::Effect(crate::ast::Effect {
            op: "gain_block".to_owned(),
            target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
            amount: Quantity::literal("block", 1),
            source: None,
        }));
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(
            player_hp_afterstates(&result, &combat),
            HashSet::from([9, 10])
        );
    }

    #[test]
    fn enemy_rule_copy_reference_keeps_both_strike_lines() {
        use crate::ast::{Effect, EffectTarget, Quantity, QuantityExpr, Rule};

        let catalog = bg_catalog().clone();
        let mut combat = two_strike_combat(&catalog, &["BGStrike_R", "BGStrike_R"]);
        combat.state.potions.clear();
        combat
            .catalog
            .definitions
            .make_mut()
            .get_mut("BGStrike_R")
            .unwrap()
            .destination = "exhaust".to_owned();
        let enemy_id = combat.enemy_order[0].clone();
        let condition = copy_in_zone(&combat.player, "exhaust");
        let amount = Quantity {
            struct_tag: Default::default(),
            unit: "damage".to_owned(),
            expression: QuantityExpr::Conditional(
                Box::new(condition),
                Box::new(Quantity::literal("damage", 8)),
                Box::new(Quantity::literal("damage", 1)),
            ),
        };
        let track = combat.enemy_tracks[&enemy_id].clone();
        let selection = track.selection.unwrap();
        let mut pattern = combat.enemy_rules[&enemy_id].clone();
        let move_def = match selection.kind {
            crate::types::EnemySelectionKind::Script => &mut pattern.script[selection.index],
            crate::types::EnemySelectionKind::Die => &mut pattern.die_moves[selection.index],
        };
        move_def.body = Box::new(Rule::Effect(Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id(combat.player.clone())),
            amount,
            source: Some(Target::Id(enemy_id.clone())),
        }));
        combat
            .enemy_rules
            .make_mut()
            .insert(enemy_id.clone(), pattern);
        crate::enemies::EnemyIntentOps::sync(&mut combat).unwrap();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(
            player_hp_afterstates(&result, &combat),
            HashSet::from([2, 9])
        );
    }

    fn attack_afterstates(result: &TurnLineEnumeration, combat: &Combat) -> HashSet<(i64, i64)> {
        result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .filter(|line| {
                line.actions
                    .iter()
                    .any(|a| matches!(a, CombatActionRef::Play(_)))
            })
            .map(|line| {
                let enemy = line.combat.state.actor(&combat.enemy_order[0]).unwrap();
                (
                    enemy.hp,
                    line.combat.state.actor(&combat.player).unwrap().block,
                )
            })
            .collect()
    }

    #[test]
    fn chance_prefix_does_not_suppress_immediate_cleanup_baseline() {
        let catalog = bg_catalog().clone();
        let (_, mut combat) =
            simple_combat(&["BGPommel Strike", "BGDefend_R", "BGStrike_R", "BGLeap"]);
        let zones = combat.state.zones.get_mut("p").unwrap();
        zones.hand = vec!["BGPommel Strike".into(), "BGDefend_R".into()];
        zones.draw = vec!["BGStrike_R".into(), "BGLeap".into()];
        zones.known_top.clear();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let capped = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_depth: 8,
                beam_width: 64,
                max_transitions: 5,
                max_lines: 64,
            },
            &cache,
        )
        .unwrap();
        assert!(capped
            .lines
            .iter()
            .any(|line| matches!(line.boundary, TurnLineBoundary::Chance(_))));
        assert!(capped
            .lines
            .iter()
            .any(|line| line.boundary == TurnLineBoundary::TurnComplete));

        let complete = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_depth: 8,
                beam_width: 64,
                max_transitions: 10,
                max_lines: 64,
            },
            &cache,
        )
        .unwrap();
        assert_eq!(complete.lines.len(), 5, "stats={:?}", complete.stats);
        assert!(!complete.stats.truncated, "stats={:?}", complete.stats);
    }

    #[test]
    fn initial_cleanup_baseline_reaction_finishes_before_active_siblings() {
        let catalog = bg_catalog().clone();
        let mut combat = catalog_play_combat(&["BGStrike_R"], &[], &[("e", 20, 0)]);
        combat.state.reactions.triggers.insert(
            "end_block".into(),
            crate::events::simple_trigger(
                EventType::EnemyTurnEnd,
                crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                    op: "gain_block".to_owned(),
                    target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                    amount: crate::ast::Quantity::literal("block", 1),
                    source: None,
                })),
                None,
                None,
            ),
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let at_four = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_transitions: 4,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert!(
            at_four
                .lines
                .iter()
                .any(|line| line.boundary == TurnLineBoundary::TurnComplete),
            "stats={:?}",
            at_four.stats
        );
        let at_six = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_transitions: 6,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert_eq!(
            at_six
                .lines
                .iter()
                .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
                .count(),
            2,
            "stats={:?}",
            at_six.stats
        );
        assert!(!at_six.stats.truncated, "stats={:?}", at_six.stats);

        let mut six_card = catalog_play_combat(
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGCleave",
                "BGTwin Strike",
                "BGBody Slam",
            ],
            &[],
            &[("e", 20, 0)],
        );
        six_card.state.reactions.triggers = combat.state.reactions.triggers.clone();
        let at_forty = enumerate_turn_lines(
            &six_card,
            &[],
            &TurnLineConfig {
                max_transitions: 40,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert!(
            at_forty
                .lines
                .iter()
                .any(|line| line.boundary == TurnLineBoundary::TurnComplete),
            "stats={:?}",
            at_forty.stats
        );

        let mut lethal = catalog_play_combat(
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGCleave",
                "BGTwin Strike",
                "BGBody Slam",
            ],
            &[],
            &[("e", 4, 0)],
        );
        lethal.state.reactions.triggers = combat.state.reactions.triggers.clone();
        let lethal_result = enumerate_turn_lines(
            &lethal,
            &[],
            &TurnLineConfig {
                max_transitions: 120,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert!(
            lethal_result
                .lines
                .iter()
                .any(|line| line.boundary == TurnLineBoundary::Terminal(Outcome::Won)),
            "stats={:?}",
            lethal_result.stats
        );
    }

    #[test]
    fn beam_one_prunes_nested_enemy_turn_reaction_choice() {
        let catalog = bg_catalog().clone();
        let (mut combat, _) = courier_combat_fixture(
            &catalog,
            &["BGStrike_R", "BGDefend_R", "BGStrike_R"],
            10,
            None,
        );
        let effect = |amount| {
            crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", amount),
                source: None,
            })
        };
        let nested = || {
            crate::ast::Rule::ChooseOption(crate::ast::ChooseOption {
                owner: Target::Id(combat.player.clone()),
                options: vec![effect(1), effect(2), effect(3)],
            })
        };
        let reaction = crate::ast::Rule::ChooseOption(crate::ast::ChooseOption {
            owner: Target::Id(combat.player.clone()),
            options: vec![nested(), nested(), nested()],
        });
        combat.state.reactions.triggers.insert(
            "nested_choice".into(),
            crate::events::simple_trigger(
                EventType::EnemyTurnEnd,
                crate::ast::RuntimeRule::Ast(reaction),
                None,
                None,
            ),
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                beam_width: 1,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert!(result.stats.beam_pruned > 0, "stats={:?}", result.stats);
        assert!(result.stats.truncated, "stats={:?}", result.stats);
    }

    #[test]
    fn six_card_turn_has_complete_line_at_transition_cap_120() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGCleave",
                "BGTwin Strike",
                "BGBody Slam",
            ],
            &[],
            &[("e", 20, 0)],
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_depth: 8,
                beam_width: 128,
                max_transitions: 120,
                max_lines: 128,
            },
            &cache,
        )
        .unwrap();
        assert!(!result.lines.is_empty(), "stats={:?}", result.stats);
        assert!(
            result
                .lines
                .iter()
                .any(|line| line.boundary == TurnLineBoundary::TurnComplete),
            "stats={:?}",
            result.stats
        );
    }

    #[test]
    fn discard_cleanup_reactions_use_transition_caps_without_exact_fit_truncation() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R", "BGDefend_R", "BGBash"]);
        combat.state.actor_mut(&combat.player).unwrap().energy = 0;
        let trigger = crate::events::simple_trigger(
            EventType::EnemyTurnEnd,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", 1),
                source: None,
            })),
            None,
            None,
        );
        combat
            .state
            .reactions
            .triggers
            .insert("end_block".into(), trigger);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let small = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_transitions: 5,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert_eq!(
            small
                .lines
                .iter()
                .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
                .count(),
            1,
            "stats={:?}",
            small.stats
        );
        assert!(small.stats.truncated);
        let exact = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_transitions: 13,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert_eq!(
            exact
                .lines
                .iter()
                .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
                .count(),
            3,
            "stats={:?}",
            exact.stats
        );
        assert_eq!(exact.stats.transitions, 13);
        assert!(!exact.stats.truncated, "stats={:?}", exact.stats);

        let limited = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_lines: 1,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert_eq!(limited.lines.len(), 1);
        assert_eq!(
            limited.stats.transitions, 5,
            "must not preview a second discard top: {:?}",
            limited.stats
        );
        assert!(limited.stats.truncated);
    }

    #[test]
    fn sampled_turn_keeps_potion_order_across_draw_seam() {
        let catalog = load_board_game_catalog();
        let (mut combat, _) =
            courier_combat_fixture(&catalog, &["BGStrike_R", "BGDefend_R"], 10, None);
        let mut zones = combat.state.zones(&combat.player).unwrap().clone();
        zones.discard.extend(zones.hand.drain(..));
        combat
            .state
            .put_zones(&combat.player.clone(), zones)
            .unwrap();
        combat.state.potions.insert(
            combat.player.clone(),
            crate::types::PotionInventory::new(vec![catalog.potions["BGBlock Potion"].clone()], 3)
                .unwrap(),
        );
        combat.state.potion_deck = Some(crate::types::Shared::new(vec![catalog.potions
            ["BGSwift Potion"]
            .clone()]));
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let pool = vec![
            catalog.potions["BGBlock Potion"].clone(),
            catalog.potions["BGSwift Potion"].clone(),
        ];
        let sampled = replay_sampled_turn(
            &combat,
            &[CombatActionRef::UsePotion(0), CombatActionRef::EndTurn],
            Some(&pool),
            &mut crate::rng::Rng::new(7),
            &cache,
        )
        .unwrap();
        assert_eq!(sampled.phase(), CombatPhase::Draw);
        let next = sampled.advance_turn_start().unwrap();
        let potion_keys = next
            .combat
            .state
            .potion_deck
            .as_ref()
            .unwrap()
            .iter()
            .map(|p| p.key.as_str())
            .collect::<Vec<_>>();
        assert_eq!(potion_keys, ["BGSwift Potion", "BGBlock Potion"]);
        assert!(!next
            .enumerate_lines(&[], &TurnLineConfig::default(), &cache)
            .unwrap()
            .lines
            .is_empty());
    }

    #[test]
    fn identical_slice_copies_keep_concentrate_swift_discard_top_symmetric() {
        let catalog = load_board_game_catalog();
        let (mut combat, _) = courier_combat_fixture(
            &catalog,
            &[
                "BGSlice",
                "BGDeflect",
                "BGSlice",
                "BGConcentrate",
                "BGStrike_R",
                "BGDefend_R",
            ],
            10,
            None,
        );
        let mut zones = combat.state.zones(&combat.player).unwrap().clone();
        zones.hand = (1..=4).map(|ix| format!("c{ix}")).collect();
        zones.draw = vec!["c5".into(), "c6".into()];
        combat
            .state
            .put_zones(&combat.player.clone(), zones)
            .unwrap();
        combat.state.potions.insert(
            combat.player.clone(),
            crate::types::PotionInventory::new(vec![catalog.potions["BGSwift Potion"].clone()], 2)
                .unwrap(),
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let pairs = unique_action_pairs(&combat, &cache).unwrap();
        let mut tops = Vec::new();
        for slice_copy in ["c1", "c3"] {
            let slice = pairs.iter().find(|(reference, _)| matches!(reference, CombatActionRef::Play(play) if play.copy == slice_copy)).unwrap();
            let after_slice =
                position::step_turn_owned_with_cache(combat.clone(), &slice.0, combat.turn, &cache)
                    .unwrap();
            let branches =
                enumerate_turn_lines(&after_slice, &[], &TurnLineConfig::default(), &cache)
                    .unwrap();
            let line = branches
                .lines
                .iter()
                .find(|line| {
                    line.actions.iter().any(
                        |action| matches!(action, CombatActionRef::Play(play) if play.copy == "c4"),
                    ) && line.actions.contains(&CombatActionRef::UsePotion(0))
                })
                .unwrap_or_else(|| {
                    panic!(
                        "no matching path: {:?}",
                        branches
                            .lines
                            .iter()
                            .map(|line| (&line.actions, &line.boundary))
                            .collect::<Vec<_>>()
                    )
                });
            let top = line
                .combat
                .state
                .zones(&line.combat.player)
                .unwrap()
                .discard
                .last()
                .unwrap();
            tops.push(
                line.combat
                    .catalog
                    .card_in_state(&line.combat.state, top)
                    .unwrap()
                    .key
                    .clone(),
            );
        }
        assert_eq!(tops, ["BGSlice", "BGSlice"]);
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.lines.iter().any(|line| line
            .actions
            .iter()
            .any(|action| matches!(action, CombatActionRef::Play(play) if play.copy == "c1"))));
        assert!(result.lines.iter().any(|line| line
            .actions
            .iter()
            .any(|action| matches!(action, CombatActionRef::Play(play) if play.copy == "c3"))));
    }

    #[test]
    fn special_same_key_copy_sorts_after_ordinary_copies_and_keeps_its_line() {
        let catalog = load_board_game_catalog();
        let (mut combat, _) = courier_combat_fixture(
            &catalog,
            &[
                "BGSlice",
                "BGSlice",
                "BGSlice",
                "BGConcentrate",
                "BGStrike_R",
                "BGDefend_R",
            ],
            10,
            None,
        );
        let mut zones = combat.state.zones(&combat.player).unwrap().clone();
        zones.hand = (1..=4).map(|ix| format!("c{ix}")).collect();
        zones.draw = vec!["c5".into(), "c6".into()];
        combat
            .state
            .put_zones(&combat.player.clone(), zones)
            .unwrap();
        let mut trigger = crate::events::simple_trigger(
            EventType::CardMoved,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", 2),
                source: None,
            })),
            None,
            None,
        );
        trigger.card = Some(crate::ast::CardRef::Copy("c2".into()));
        combat
            .state
            .reactions
            .triggers
            .insert("c2_move".into(), trigger);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut unordered = combat.state.zones(&combat.player).unwrap().hand.clone();
        crate::card_play::CardMoveOps::sort_unordered_copies(
            &combat.state,
            Some(&combat.catalog),
            &combat.player,
            &mut unordered,
        )
        .unwrap();
        assert_eq!(unordered, ["c4", "c1", "c3", "c2"]);
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(
            result.lines.iter().any(|line| {
                line.boundary == TurnLineBoundary::TurnComplete
                    && line
                        .combat
                        .state
                        .zones(&line.combat.player)
                        .unwrap()
                        .discard
                        .last()
                        .is_some_and(|copy| copy == "c2")
            }),
            "stats={:?}",
            result.stats
        );
    }

    #[test]
    fn non_commutative_cards_retain_order() {
        let (catalog, combat) = simple_combat(&["BGBash", "BGStrike_R"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.lines.len() >= 4);
        let played = |line: &TurnPlayLine| {
            line.actions
                .iter()
                .filter_map(|action| match action {
                    CombatActionRef::Play(play) => Some(play.copy.clone()),
                    _ => None,
                })
                .collect::<Vec<_>>()
        };
        let bash_first = result
            .lines
            .iter()
            .find(|line| played(line) == ["BGBash".to_owned(), "BGStrike_R".to_owned()])
            .unwrap();
        let strike_first = result
            .lines
            .iter()
            .find(|line| played(line) == ["BGStrike_R".to_owned(), "BGBash".to_owned()])
            .unwrap();
        let enemy = &combat.enemy_order[0];
        assert!(
            bash_first.combat.state.actor(enemy).unwrap().hp
                < strike_first.combat.state.actor(enemy).unwrap().hp
        );
    }

    #[test]
    fn doppelganger_preserves_copy_order_outcomes() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R", "BGDefend_R", "BGDoppelganger"]);
        combat.state.actor_mut(&combat.player).unwrap().energy = 4;
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let played = |line: &TurnPlayLine| {
            line.actions
                .iter()
                .filter_map(|action| match action {
                    CombatActionRef::Play(play) => Some(play.copy.clone()),
                    _ => None,
                })
                .collect::<Vec<_>>()
        };
        let strike_before_doppel = result
            .lines
            .iter()
            .find(|line| played(line) == ["BGDefend_R", "BGStrike_R", "BGDoppelganger"])
            .unwrap();
        let doppel_before_strike = result
            .lines
            .iter()
            .find(|line| played(line) == ["BGDefend_R", "BGDoppelganger", "BGStrike_R"])
            .unwrap();
        let enemy = &combat.enemy_order[0];
        assert_ne!(
            strike_before_doppel.combat.state.actor(enemy).unwrap().hp,
            doppel_before_strike.combat.state.actor(enemy).unwrap().hp,
        );
    }

    #[test]
    fn discard_top_sensitive_lines_are_kept_distinct() {
        let catalog = load_board_game_catalog();
        let (mut combat, _) = courier_combat_fixture(&catalog, &["BGClaw", "BGStrike_R"], 10, None);
        combat.state.actor_mut(&combat.player).unwrap().energy = 0;
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let completes = result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .count();
        assert!(
            completes >= 2,
            "discard-top cost effect must preserve orderings"
        );
    }

    #[test]
    fn liquid_memories_preserves_public_discard_top_permutations() {
        let catalog = bg_catalog().clone();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut combat = catalog_play_combat(&["BGStrike_R", "BGDefend_R"], &[], &[("e", 20, 0)]);
        combat.state.potions.insert(
            combat.player.clone(),
            crate::types::PotionInventory::new(
                vec![catalog.potions["BGLiquidMemories"].clone()],
                3,
            )
            .unwrap(),
        );
        let with_potion =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let has_order = |wanted: [&str; 2]| {
            with_potion.lines.iter().any(|line| {
                line.boundary == TurnLineBoundary::TurnComplete
                    && line
                        .actions
                        .iter()
                        .filter_map(|action| match action {
                            CombatActionRef::Play(play) => Some(play.copy.as_str()),
                            _ => None,
                        })
                        .collect::<Vec<_>>()
                        == wanted
            })
        };
        assert!(has_order(["BGStrike_R", "BGDefend_R"]));
        assert!(has_order(["BGDefend_R", "BGStrike_R"]));
        let without_potion =
            catalog_play_combat(&["BGStrike_R", "BGDefend_R"], &[], &[("e", 20, 0)]);
        let without =
            enumerate_turn_lines(&without_potion, &[], &TurnLineConfig::default(), &cache).unwrap();
        let two_play_completes = without
            .lines
            .iter()
            .filter(|line| {
                line.boundary == TurnLineBoundary::TurnComplete
                    && line
                        .actions
                        .iter()
                        .filter(|action| matches!(action, CombatActionRef::Play(_)))
                        .count()
                        == 2
            })
            .count();
        assert_eq!(two_play_completes, 2);
    }

    #[test]
    fn boundary_and_budget_types_are_stable() {
        let (catalog, combat) = simple_combat(&["BGStrike_R"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut config = TurnLineConfig::default();
        config.max_transitions = 1;
        let result = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        assert!(result.stats.truncated);
        assert!(result.stats.transitions <= 1);
        assert!(
            TurnLineBoundary::Terminal(Outcome::Won) != TurnLineBoundary::Terminal(Outcome::Lost)
        );
    }

    #[test]
    fn depth_one_only_emits_end_turn_completion_and_card_moved_disables_batching() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R", "BGDefend_R"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let config = TurnLineConfig {
            max_depth: 1,
            ..TurnLineConfig::default()
        };
        let result = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        let completes: Vec<_> = result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .collect();
        assert!(completes.is_empty());
        assert!(result.stats.truncated);
        assert!(result.stats.transitions <= config.max_transitions);

        let trigger = crate::events::simple_trigger(
            EventType::CardMoved,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", 1),
                source: None,
            })),
            None,
            None,
        );
        combat
            .state
            .reactions
            .triggers
            .insert("move_block".into(), trigger);
        let after_end = combat
            .clone()
            .step(&crate::types::CombatAction::EndTurn)
            .unwrap()
            .0;
        assert!(!can_collapse_discard(&after_end, combat.turn));
    }

    #[test]
    fn bounded_end_turn_discard_work_does_not_starve_lethal_sibling() {
        let (catalog, mut combat) =
            simple_combat(&["BGStrike_R", "BGDefend_R", "BGBash", "BGCleave"]);
        let enemy = combat.enemy_order[0].clone();
        combat.state.actor_mut(&enemy).unwrap().hp = 1;
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_transitions: 2,
                ..TurnLineConfig::default()
            },
            &cache,
        )
        .unwrap();
        assert!(result.lines.iter().any(|line| {
            line.boundary == TurnLineBoundary::Terminal(Outcome::Won)
                && line
                    .actions
                    .iter()
                    .any(|action| matches!(action, CombatActionRef::Play(_)))
        }));
    }

    #[test]
    fn enumeration_is_deterministic_under_beam_pruning() {
        let catalog = load_board_game_catalog();
        let (combat, _) = courier_combat_fixture(
            &catalog,
            &["BGStrike_R", "BGDefend_R", "BGStrike_R"],
            10,
            None,
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let config = TurnLineConfig {
            beam_width: 1,
            ..TurnLineConfig::default()
        };
        let a = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        let b = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        assert_eq!(a.stats, b.stats);
        assert_eq!(
            a.lines.iter().map(|line| &line.actions).collect::<Vec<_>>(),
            b.lines.iter().map(|line| &line.actions).collect::<Vec<_>>()
        );
        assert!(a.stats.truncated);
        assert!(a.stats.beam_pruned > 0);
    }

    #[test]
    fn turn_config_rejects_zero_limits() {
        let (catalog, combat) = simple_combat(&["BGStrike_R"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let config = TurnLineConfig {
            max_depth: 0,
            ..TurnLineConfig::default()
        };
        assert!(enumerate_turn_lines(&combat, &[], &config, &cache).is_err());
    }

    #[test]
    fn turn_complete_afterstate_can_resume() {
        let (catalog, combat) = simple_combat(&["BGStrike_R"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let line = result
            .lines
            .iter()
            .find(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .unwrap();
        let resumed = line
            .sample_next_turn(None, &mut crate::rng::Rng::new(17))
            .unwrap();
        assert_eq!(resumed.turn(), combat.turn + 1);
        assert_eq!(resumed.phase(), CombatPhase::Play);
    }

    #[test]
    fn foresight_turn_complete_is_pre_draw_and_replays_full_observation() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(&["BGForesight"], &[], &[("e", 20, 0)]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let line = result
            .lines
            .iter()
            .find(|line| {
                line.boundary == TurnLineBoundary::TurnComplete
                    && line.combat.phase == CombatPhase::Draw
                    && !line.combat.state.reactions.pending.is_empty()
            })
            .expect("Foresight registers its turn-start reaction before the draw");
        assert_eq!(line.combat.turn, combat.turn + 1);
        assert_turn_line_replay(&combat, line, &cache);
    }

    #[test]
    fn scry_is_chance_until_top_cards_are_known() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(
            &["BGThirdEye"],
            &["BGDefend_R", "BGStrike_R"],
            &[("e", 20, 0)],
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let hidden =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(hidden.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "scry"
        )));

        let mut known = combat;
        let piles = known.state.zones.get_mut("p").unwrap();
        piles.known_top = piles.draw.iter().rev().cloned().collect();
        let visible =
            enumerate_turn_lines(&known, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(!visible.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "scry"
        )));
        let discard_sets: HashSet<Vec<String>> = visible
            .lines
            .iter()
            .filter_map(|line| {
                (line.boundary == TurnLineBoundary::TurnComplete)
                    .then(|| line.combat.state.zones("p").unwrap().discard.clone())
            })
            .collect();
        assert!(
            discard_sets.len() > 1,
            "known scry choices should remain distinct"
        );
    }

    #[test]
    fn pommel_draw_is_chance_until_top_card_is_known() {
        let catalog = bg_catalog().clone();
        let combat = catalog_play_combat(
            &["BGPommel Strike"],
            &["BGDefend_R", "BGStrike_R"],
            &[("e", 20, 0)],
        );
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let hidden =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(hidden.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "draw"
        )));

        let mut known = combat;
        let piles = known.state.zones.get_mut("p").unwrap();
        piles.known_top = vec![piles.draw.last().unwrap().clone()];
        let visible =
            enumerate_turn_lines(&known, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(!visible.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "draw"
        )));
        assert!(visible
            .lines
            .iter()
            .any(|line| line.boundary == TurnLineBoundary::TurnComplete));
    }

    #[test]
    fn hidden_state_changes_do_not_change_public_lines() {
        let catalog = bg_catalog().clone();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut combat = catalog_play_combat(
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGClaw",
                "BGZap",
                "BGPommel Strike",
                "BGLeap",
                "BGAnger",
            ],
            &[],
            &[("e", 20, 0)],
        );
        let piles = combat.state.zones.get_mut("p").unwrap();
        piles.hand = vec!["BGStrike_R".into(), "BGDefend_R".into()];
        piles.draw = vec!["BGBash".into(), "BGClaw".into(), "BGZap".into()];
        piles.discard = vec!["BGPommel Strike".into(), "BGLeap".into(), "BGAnger".into()];
        combat.state.potion_deck = Some(crate::types::Shared::new(vec![
            catalog.potions["BGLiquidMemories"].clone(),
            catalog.potions["BGSwift Potion"].clone(),
            catalog.potions["BGGamblersBrew"].clone(),
        ]));
        let mut hidden_variant = combat.clone();
        let piles = hidden_variant.state.zones.get_mut("p").unwrap();
        piles.draw.reverse();
        piles.discard.swap(0, 1);
        let mut potions = (**hidden_variant.state.potion_deck.as_ref().unwrap()).clone();
        potions.swap(0, 2);
        hidden_variant.state.potion_deck = Some(crate::types::Shared::new(potions));
        hidden_variant.state.rng = crate::rng::Rng::new(987654);
        let left_piles = combat.state.zones("p").unwrap();
        let right_piles = hidden_variant.state.zones("p").unwrap();
        assert!(left_piles.draw.len() >= 3 && left_piles.discard.len() >= 3);
        assert_eq!(left_piles.discard.last(), right_piles.discard.last());
        assert_eq!(combat.state.potion_deck.as_ref().unwrap().len(), 3);
        let a = enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let b =
            enumerate_turn_lines(&hidden_variant, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(a, b);
        for (left, right) in a.lines.iter().zip(&b.lines) {
            assert_eq!(
                left.observe(&cache).unwrap(),
                right.observe(&cache).unwrap()
            );
            assert_eq!(left.outcome().unwrap(), right.outcome().unwrap());
        }
    }

    #[test]
    fn liquid_memories_and_swift_potion_keep_concealed_discard_order_hidden() {
        let catalog = bg_catalog().clone();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut combat = catalog_play_combat(
            &[
                "BGBash",
                "BGClaw",
                "BGZap",
                "BGPommel Strike",
                "BGLeap",
                "BGDefend_R",
                "BGAnger",
                "BGStrike_R",
            ],
            &[],
            &[("e", 20, 0)],
        );
        let piles = combat.state.zones.get_mut("p").unwrap();
        piles.hand = vec!["BGBash".into(), "BGClaw".into()];
        piles.draw = vec!["BGZap".into(), "BGPommel Strike".into(), "BGLeap".into()];
        piles.discard = vec!["BGDefend_R".into(), "BGAnger".into(), "BGStrike_R".into()];
        combat.state.potions.insert(
            combat.player.clone(),
            crate::types::PotionInventory::new(
                vec![
                    catalog.potions["BGLiquidMemories"].clone(),
                    catalog.potions["BGSwift Potion"].clone(),
                ],
                3,
            )
            .unwrap(),
        );
        let mut other = combat.clone();
        other.state.zones.get_mut("p").unwrap().discard.swap(0, 1);
        let key = |state: &Combat| {
            let legal =
                combat_action_refs_with_legal(state, &state.legal_actions().unwrap(), &cache)
                    .unwrap();
            combat_obs_key_with_actions(state, legal, &cache, &mut TriggerMemo::new()).unwrap()
        };
        assert_eq!(key(&combat), key(&other));
        let a = enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let b = enumerate_turn_lines(&other, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(a, b);
        for (left, right) in a.lines.iter().zip(&b.lines) {
            assert_eq!(
                left.observe(&cache).unwrap(),
                right.observe(&cache).unwrap()
            );
        }
        assert!(a.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect)
                if effect.op == "move_card"
                    && effect.unknown_source
                    && line.actions.iter().any(|action| matches!(action, CombatActionRef::UsePotion(0)))
                    && line.actions.iter().any(|action| matches!(action, CombatActionRef::ChooseCards(cards) if cards == &["BGStrike_R".to_owned()]))
        )));
    }

    #[test]
    fn all_for_one_does_not_leak_concealed_discard_permutations() {
        let catalog = bg_catalog().clone();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut combat = catalog_play_combat(
            &[
                "BGAllForOne",
                "BGClaw",
                "BGSteamBarrier",
                "BGZap",
                "BGDefend_B",
            ],
            &[],
            &[("e", 20, 0)],
        );
        let piles = combat.state.zones.get_mut("p").unwrap();
        piles.hand = vec!["BGAllForOne".into()];
        piles.discard = vec![
            "BGClaw".into(),
            "BGSteamBarrier".into(),
            "BGZap".into(),
            "BGDefend_B".into(),
        ];
        let mut other = combat.clone();
        other.state.zones.get_mut("p").unwrap().discard.swap(0, 1);
        let a = enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let b = enumerate_turn_lines(&other, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert_eq!(a, b);
        for (left, right) in a.lines.iter().zip(&b.lines) {
            assert_eq!(
                left.observe(&cache).unwrap(),
                right.observe(&cache).unwrap()
            );
        }
    }

    #[test]
    fn choose_option_draw_chance_branches_keep_their_action_identity() {
        let catalog = bg_catalog().clone();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let mut combat = catalog_play_combat(
            &["BGStrike_R"],
            &["BGDefend_R", "BGBash", "BGClaw"],
            &[("e", 20, 0)],
        );
        let effect = |op: &str, unit: &str, amount| {
            crate::ast::Rule::Effect(crate::ast::Effect {
                op: op.to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id("p".to_owned())),
                amount: crate::ast::Quantity::literal(unit, amount),
                source: None,
            })
        };
        let option = |reward: crate::ast::Rule| {
            crate::ast::Rule::Program(crate::ast::Program::Sequence(vec![
                effect("draw", "count", 1),
                reward,
            ]))
        };
        combat.state.pending_choice = Some(crate::types::PendingChoice {
            spec: RuntimeRule::Ast(crate::ast::Rule::ChooseOption(crate::ast::ChooseOption {
                owner: Target::Id("p".to_owned()),
                options: vec![
                    option(effect("gain_block", "block", 1)),
                    option(effect("gain_energy", "energy", 1)),
                ],
            })),
            minimum: 1,
            maximum: 1,
            candidates: vec![
                crate::types::ChoiceCandidate::Index(0),
                crate::types::ChoiceCandidate::Index(1),
            ],
            continuation: Vec::new(),
            completion: None,
            catalog: None,
            ethereal: false,
        });
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        for choice in [0, 1] {
            let line = result
                .lines
                .iter()
                .find(|line| {
                    line.actions
                        .contains(&CombatActionRef::ChooseOption(choice))
                        && matches!(line.boundary, TurnLineBoundary::Chance(_))
                })
                .expect("missing unresolved choice");
            let observation = line.observe(&cache).unwrap();
            assert_eq!(observation["legal_actions"]["items"], serde_json::json!([]));
            assert_eq!(observation["activation_sources"], serde_json::json!({}));
        }
    }

    #[test]
    fn fourteen_card_choice_is_bounded_by_transition_budget() {
        let (catalog, mut combat) = simple_combat(&[
            "BGStrike_R",
            "BGDefend_R",
            "BGBash",
            "BGAnger",
            "BGClaw",
            "BGZap",
            "BGLeap",
            "BGSlice",
            "BGDeflect",
            "BGBackflip",
            "BGPommel Strike",
            "BGNeutralize",
            "BGBlood for Blood",
            "BGSteamBarrier",
        ]);
        let mut candidates = combat.state.zones(&combat.player).unwrap().hand.clone();
        candidates.sort();
        combat.state.pending_choice = Some(crate::types::PendingChoice {
            spec: RuntimeRule::Ast(crate::ast::Rule::ChooseCards(crate::ast::ChooseCards {
                owner: Target::Id(combat.player.clone()),
                zone: "hand".to_owned(),
                filter: crate::ast::CardFilter::All(Vec::new()),
                condition: crate::ast::Condition::always(),
                minimum: crate::ast::Quantity::literal("count", 0),
                maximum: crate::ast::Quantity::literal("count", 14),
                order_by: "source".to_owned(),
                timing: "sequential".to_owned(),
                body: Box::new(crate::ast::Rule::empty_sequence()),
                after_selection: None,
            })),
            minimum: 0,
            maximum: 14,
            candidates: candidates
                .into_iter()
                .map(crate::types::ChoiceCandidate::Id)
                .collect(),
            continuation: Vec::new(),
            completion: None,
            catalog: None,
            ethereal: false,
        });
        let (actions, truncated) = crate::choices::Choices::available_bounded(&combat.state, 2);
        assert_eq!(actions.len(), 2);
        assert!(truncated);
        assert!(actions
            .iter()
            .all(|action| crate::choices::Choices::is_legal(&combat.state, action)));
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result = enumerate_turn_lines(
            &combat,
            &[],
            &TurnLineConfig {
                max_depth: 1,
                beam_width: 1,
                max_transitions: 1,
                max_lines: 1,
            },
            &cache,
        )
        .unwrap();
        assert!(result.stats.truncated);
        assert!(result.stats.transitions <= 1);
    }

    #[test]
    fn seeded_character_combat_lines_replay_for_all_characters() {
        let catalog = std::sync::Arc::new(bg_catalog().clone());
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        for character in [
            Character::Ironclad,
            Character::Silent,
            Character::Defect,
            Character::Watcher,
        ] {
            let mut run = Run::board_game_seeded(
                catalog.clone(),
                character,
                BoardGameOptions {
                    seed: 73,
                    neow: Some(false),
                    ..Default::default()
                },
            )
            .unwrap();
            for _ in 0..16 {
                if run.phase == RunPhase::Combat {
                    break;
                }
                let actions = run.legal_actions().unwrap();
                let action = actions
                    .iter()
                    .find(|action| matches!(action, RunAction::EnterRoom(_)))
                    .unwrap_or(&actions[0]);
                run = run.step(action).unwrap();
            }
            let combat = run.combat.expect("seeded run reaches combat");
            let result =
                enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
            let potion_pool = crate::campaign_self_play::default_potion_pool(&catalog).unwrap();
            assert!(!result.lines.is_empty(), "{character:?}");
            let mut keys = HashSet::new();
            for line in &result.lines {
                assert!(keys.insert((line.obs_key.clone(), line.boundary.clone())));
                match line.boundary {
                    TurnLineBoundary::TurnComplete => {
                        assert!(line.combat.validate().is_ok());
                        assert_eq!(line.combat.phase, CombatPhase::Draw);
                        assert_eq!(line.combat.turn, combat.turn + 1);
                        assert_turn_line_replay(&combat, line, &cache);
                        let replayed = line
                            .actions
                            .iter()
                            .try_fold(combat.clone(), |state, action| {
                                position::step_turn_owned_with_cache(
                                    state,
                                    action,
                                    combat.turn,
                                    &cache,
                                )
                            })
                            .unwrap();
                        assert!(replayed.validate().is_ok());
                        assert_eq!(replayed.turn, line.combat.turn);
                    }
                    TurnLineBoundary::Chance(_) => {
                        let belief = crate::belief::prepare(&combat, Some(&potion_pool)).unwrap();
                        let sampled = crate::belief::sample_prepared(
                            &combat,
                            &belief,
                            &mut crate::rng::Rng::new(91),
                        )
                        .unwrap();
                        let replayed = line
                            .actions
                            .iter()
                            .try_fold(sampled, |state, action| {
                                position::step_owned_with_cache(state, action, &cache)
                            })
                            .unwrap();
                        assert_eq!(replayed.turn, combat.turn);
                    }
                    _ => {}
                }
            }
            let potion_pool = crate::campaign_self_play::default_potion_pool(&catalog).unwrap();
            if let Some(line) = result
                .lines
                .iter()
                .find(|line| line.boundary == TurnLineBoundary::TurnComplete)
            {
                let belief = crate::belief::prepare(&line.combat, Some(&potion_pool)).unwrap();
                let sampled = crate::belief::sample_prepared(
                    &line.combat,
                    &belief,
                    &mut crate::rng::Rng::new(101),
                )
                .unwrap()
                .advance_turn_start()
                .unwrap();
                let next = enumerate_turn_lines(&sampled, &[], &TurnLineConfig::default(), &cache)
                    .unwrap();
                assert!(next.lines.iter().any(|next_line| {
                    next_line.boundary == TurnLineBoundary::TurnComplete
                        && next_line.combat.turn == line.combat.turn + 1
                }));
            }
            if let Some(line) = result.lines.iter().find(|line| {
                matches!(line.boundary, TurnLineBoundary::Chance(_))
                    && line
                        .actions
                        .iter()
                        .any(|action| matches!(action, CombatActionRef::Play(_)))
            }) {
                let belief = crate::belief::prepare(&combat, Some(&potion_pool)).unwrap();
                let sampled = crate::belief::sample_prepared(
                    &combat,
                    &belief,
                    &mut crate::rng::Rng::new(103),
                )
                .unwrap();
                let resumed = line
                    .actions
                    .iter()
                    .try_fold(sampled, |state, action| {
                        position::step_owned_with_cache(state, action, &cache)
                    })
                    .unwrap();
                let continuation =
                    enumerate_turn_lines(&resumed, &[], &TurnLineConfig::default(), &cache)
                        .unwrap();
                assert!(continuation.lines.iter().any(|next_line| {
                    next_line.boundary == TurnLineBoundary::TurnComplete
                        && next_line.combat.turn == combat.turn + 1
                }));
            }
        }
    }

    #[test]
    fn die_modify_adjust_commits_and_reroll_is_chance() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R"]);
        combat.phase = CombatPhase::DieModify;
        combat.state.die.initial = Some(3);
        combat.state.die.face = Some(3);
        combat.state.die.locked = false;
        combat.state.die.pending = None;
        for (id, mode, delta) in [("adjust", "adjust", 1), ("reroll", "reroll", 0)] {
            combat.state.die_controls.insert(
                id.to_owned(),
                crate::ast::DieControl {
                    struct_tag: Default::default(),
                    mode: mode.to_owned(),
                    delta,
                    max_uses: 1,
                    condition: crate::ast::Condition::always(),
                },
            );
        }
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "roll_die" || effect.op == "reroll_enemy_die"
        )));
        let adjusted = result
            .lines
            .iter()
            .find(|line| {
                line.boundary == TurnLineBoundary::TurnComplete
                    && line
                        .actions
                        .iter()
                        .any(|action| matches!(action, CombatActionRef::DieControl { slot: 1, .. }))
            })
            .expect("adjusted line commits into turn completion");
        let replayed = adjusted
            .actions
            .iter()
            .try_fold(combat, |state, action| {
                position::step_owned_with_cache(state, action, &cache)
            })
            .unwrap();
        assert_eq!(replayed.turn, adjusted.combat.turn);
        assert_eq!(
            replayed.state.die_control_uses,
            adjusted.combat.state.die_control_uses
        );
        assert_eq!(
            adjusted.combat.clone().advance_turn_start().unwrap(),
            replayed
        );
    }

    #[test]
    fn scarce_aoe_poison_emits_allocation_chance() {
        let catalog = bg_catalog().clone();
        let mut combat =
            catalog_play_combat(&["BGCripplingCloud"], &[], &[("e1", 20, 0), ("e2", 20, 0)]);
        combat.state.poison.insert("e1".to_owned(), 29);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "apply_poison" && effect.allocation.is_some()
        )));
    }

    #[test]
    fn discard_collapse_keeps_each_public_discard_top() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R", "BGDefend_R", "BGBash"]);
        combat.state.actor_mut(&combat.player).unwrap().energy = 0;
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let lines: Vec<_> = result
            .lines
            .iter()
            .filter(|line| line.boundary == TurnLineBoundary::TurnComplete)
            .collect();
        assert_eq!(lines.len(), 3);
        let tops: HashSet<_> = lines
            .iter()
            .map(|line| {
                line.combat
                    .state
                    .zones(&line.combat.player)
                    .unwrap()
                    .discard
                    .last()
                    .unwrap()
                    .clone()
            })
            .collect();
        assert_eq!(tops.len(), 3);
        for line in &lines {
            assert_eq!(
                line.actions
                    .iter()
                    .filter(|a| matches!(a, CombatActionRef::Discard(_)))
                    .count(),
                3
            );
        }
        let replayed = lines[0]
            .actions
            .iter()
            .try_fold(combat, |state, action| {
                position::step_owned_with_cache(state, action, &cache)
            })
            .unwrap();
        assert_eq!(replayed.turn, lines[0].combat.turn);
    }

    #[test]
    fn discard_trigger_bypasses_collapse_and_resolves_reactions() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R", "BGDefend_R"]);
        combat.state.actor_mut(&combat.player).unwrap().energy = 0;
        let trigger = crate::events::simple_trigger(
            EventType::CardDiscarded,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Effect(crate::ast::Effect {
                op: "gain_block".to_owned(),
                target: crate::ast::EffectTarget::Target(Target::Id(combat.player.clone())),
                amount: crate::ast::Quantity::literal("block", 1),
                source: None,
            })),
            None,
            None,
        );
        combat
            .state
            .reactions
            .triggers
            .insert("discard_block".to_owned(), trigger);
        let root_turn = combat.turn;
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let end = combat
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|action| matches!(action, crate::types::CombatAction::EndTurn))
            .unwrap();
        let after_end = combat.clone().step(&end).unwrap().0;
        assert!(!can_collapse_discard(&after_end, root_turn));
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result.lines.iter().any(|line| {
            line.boundary == TurnLineBoundary::TurnComplete
                && line
                    .actions
                    .iter()
                    .any(|action| matches!(action, CombatActionRef::Reaction(_)))
                && line.combat.state.actor(&line.combat.player).unwrap().hp
                    == combat.state.actor(&combat.player).unwrap().hp
                && line
                    .combat
                    .state
                    .turn_stats
                    .get(&line.combat.player)
                    .unwrap()
                    .leftover_block
                    == 1
        }));
    }

    #[test]
    fn random_enemy_summon_emits_chance_boundary() {
        let (catalog, mut combat) = simple_combat(&[]);
        let bg = bg_catalog();
        let roster = vec![
            bg.monsters["BGGremlinFat"].clone(),
            bg.monsters["BGGremlinSneaky"].clone(),
        ];
        let summon = crate::ast::Rule::Summon(crate::ast::Summon {
            owner: Target::Binding("self".to_owned()),
            roster,
            count: crate::ast::Quantity::literal("count", 1),
            limit: None,
            group: None,
            pool: Some("summon_test_pool".to_owned()),
            placement: "right".to_owned(),
            hidden_roster: true,
            inherit_boss: false,
            on_arrival: None,
        });
        let mut pattern = combat.enemy_rules["e"].clone();
        pattern.script[0].body = Box::new(summon);
        combat.enemy_rules.insert("e".to_owned(), pattern);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        let line = result
            .lines
            .iter()
            .find(|line| {
                matches!(
                    &line.boundary,
                    TurnLineBoundary::Chance(effect) if effect.op == "summon_enemy"
                )
            })
            .unwrap();
        let replayed = replay_sampled_turn(
            &combat,
            &line.actions,
            None,
            &mut crate::rng::Rng::new(7),
            &cache,
        )
        .unwrap();
        assert_eq!(replayed.phase(), CombatPhase::Draw);
        assert_eq!(replayed.turn(), combat.turn + 1);
        assert!(replayed.combat.state.die.face.is_none());
        let advanced = replayed.advance_turn_start().unwrap();
        assert_eq!(advanced.phase(), CombatPhase::Play);
        assert_eq!(advanced.turn(), combat.turn + 1);
        let next = advanced
            .enumerate_lines(&[], &TurnLineConfig::default(), &cache)
            .unwrap();
        assert!(!next.lines.is_empty());
    }

    #[test]
    fn tight_budget_stress_is_bounded_deterministic_and_damage_ranked() {
        let catalog = load_board_game_catalog();
        let (mut combat, _) = courier_combat_fixture(
            &catalog,
            &[
                "BGStrike_R",
                "BGDefend_R",
                "BGBash",
                "BGCleave",
                "BGShrug It Off",
            ],
            10,
            None,
        );
        combat.state.actor_mut(&combat.player).unwrap().energy = 6;
        combat.state.actor_mut(&combat.enemy_order[0]).unwrap().hp = 2;
        combat
            .state
            .actor_mut(&combat.enemy_order[0])
            .unwrap()
            .max_hp = 2;
        combat.state.actors.insert(
            "e2".to_owned(),
            crate::types::Actor::new(crate::types::ActorRole::Enemy, 20, 20).unwrap(),
        );
        combat.enemy_order.push("e2".to_owned());
        combat.state.enemy_layout.rows.insert("e2".to_owned(), 1);
        let original_enemy = combat.enemy_order[0].clone();
        let enemy_rule = combat.enemy_rules[&original_enemy].clone();
        let enemy_track = combat.enemy_tracks[&original_enemy].clone();
        combat.enemy_rules.insert("e2".to_owned(), enemy_rule);
        combat.enemy_tracks.insert("e2".to_owned(), enemy_track);
        crate::enemies::EnemyIntentOps::sync(&mut combat).unwrap();
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let config = TurnLineConfig {
            max_depth: 10,
            beam_width: 2,
            max_transitions: 32,
            max_lines: 8,
        };
        let a = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        let b = enumerate_turn_lines(&combat, &[], &config, &cache).unwrap();
        assert!(a.stats.transitions <= config.max_transitions);
        assert!(a.lines.len() <= config.max_lines);
        assert!(a.stats.beam_pruned > 0 && a.stats.truncated);
        assert_eq!(a.stats, b.stats);
        assert_eq!(
            a.lines.iter().map(|line| &line.actions).collect::<Vec<_>>(),
            b.lines.iter().map(|line| &line.actions).collect::<Vec<_>>()
        );
        assert!(a.lines.iter().any(|line| line
            .combat
            .state
            .actor(&combat.enemy_order[0])
            .is_ok_and(|enemy| enemy.hp <= 0)));
    }

    #[test]
    fn terminal_win_and_loss_boundaries_are_emitted() {
        let catalog = load_board_game_catalog();
        let (win, _) = courier_combat_fixture(&catalog, &["BGStrike_R"], 10, Some(1));
        let (loss, _) = courier_combat_fixture(&catalog, &["BGStrike_R"], 1, None);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let win_result =
            enumerate_turn_lines(&win, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(win_result
            .lines
            .iter()
            .any(|line| line.boundary == TurnLineBoundary::Terminal(Outcome::Won)));
        let loss_result =
            enumerate_turn_lines(&loss, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(loss_result
            .lines
            .iter()
            .any(|line| line.boundary == TurnLineBoundary::Terminal(Outcome::Lost)));
    }

    #[test]
    fn suspended_root_is_rejected() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R"]);
        combat.state.run_item_request = Some(RunItemHandoff {
            owner: Target::Binding("self".to_owned()),
            effect: RunItemEffect {
                struct_tag: StructTag::default(),
                op: "upgrade_first".to_owned(),
                amount: None,
                filter: None,
                minimum: 0,
            },
            suspended_frames: 0,
        });
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        assert!(enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).is_err());
    }

    #[test]
    fn courier_action_emits_suspended_boundary() {
        let catalog = load_board_game_catalog();
        let (combat, _) = courier_combat_fixture(&catalog, &["BGStrike_R"], 10, None);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        let result =
            enumerate_turn_lines(&combat, &[], &TurnLineConfig::default(), &cache).unwrap();
        assert!(result
            .lines
            .iter()
            .any(|line| line.boundary == TurnLineBoundary::Suspended));
    }
}
