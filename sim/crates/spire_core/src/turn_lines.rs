//! Deterministic, public-information enumeration of full-turn play lines.

use std::collections::HashSet;

use serde::{Deserialize, Serialize};

use crate::ast::{Condition, Program, Rule, RuntimeRule, Trigger};
use crate::combat::{CombatTransition, DecisionWindow};
use crate::events::EventType;
use crate::model_observation::{
    combat_action_pairs_with_cache, combat_action_refs_with_legal, combat_obs_key_with_actions,
    CombatActionRef, CombatObsKey, StaticObservationCache, TriggerMemo,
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
    /// Maximum number of decision plies expanded from the root.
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
        crate::model_observation::observe_combat_with_cache(&self.combat, cache)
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

fn unique_action_pairs(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<Vec<(CombatActionRef, crate::types::CombatAction)>, String> {
    let mut pairs = combat_action_pairs_with_cache(combat, cache)?;
    pairs.dedup_by(|a, b| a.0 == b.0);
    Ok(pairs)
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
    if combat.legal_actions()?.is_empty() {
        return Err("combat has no legal actions".to_owned());
    }

    let (preserve_history, preserve_discard_top) = order_sensitivity(combat, cache)?;
    let mut search = TurnEnumerator {
        root: combat,
        root_turn: combat.turn,
        bottled,
        config,
        cache,
        preserve_history,
        preserve_discard_top,
        lines: Vec::new(),
        seen_lines: HashSet::new(),
        seen_chance: HashSet::new(),
        visited_mid: HashSet::new(),
        stats: TurnLineStats::default(),
        trigger_memo: TriggerMemo::new(),
    };
    let root_actions = combat.legal_actions()?;
    let root_refs = combat_action_refs_with_legal(combat, &root_actions, cache)?;
    let root_dedup_key =
        combat_obs_key_with_actions(combat, root_refs, cache, &mut search.trigger_memo)?;
    search.visited_mid.insert(
        root_dedup_key
            .clone()
            .into_turn_dedup_key(preserve_history, preserve_discard_top),
    );

    let mut frontier = vec![Node {
        combat: combat.clone(),
        actions: Vec::new(),
        dedup_key: root_dedup_key,
    }];
    for _depth in 0..config.max_depth {
        if frontier.is_empty() {
            break;
        }
        let mut next = Vec::new();
        let frontier_len = frontier.len();
        for (node_index, node) in frontier.into_iter().enumerate() {
            if search.stats.transitions >= config.max_transitions
                || search.lines.len() >= config.max_lines
            {
                search.stats.truncated = true;
                break;
            }
            search.stats.states_expanded += 1;
            if can_collapse_discard(&node.combat, search.root_turn) {
                search.collapse_discard(node, Some(&mut next))?;
                if search.stats.transitions >= config.max_transitions
                    || search.lines.len() >= config.max_lines
                {
                    search.stats.truncated |= node_index + 1 < frontier_len || !next.is_empty();
                    break;
                }
                continue;
            }
            let pairs = unique_action_pairs(&node.combat, cache)?;
            let refs: Vec<_> = pairs
                .iter()
                .map(|(reference, _)| reference.clone())
                .collect();
            let groups = ActionGroups::new(&node.combat, &refs, bottled, cache)?;
            for (action_index, &ix) in groups.representatives.iter().enumerate() {
                let (action_ref, action) = &pairs[ix];
                let engine_steps = if position::commits_die_lock(&node.combat, action) {
                    2
                } else {
                    1
                };
                if search.stats.transitions + engine_steps > config.max_transitions {
                    search.stats.truncated = true;
                    break;
                }
                let mut path = node.actions.clone();
                path.push(action_ref.clone());
                let (transition, engine_steps) =
                    position::preview_turn_action(&node.combat, action, search.root_turn)?;
                search.stats.transitions += engine_steps;
                search.route_transition(
                    transition,
                    path,
                    Some(&mut next),
                    Some((node.dedup_key.clone(), action_ref.clone())),
                )?;
                if search.lines.len() >= config.max_lines {
                    search.stats.truncated |= action_index + 1 < groups.representatives.len()
                        || node_index + 1 < frontier_len
                        || !next.is_empty();
                    break;
                }
            }
            if search.stats.transitions >= config.max_transitions
                || search.lines.len() >= config.max_lines
            {
                search.stats.truncated |= node_index + 1 < frontier_len || !next.is_empty();
                break;
            }
        }
        if next.len() > config.beam_width {
            let dropped = next.len() - config.beam_width;
            let mut ranked: Vec<_> = next.drain(..).enumerate().collect();
            ranked.sort_by(|(ai, a), (bi, b)| {
                beam_priority(search.root, &b.combat)
                    .total_cmp(&beam_priority(search.root, &a.combat))
                    .then_with(|| ai.cmp(bi))
            });
            next = ranked.into_iter().map(|(_, node)| node).collect();
            search.stats.beam_pruned += dropped;
            search.stats.truncated = true;
            next.truncate(config.beam_width);
        }
        frontier = next;
        if (search.stats.transitions >= config.max_transitions
            || search.lines.len() >= config.max_lines)
            && !frontier.is_empty()
        {
            search.stats.truncated = true;
            break;
        }
    }
    if !frontier.is_empty() {
        search.stats.truncated = true;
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
    preserve_history: bool,
    preserve_discard_top: bool,
    lines: Vec<TurnPlayLine>,
    seen_lines: HashSet<(CombatObsKey, TurnLineBoundary)>,
    seen_chance: HashSet<(CombatObsKey, CombatActionRef)>,
    visited_mid: HashSet<CombatObsKey>,
    stats: TurnLineStats,
    trigger_memo: TriggerMemo,
}

impl TurnEnumerator<'_> {
    fn route_transition(
        &mut self,
        transition: CombatTransition,
        path: Vec<CombatActionRef>,
        mut next_frontier: Option<&mut Vec<Node>>,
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
                if can_collapse_discard(&combat, self.root_turn) {
                    let engine_actions = combat.legal_actions()?;
                    let actions =
                        combat_action_refs_with_legal(&combat, &engine_actions, self.cache)?;
                    let dedup_key = combat_obs_key_with_actions(
                        &combat,
                        actions,
                        self.cache,
                        &mut self.trigger_memo,
                    )?;
                    return self.collapse_discard(
                        Node {
                            combat,
                            actions: path,
                            dedup_key,
                        },
                        next_frontier,
                    );
                }
                if let Some(frontier) = next_frontier.as_deref_mut() {
                    let engine_actions = combat.legal_actions()?;
                    if engine_actions.is_empty() {
                        return Err("non-terminal combat has no legal actions and no pending run-item handoff".to_owned());
                    }
                    let actions =
                        combat_action_refs_with_legal(&combat, &engine_actions, self.cache)?;
                    let dedup_key = combat_obs_key_with_actions(
                        &combat,
                        actions.clone(),
                        self.cache,
                        &mut self.trigger_memo,
                    )?;
                    if self.visited_mid.insert(
                        dedup_key
                            .clone()
                            .into_turn_dedup_key(self.preserve_history, self.preserve_discard_top),
                    ) {
                        frontier.push(Node {
                            combat,
                            actions: path,
                            dedup_key,
                        });
                    } else {
                        self.stats.deduplicated += 1;
                    }
                } else {
                    self.stats.truncated = true;
                }
                Ok(())
            }
        }
    }

    fn collapse_discard(
        &mut self,
        node: Node,
        mut next_frontier: Option<&mut Vec<Node>>,
    ) -> Result<(), String> {
        let pairs = unique_action_pairs(&node.combat, self.cache)?
            .into_iter()
            .filter(|(reference, _)| matches!(reference, CombatActionRef::Discard(_)))
            .collect::<Vec<_>>();
        if pairs.is_empty() {
            return Err("discard window has no legal discard actions".to_owned());
        }
        let refs: Vec<_> = pairs
            .iter()
            .map(|(reference, _)| reference.clone())
            .collect();
        let groups = ActionGroups::new(&node.combat, &refs, self.bottled, self.cache)?;
        let branch_reps: Vec<Option<usize>> = if self.preserve_discard_top {
            groups.representatives.iter().copied().map(Some).collect()
        } else {
            vec![None]
        };
        for last_ix in branch_reps {
            let sequence: Vec<usize> = match last_ix {
                None => (0..pairs.len()).collect(),
                Some(last_ix) => pairs
                    .iter()
                    .enumerate()
                    .filter_map(|(ix, _)| (ix != last_ix).then_some(ix))
                    .chain(std::iter::once(last_ix))
                    .collect(),
            };
            let mut current = node.combat.clone();
            let mut path = node.actions.clone();
            let mut final_transition = None;
            for ix in sequence {
                let (action_ref, action) = &pairs[ix];
                let engine_steps = if position::commits_die_lock(&current, action) {
                    2
                } else {
                    1
                };
                if self.stats.transitions + engine_steps > self.config.max_transitions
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
                    CombatTransition::Resolved {
                        combat: after,
                        trace,
                    } if after.decision_window() == DecisionWindow::Discard
                        && after.turn == self.root_turn =>
                    {
                        current = after;
                        let _ = trace;
                    }
                    other => {
                        final_transition = Some(other);
                        break;
                    }
                }
            }
            if let Some(transition) = final_transition {
                self.route_transition(
                    transition,
                    path.clone(),
                    next_frontier.as_deref_mut(),
                    path.last().map(|act| (node.dedup_key.clone(), act.clone())),
                )?;
            }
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
        let dedup = key
            .clone()
            .into_turn_dedup_key(self.preserve_history, self.preserve_discard_top);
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

fn rule_sensitivity(rule: &Rule) -> (bool, bool) {
    let mut h = false;
    let mut d = false;
    match rule {
        Rule::HistoryCopy(_) => h = true,
        Rule::PotionReward(_) => {
            h = true;
            d = true;
        }
        Rule::CardEconomy(e) => {
            d |= matches!(
                e.op.as_str(),
                "on_discard_top_cost" | "recover_discard_cost"
            );
            if let Some(r) = &e.body {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
            if let Some(r) = &e.otherwise {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::ChooseCards(c) => {
            d |= c.zone == "discard";
            let (a, b) = rule_sensitivity(&c.body);
            h |= a;
            d |= b;
            if let Some(r) = &c.after_selection {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
            if condition_history(&c.condition) {
                h = true;
            }
        }
        Rule::CardMove(m) => d |= m.from == "discard",
        Rule::Autoplay(a) => {
            d |= a.from == "discard";
            if let Some(r) = &a.body {
                let (x, y) = rule_sensitivity(r);
                h |= x;
                d |= y;
            }
        }
        Rule::DieAbilityCopy(c) => {
            let (a, b) = rule_sensitivity(&c.fallback);
            h |= a;
            d |= b;
        }
        Rule::VirtualAttack(c) => {
            let (a, b) = rule_sensitivity(&c.body);
            h |= a;
            d |= b;
        }
        Rule::CardAttachment(c) => {
            if let Some(power) = &c.power {
                let (a, b) = power_sensitivity(power);
                h |= a;
                d |= b;
            }
        }
        Rule::CardSupply(c) => {
            let (a, b) = rule_sensitivity(&c.template.body);
            h |= a;
            d |= b;
            h |= condition_history(&c.template.play_condition);
        }
        Rule::Program(p) => match p {
            Program::Sequence(rs) => {
                for r in rs {
                    let (a, b) = rule_sensitivity(r);
                    h |= a;
                    d |= b;
                }
            }
            Program::Conditional { condition, yes, no } => {
                h |= condition_history(condition);
                for r in [yes.as_ref(), no.as_ref()] {
                    let (a, b) = rule_sensitivity(r);
                    h |= a;
                    d |= b;
                }
            }
            Program::EachEnemy { body, .. }
            | Program::Repeat { body, .. }
            | Program::Snapshot { body, .. } => {
                let (a, b) = rule_sensitivity(body);
                h |= a;
                d |= b;
            }
            Program::TransferAll { from, .. } => d |= from == "discard",
            _ => {}
        },
        Rule::ChooseEnemy(c) => {
            for r in [&c.body, &c.if_none] {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::ChooseOption(c) => {
            for r in &c.options {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::ChoosePlayer(c) => {
            let (a, b) = rule_sensitivity(&c.body);
            h |= a;
            d |= b;
        }
        Rule::DefeatBonus(c) => {
            h |= condition_history(&c.condition);
            for r in [&c.hit, &c.bonus] {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::Deferred(c) => {
            let (a, b) = trigger_sensitivity(&c.trigger);
            h |= a;
            d |= b;
        }
        Rule::DrawBranch(c) => {
            for r in [&c.matched, &c.unmatched] {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::PowerChange(c) => {
            let (a, b) = power_sensitivity(&c.power);
            h |= a;
            d |= b;
        }
        Rule::TimedPower(c) => {
            let (a, b) = power_sensitivity(&c.power);
            h |= a;
            d |= b;
            if let Some(r) = &c.expiry {
                let (x, y) = rule_sensitivity(r);
                h |= x;
                d |= y;
            }
        }
        Rule::Summon(c) => {
            if let Some(r) = &c.on_arrival {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
        }
        Rule::Runtime(r) => {
            let (a, b) = runtime_sensitivity(r);
            h |= a;
            d |= b;
        }
        _ => {}
    }
    (h, d)
}
fn condition_history(c: &Condition) -> bool {
    match c {
        Condition::HistoryMatch(..) => true,
        Condition::All(v) | Condition::Any(v) => v.iter().any(condition_history),
        Condition::Not(v) => condition_history(v),
        _ => false,
    }
}
fn trigger_sensitivity(t: &Trigger) -> (bool, bool) {
    let (mut h, d) = rule_sensitivity(&t.body);
    h |= condition_history(&t.condition) || condition_history(&t.resolution_condition);
    (h, d)
}
fn runtime_sensitivity(r: &RuntimeRule) -> (bool, bool) {
    match r {
        RuntimeRule::Ast(r) => rule_sensitivity(r),
        RuntimeRule::CardReplay(r) => runtime_sensitivity(&r.body),
        _ => (false, false),
    }
}
fn power_sensitivity(p: &crate::catalog::Power) -> (bool, bool) {
    let (mut h, mut d) = (false, false);
    for t in &p.triggers {
        let (a, b) = trigger_sensitivity(t);
        h |= a;
        d |= b;
    }
    if let Some(t) = &p.active {
        let (a, b) = trigger_sensitivity(t);
        h |= a;
        d |= b;
    }
    if let Some(r) = &p.expiry {
        let (a, b) = rule_sensitivity(r);
        h |= a;
        d |= b;
    }
    for r in &p.death_arrival {
        let (a, b) = rule_sensitivity(r);
        h |= a;
        d |= b;
    }
    (h, d)
}
fn order_sensitivity(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<(bool, bool), String> {
    let mut h = combat
        .state
        .card_copies
        .values()
        .any(|c| c.history.is_some());
    let mut d = false;
    let mut seen_cards = HashSet::new();
    for zones in combat.state.zones.values() {
        if !zones.draw_is_accounted() {
            h = true;
            d = true;
        }
        for copy in zones
            .hand
            .iter()
            .chain(&zones.discard)
            .chain(&zones.exhaust)
            .chain(&zones.supply)
            .chain(&zones.playing)
            .chain(&zones.powers)
            .chain(&zones.scry)
            .chain(&zones.attached)
            .chain(&zones.known_top)
            .chain(&zones.known_draw)
        {
            let card = combat.catalog.card_in_state(&combat.state, copy)?;
            let cached = cache.cached_card(card)?;
            if !seen_cards.insert(cached.id) {
                continue;
            }
            for rule in std::iter::once(card.body.as_ref())
                .chain(card.on_scry_discard.iter().map(Box::as_ref))
                .chain(card.on_draw.iter().map(Box::as_ref))
                .chain(card.on_master_deck_remove.iter().map(Box::as_ref))
            {
                let (a, b) = rule_sensitivity(rule);
                h |= a;
                d |= b;
            }
            if let Some(upgrade) = &card.upgrade {
                for rule in std::iter::once(upgrade.body.as_ref())
                    .chain(upgrade.on_scry_discard.iter().map(Box::as_ref))
                    .chain(upgrade.on_draw.iter().map(Box::as_ref))
                    .chain(upgrade.on_master_deck_remove.iter().map(Box::as_ref))
                {
                    let (a, b) = rule_sensitivity(rule);
                    h |= a;
                    d |= b;
                }
                h |= condition_history(&upgrade.play_condition);
                for trigger in &upgrade.intrinsic {
                    let (a, b) = trigger_sensitivity(trigger);
                    h |= a;
                    d |= b;
                }
            }
            h |= condition_history(&card.play_condition);
            for t in &card.intrinsic {
                let (a, b) = trigger_sensitivity(t);
                h |= a;
                d |= b;
            }
        }
    }
    for t in combat.state.reactions.triggers.values() {
        let (a, b) = trigger_sensitivity(t);
        h |= a;
        d |= b;
    }
    for p in combat.state.powers.values().flat_map(|p| p.values()) {
        let (a, b) = power_sensitivity(&p.definition);
        h |= a;
        d |= b;
    }
    for pending in &combat.state.reactions.pending {
        let (a, b) = runtime_sensitivity(&pending.body);
        h |= a;
        d |= b;
        h |= condition_history(&pending.condition);
    }
    if let Some(choice) = &combat.state.pending_choice {
        if let Some(completion) = &choice.completion {
            let (a, b) = rule_sensitivity(&completion.card.body);
            h |= a;
            d |= b;
            h |= condition_history(&completion.card.play_condition);
        }
        for r in std::iter::once(&choice.spec).chain(&choice.continuation) {
            let (a, b) = runtime_sensitivity(r);
            h |= a;
            d |= b;
        }
    }
    for c in &combat.state.reaction_continuations {
        let (a, b) = runtime_sensitivity(&c.body);
        h |= a;
        d |= b;
    }
    for pattern in combat.enemy_rules.values() {
        for movement in pattern.script.iter().chain(&pattern.die_moves) {
            for r in std::iter::once(movement.body.as_ref())
                .chain(std::iter::once(movement.intent.as_ref()))
                .chain(movement.facing.iter().map(Box::as_ref))
            {
                let (a, b) = rule_sensitivity(r);
                h |= a;
                d |= b;
            }
            h |= movement.sleep_until.as_ref().is_some_and(condition_history)
                || movement
                    .branches
                    .iter()
                    .any(|branch| condition_history(&branch.items.0));
        }
        let (a, b) = rule_sensitivity(&pattern.setup);
        h |= a;
        d |= b;
    }
    for potion in combat
        .state
        .potions
        .values()
        .flat_map(|p| &p.items)
        .chain(combat.state.potion_offers.values().flatten())
    {
        if let Some(control) = &potion.die_control {
            h |= condition_history(&control.condition);
        }
        if let Some(rule) = &potion.body {
            let (a, b) = rule_sensitivity(rule);
            h |= a;
            d |= b;
        }
    }
    for controls in combat.state.die_controls.values() {
        h |= condition_history(&controls.condition);
    }
    for attachment in combat.state.card_attachments.values() {
        let (a, b) = power_sensitivity(&attachment.power);
        h |= a;
        d |= b;
    }
    for power in combat.state.regrowing.values() {
        let (a, b) = power_sensitivity(power);
        h |= a;
        d |= b;
    }
    for rules in combat.state.death_arrivals.values() {
        for rule in rules {
            let (a, b) = runtime_sensitivity(rule);
            h |= a;
            d |= b;
        }
    }
    Ok((h, d))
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
        assert_eq!(result.lines.len(), 4);
        assert!(result.stats.deduplicated >= 1);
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
        assert!(!result.lines.iter().any(|line| {
            line.actions.iter().filter(|action| {
                matches!(action, CombatActionRef::Play(play) if play.copy == "BGStrike_2")
            }).count() > 1
        }));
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
        assert_eq!(two_play_completes, 1);
    }

    #[test]
    fn order_sensitive_catalog_cards_are_detected() {
        let (catalog, combat) = simple_combat(&["BGDoppelganger", "BGClaw"]);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        assert_eq!(order_sensitivity(&combat, &cache).unwrap(), (true, true));
    }

    #[test]
    fn history_match_in_an_installed_trigger_preserves_history() {
        let (catalog, mut combat) = simple_combat(&["BGStrike_R"]);
        let mut trigger = crate::events::simple_trigger(
            EventType::CardPlayed,
            crate::ast::RuntimeRule::Ast(crate::ast::Rule::Program(crate::ast::Program::Sequence(
                Vec::new(),
            ))),
            None,
            None,
        );
        trigger.condition = Condition::HistoryMatch(
            Target::Binding("self".to_owned()),
            crate::ast::Quantity::literal("count", 1),
            None,
        );
        combat
            .state
            .reactions
            .triggers
            .insert("history_reader".into(), trigger);
        let cache = StaticObservationCache::from_board_game_catalog(&catalog).unwrap();
        assert!(order_sensitivity(&combat, &cache).unwrap().0);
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
        assert_eq!(completes.len(), 1);
        assert_eq!(completes[0].actions[0], CombatActionRef::EndTurn);
        assert!(completes[0]
            .actions
            .iter()
            .all(|action| !matches!(action, CombatActionRef::Play(_))));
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
        let belief = crate::belief::prepare(&line.combat, None).unwrap();
        let sampled =
            crate::belief::sample_prepared(&line.combat, &belief, &mut crate::rng::Rng::new(17))
                .unwrap();
        let resumed = sampled.advance_turn_start().unwrap();
        assert_eq!(resumed.turn, combat.turn + 1);
        assert_eq!(resumed.decision_window(), DecisionWindow::Play);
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
            &["BGAllForOne", "BGClaw", "BGZap", "BGDefend_B"],
            &[],
            &[("e", 20, 0)],
        );
        let piles = combat.state.zones.get_mut("p").unwrap();
        piles.hand = vec!["BGAllForOne".into()];
        piles.discard = vec!["BGClaw".into(), "BGZap".into(), "BGDefend_B".into()];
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
            assert!(
                result.lines.iter().any(|line| {
                    line.actions
                        .contains(&CombatActionRef::ChooseOption(choice))
                        && matches!(line.boundary, TurnLineBoundary::Chance(_))
                }),
                "missing unresolved choice {choice}"
            );
        }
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
    fn discard_collapse_keeps_one_canonical_line() {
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
        assert_eq!(lines.len(), 1);
        let discards: Vec<_> = lines[0]
            .actions
            .iter()
            .filter_map(|action| match action {
                CombatActionRef::Discard(copy) => Some(copy.clone()),
                _ => None,
            })
            .collect();
        assert_eq!(discards.len(), 3);
        assert_eq!(discards, ["BGBash", "BGDefend_R", "BGStrike_R"]);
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
        assert!(result.lines.iter().any(|line| matches!(
            &line.boundary,
            TurnLineBoundary::Chance(effect) if effect.op == "summon_enemy"
        )));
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
