//! Tactical decision position framing, pass-loss, and public-choice-loss previews
//! matching `SpireML.Tactical.Position` (`ml/portable/tactical/position.ex`).

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::combat::CombatTransition;
use crate::consequence::Consequence;
use crate::model_observation::{
    combat_action_pairs_with_cache, engine_combat_action_with_cache, observe_combat_with_cache,
    CombatActionRef, StaticObservationCache,
};
use crate::types::{Combat, CombatAction, CombatPhase};

/// Default depth for bounded public-choice enemy-turn lookahead (`@public_choice_depth`).
pub const DEFAULT_PUBLIC_CHOICE_DEPTH: usize = 2;

/// Default branching limit for bounded public-choice lookahead (`@public_choice_width`).
pub const DEFAULT_PUBLIC_CHOICE_WIDTH: usize = 8;

/// Options controlling tactical position framing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FrameOptions {
    pub public_choice_depth: usize,
    pub public_choice_width: usize,
}

impl Default for FrameOptions {
    fn default() -> Self {
        Self {
            public_choice_depth: DEFAULT_PUBLIC_CHOICE_DEPTH,
            public_choice_width: DEFAULT_PUBLIC_CHOICE_WIDTH,
        }
    }
}

/// Terminal combat outcome summary (`SpireML.Tactical.Position.outcome/1` + tactical utility).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PositionOutcome {
    pub won: bool,
    pub hp: i64,
    pub hp_fraction: f64,
    pub utility: f64,
}

/// Enemy-turn HP loss comparison attached to each action preview in a tactical frame.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EnemyTurnPreview {
    pub incoming_hp_loss: Option<i64>,
    pub after_hp_loss: Option<i64>,
    pub prevented_hp_loss: Option<i64>,
}

impl EnemyTurnPreview {
    pub fn new(incoming_hp_loss: Option<i64>, after_hp_loss: Option<i64>) -> Self {
        let prevented_hp_loss = match (incoming_hp_loss, after_hp_loss) {
            (Some(incoming), Some(after)) => Some((incoming - after).max(0)),
            _ => None,
        };
        Self {
            incoming_hp_loss,
            after_hp_loss,
            prevented_hp_loss,
        }
    }
}

/// Single-action consequence preview enriched with optional `enemy_turn` HP-loss delta.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ActionPreview {
    #[serde(flatten)]
    pub consequence: Consequence,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub enemy_turn: Option<EnemyTurnPreview>,
}

/// Observed tactical decision state without action consequence previews.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PositionObservation {
    pub observation: Value,
    pub actions: Vec<CombatActionRef>,
}

/// Complete tactical decision frame with observation, sorted public action refs, and previews.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PositionFrame {
    pub observation: Value,
    pub actions: Vec<CombatActionRef>,
    pub previews: Vec<ActionPreview>,
}

/// Lightweight tactical decision frame without a materialized JSON observation.
#[derive(Debug, Clone, PartialEq)]
pub struct DirectPositionFrame {
    pub actions: Vec<CombatActionRef>,
    pub previews: Vec<ActionPreview>,
}

/// Returns `true` when combat has reached `:won` or `:lost`.
pub fn is_terminal(combat: &Combat) -> bool {
    matches!(combat.phase, CombatPhase::Won | CombatPhase::Lost)
}

/// Returns `true` when a live combat is suspended waiting for an external run-item
/// handoff (for example, activating `BGTheCourier`).
pub fn is_suspended(combat: &Combat) -> bool {
    !is_terminal(combat) && combat.state.run_item_request.is_some()
}

/// Computes terminal outcome labels (`won`, `hp`, `hp_fraction`, and `utility = 0.8*win + 0.2*hp_fraction`).
pub fn outcome(combat: &Combat) -> Result<PositionOutcome, String> {
    let player = combat.state.actor(&combat.player)?;
    let won = combat.phase == CombatPhase::Won;
    let hp_fraction = (player.hp as f64) / (player.max_hp as f64);
    let win_f = if won { 1.0 } else { 0.0 };
    let utility = 0.8 * win_f + 0.2 * hp_fraction;
    Ok(PositionOutcome {
        won,
        hp: player.hp,
        hp_fraction,
        utility,
    })
}

/// Observes a combat position and returns the public observation + sorted action references
/// (`SpireML.Tactical.Position.observe/1`).
pub fn observe(combat: &Combat) -> Result<PositionObservation, String> {
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    observe_with_cache(combat, cache)
}

/// Cache-accelerated variant of `observe`.
pub fn observe_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<PositionObservation, String> {
    let observation = observe_combat_with_cache(combat, cache)?;
    let mut actions: Vec<CombatActionRef> = observation
        .get("legal_actions")
        .and_then(|la| la.get("items"))
        .and_then(Value::as_array)
        .ok_or_else(|| "observation missing legal_actions.items".to_owned())?
        .iter()
        .map(CombatActionRef::from_value)
        .collect::<Result<Vec<_>, _>>()?;
    actions.sort();
    actions.dedup();
    Ok(PositionObservation {
        observation,
        actions,
    })
}

/// Returns sorted public action references without constructing the full model observation
/// (`SpireML.Tactical.Position.action_references/1`).
pub fn action_references(combat: &Combat) -> Result<Vec<CombatActionRef>, String> {
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    action_references_with_cache(combat, cache)
}

/// Cache-accelerated variant of `action_references`.
pub fn action_references_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
) -> Result<Vec<CombatActionRef>, String> {
    let pairs = combat_action_pairs_with_cache(combat, cache)?;
    let mut refs: Vec<CombatActionRef> = pairs.into_iter().map(|(r, _)| r).collect();
    refs.dedup();
    Ok(refs)
}

/// Selects a recorded action index from `actions` (`SpireML.Tactical.Position.take_recorded_action!/2`).
pub fn take_recorded_action(
    actions: &[CombatActionRef],
    selected: usize,
) -> Result<CombatActionRef, String> {
    actions
        .get(selected)
        .cloned()
        .ok_or_else(|| "Recorded action index is outside the legal actions.".to_owned())
}

/// Builds a complete tactical decision frame with default options (`SpireML.Tactical.Position.frame/1`).
pub fn frame(combat: &Combat) -> Result<PositionFrame, String> {
    frame_with_options(combat, FrameOptions::default())
}

/// Builds a complete tactical decision frame with custom lookahead options.
pub fn frame_with_options(combat: &Combat, opts: FrameOptions) -> Result<PositionFrame, String> {
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    frame_with_cache(combat, cache, opts)
}

/// Cache-accelerated tactical decision frame builder.
pub fn frame_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
    opts: FrameOptions,
) -> Result<PositionFrame, String> {
    let obs = observe_with_cache(combat, cache)?;
    frame_from_observation_with_cache(combat, obs, cache, opts)
}

/// Builds a tactical decision frame from an already-computed `PositionObservation`
/// (`SpireML.Tactical.Position.frame/2`).
pub fn frame_from_observation(
    combat: &Combat,
    obs: PositionObservation,
    opts: FrameOptions,
) -> Result<PositionFrame, String> {
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    frame_from_observation_with_cache(combat, obs, cache, opts)
}

/// Computes sorted legal `CombatActionRef`s and `ActionPreview`s directly from `combat`
/// without constructing the full JSON observation.
pub fn previews_with_cache(
    combat: &Combat,
    cache: &StaticObservationCache,
    opts: FrameOptions,
) -> Result<DirectPositionFrame, String> {
    let pairs = combat_action_pairs_with_cache(combat, cache)?;
    let mut actions: Vec<CombatActionRef> = Vec::with_capacity(pairs.len());
    let mut unique_actions: Vec<&CombatAction> = Vec::with_capacity(pairs.len());
    for (r, a) in &pairs {
        if actions.last() != Some(r) {
            actions.push(r.clone());
            unique_actions.push(a);
        }
    }
    let previews = build_previews(combat, &unique_actions, opts)?;
    Ok(DirectPositionFrame { actions, previews })
}

fn build_previews(
    combat: &Combat,
    engine_actions: &[&CombatAction],
    opts: FrameOptions,
) -> Result<Vec<ActionPreview>, String> {
    let incoming = pass_loss(combat)?;
    let mut previews = Vec::with_capacity(engine_actions.len());
    for &action in engine_actions {
        let (consequence, transition) = preview_action(combat, action)?;

        let enemy_turn = match (
            action,
            consequence.status.as_str(),
            consequence.outcome.as_str(),
        ) {
            (CombatAction::EndTurn, _, _) => Some(EnemyTurnPreview::new(incoming, incoming)),
            (_, "resolved", "won") => Some(EnemyTurnPreview::new(incoming, Some(0))),
            (_, "resolved", _) => {
                let after_loss = if incoming.is_some() {
                    pass_loss(transition_combat(&transition))?
                } else {
                    None
                };
                Some(EnemyTurnPreview::new(incoming, after_loss))
            }
            (_, "requires_choice", _) if incoming.is_some() => {
                let after_loss = public_choice_loss(
                    &transition,
                    combat.turn,
                    opts.public_choice_depth,
                    opts.public_choice_width,
                )?;
                Some(EnemyTurnPreview::new(incoming, after_loss))
            }
            _ => None,
        };

        previews.push(ActionPreview {
            consequence,
            enemy_turn,
        });
    }
    Ok(previews)
}

fn frame_from_observation_with_cache(
    combat: &Combat,
    obs: PositionObservation,
    cache: &StaticObservationCache,
    opts: FrameOptions,
) -> Result<PositionFrame, String> {
    let incoming = pass_loss(combat)?;
    let pairs = combat_action_pairs_with_cache(combat, cache)?;
    let mut action_map: std::collections::HashMap<&CombatActionRef, &CombatAction> =
        std::collections::HashMap::with_capacity(pairs.len());
    for (r, a) in &pairs {
        action_map.entry(r).or_insert(a);
    }
    let mut previews = Vec::with_capacity(obs.actions.len());

    for reference in &obs.actions {
        let action = match action_map.get(reference) {
            Some(a) => (*a).clone(),
            None => engine_combat_action_with_cache(combat, reference, cache)?,
        };
        let (consequence, transition) = preview_action(combat, &action)?;

        let enemy_turn = match (
            &action,
            consequence.status.as_str(),
            consequence.outcome.as_str(),
        ) {
            (CombatAction::EndTurn, _, _) => Some(EnemyTurnPreview::new(incoming, incoming)),
            (_, "resolved", "won") => Some(EnemyTurnPreview::new(incoming, Some(0))),
            (_, "resolved", _) => {
                let after_loss = if incoming.is_some() {
                    pass_loss(transition_combat(&transition))?
                } else {
                    None
                };
                Some(EnemyTurnPreview::new(incoming, after_loss))
            }
            (_, "requires_choice", _) if incoming.is_some() => {
                let after_loss = public_choice_loss(
                    &transition,
                    combat.turn,
                    opts.public_choice_depth,
                    opts.public_choice_width,
                )?;
                Some(EnemyTurnPreview::new(incoming, after_loss))
            }
            _ => None,
        };

        previews.push(ActionPreview {
            consequence,
            enemy_turn,
        });
    }

    Ok(PositionFrame {
        observation: obs.observation,
        actions: obs.actions,
        previews,
    })
}

/// Returns `true` when `action` is a deterministic (non-reroll) combat die control
/// in `CombatPhase::DieModify` that the Tactical policy layer commits immediately
/// by following it with `CombatAction::LockDie`.
pub(crate) fn commits_die_lock(combat: &Combat, action: &CombatAction) -> bool {
    if combat.phase != CombatPhase::DieModify {
        return false;
    }
    match action {
        CombatAction::DieControl { id, .. } => combat
            .state
            .die_controls
            .get(id)
            .is_some_and(|c| c.mode != "reroll"),
        _ => false,
    }
}

fn preview_action(
    combat: &Combat,
    action: &CombatAction,
) -> Result<(Consequence, CombatTransition), String> {
    if !commits_die_lock(combat, action) {
        return Consequence::preview_with_transition(combat, action);
    }
    let first = combat.clone().preview_transition(action)?;
    let CombatTransition::Resolved {
        combat: mid,
        trace: mut combined_trace,
    } = first
    else {
        let consequence = Consequence::from_transition(combat, &first, action)?;
        return Ok((consequence, first));
    };
    let mut second = mid.preview_transition(&CombatAction::LockDie)?;
    match &mut second {
        CombatTransition::Resolved { trace, .. }
        | CombatTransition::RequiresChoice { trace, .. }
        | CombatTransition::RequiresRunChoice { trace, .. }
        | CombatTransition::RequiresChance { trace, .. } => {
            combined_trace.append(trace);
            *trace = combined_trace;
        }
    }
    let consequence = Consequence::from_transition(combat, &second, action)?;
    Ok((consequence, second))
}

/// Steps an owned `Combat` forward using a resolved engine `CombatAction`,
/// committing deterministic (non-reroll) combat die controls with `LockDie`.
pub(crate) fn step_engine_action(combat: Combat, action: &CombatAction) -> Result<Combat, String> {
    let auto_lock = commits_die_lock(&combat, action);
    let (next, _) = combat.step(action)?;
    if auto_lock {
        let (locked, _) = next.step(&CombatAction::LockDie)?;
        Ok(locked)
    } else {
        Ok(next)
    }
}

/// Steps combat forward using a public `CombatActionRef` (`SpireML.Tactical.Position.step/2`).
pub fn step(combat: &Combat, reference: &CombatActionRef) -> Result<Combat, String> {
    let empty = StaticObservationCache::new();
    let cache = StaticObservationCache::global().unwrap_or(&empty);
    step_owned_with_cache(combat.clone(), reference, cache)
}

/// Steps an owned `Combat` forward without an extra clone.
pub fn step_owned_with_cache(
    combat: Combat,
    reference: &CombatActionRef,
    cache: &StaticObservationCache,
) -> Result<Combat, String> {
    let action = engine_combat_action_with_cache(&combat, reference, cache)?;
    step_engine_action(combat, &action)
}

/// HP lost by passing (`:end_turn`) and discarding in public reference order
/// (`SpireML.Tactical.Position.pass_loss/1`).
///
/// Returns `Ok(None)` if `:end_turn` is illegal or if hidden chance / another choice
/// intervenes before the enemy turn finishes.
pub fn pass_loss(combat: &Combat) -> Result<Option<i64>, String> {
    let Some(result) = combat
        .clone()
        .preview_transition_if_legal(&CombatAction::EndTurn)?
    else {
        return Ok(None);
    };
    let Some(hp_after) = pass_hp(&result)? else {
        return Ok(None);
    };
    let hp_before = combat.state.actor(&combat.player)?.hp;
    Ok(Some(hp_before - hp_after))
}

fn pass_hp(result: &CombatTransition) -> Result<Option<i64>, String> {
    let (next, trace, is_resolved) = match result {
        CombatTransition::Resolved { combat, trace } => (combat, trace.as_slice(), true),
        CombatTransition::RequiresChoice { combat, trace }
        | CombatTransition::RequiresRunChoice { combat, trace }
        | CombatTransition::RequiresChance { combat, trace, .. } => {
            (combat, trace.as_slice(), false)
        }
    };

    if let Some(reset) = trace
        .iter()
        .find(|t| t.op == "turn_reset" && t.owner.as_deref() == Some(next.player.as_str()))
    {
        let before = reset
            .before_actor
            .as_ref()
            .ok_or_else(|| "turn_reset missing before_actor".to_owned())?;
        return Ok(Some(before.hp));
    }

    continue_pass(next, is_resolved)
}

fn continue_pass(next: &Combat, is_resolved: bool) -> Result<Option<i64>, String> {
    if matches!(next.phase, CombatPhase::Won | CombatPhase::Lost) {
        return Ok(Some(next.state.actor(&next.player)?.hp));
    }
    if next.phase == CombatPhase::Discard && is_resolved {
        let mut actions = next.legal_actions()?;
        actions.sort();
        if let Some(first @ CombatAction::Discard(_)) = actions.first() {
            let next_result = next.clone().preview_transition(first)?;
            return pass_hp(&next_result);
        }
    }
    Ok(None)
}

/// Bounded minimax HP-loss lookahead across public choice branches
/// (`SpireML.Tactical.Position.public_choice_loss/3`).
///
/// Returns `Ok(None)` if any branch exceeds `depth`/`width` or hits hidden chance.
pub fn public_choice_loss(
    transition: &CombatTransition,
    turn: usize,
    depth: usize,
    width: usize,
) -> Result<Option<i64>, String> {
    public_choice_loss_inner(transition, turn, depth, depth, width)
}

fn public_choice_loss_inner(
    transition: &CombatTransition,
    turn: usize,
    depth: usize,
    max_depth: usize,
    width: usize,
) -> Result<Option<i64>, String> {
    match transition {
        CombatTransition::RequiresChoice { combat: next, .. } if depth > 0 => {
            let actions = next.legal_actions()?;
            if actions.is_empty() || actions.len() > width {
                return Ok(None);
            }
            let mut best: Option<i64> = None;
            for choice in &actions {
                let next_tr = next.clone().preview_transition(choice)?;
                match public_choice_loss_inner(&next_tr, next.turn, depth - 1, max_depth, width)? {
                    None => return Ok(None),
                    Some(loss) => {
                        best = Some(best.map_or(loss, |b| b.min(loss)));
                    }
                }
            }
            Ok(best)
        }
        CombatTransition::Resolved { combat: next, .. } if next.phase == CombatPhase::Won => {
            Ok(Some(0))
        }
        CombatTransition::Resolved { combat: next, .. }
            if next.phase == CombatPhase::Play && next.turn == turn && depth < max_depth =>
        {
            pass_loss(next)
        }
        _ => Ok(None),
    }
}

fn transition_combat(transition: &CombatTransition) -> &Combat {
    match transition {
        CombatTransition::Resolved { combat, .. }
        | CombatTransition::RequiresChoice { combat, .. }
        | CombatTransition::RequiresRunChoice { combat, .. }
        | CombatTransition::RequiresChance { combat, .. } => combat,
    }
}
