//! Seeded uniform legal play and one-step public preview heuristic,
//! matching `SpireML.Tactical.Baseline` (`ml/portable/tactical/baseline.ex`).

use serde_json::Value;

use crate::model_observation::CombatActionRef;
use crate::position::{self, ActionPreview, PositionFrame};
use crate::rng::Rng;
use crate::types::Combat;

/// Picks a uniformly random legal action from `combat`, advancing `rng`
/// identically to `SpireML.Tactical.Baseline.random/2`.
pub fn random_action(combat: &Combat, rng: &mut Rng) -> Result<CombatActionRef, String> {
    let obs = position::observe(combat)?;
    if obs.actions.is_empty() {
        return Err("no legal combat actions available".to_owned());
    }
    let value = rng.random();
    let idx = (value * (obs.actions.len() as f64)) as usize;
    Ok(obs.actions[idx.min(obs.actions.len() - 1)].clone())
}

/// Frames `combat` and selects the greedy preview action (`SpireML.Tactical.Baseline.greedy/2`).
pub fn greedy(combat: &Combat) -> Result<CombatActionRef, String> {
    let frame = position::frame(combat)?;
    greedy_action(&frame)
}

/// Selects the highest-scoring action from `frame` with first-wins tie-breaking,
/// matching `SpireML.Tactical.Baseline.greedy_action/1`.
pub fn greedy_action(frame: &PositionFrame) -> Result<CombatActionRef, String> {
    let player = frame
        .observation
        .get("player")
        .and_then(Value::as_str)
        .ok_or_else(|| "position frame observation missing player".to_owned())?;
    greedy_action_direct(player, &frame.actions, &frame.previews)
}

/// Selects the highest-scoring action directly from `(player, actions, previews)`
/// without requiring a materialized JSON observation.
pub fn greedy_action_direct(
    player: &str,
    actions: &[CombatActionRef],
    previews: &[ActionPreview],
) -> Result<CombatActionRef, String> {
    if actions.is_empty() {
        return Err("position frame has no legal actions".to_owned());
    }
    if actions.len() != previews.len() {
        return Err("position frame actions and previews length mismatch".to_owned());
    }

    let scores = action_scores_direct(player, actions, previews)?;
    let mut best_idx = 0usize;
    let mut best_score = scores[0];
    for (idx, &s) in scores.iter().enumerate().skip(1) {
        if s > best_score {
            best_score = s;
            best_idx = idx;
        }
    }
    Ok(actions[best_idx].clone())
}

/// Computes the one-step heuristic score for each action in `frame`.
pub fn action_scores(frame: &PositionFrame) -> Result<Vec<f64>, String> {
    let player = frame
        .observation
        .get("player")
        .and_then(Value::as_str)
        .ok_or_else(|| "position frame observation missing player".to_owned())?;
    action_scores_direct(player, &frame.actions, &frame.previews)
}

fn action_scores_direct(
    player: &str,
    actions: &[CombatActionRef],
    previews: &[ActionPreview],
) -> Result<Vec<f64>, String> {
    let incoming = actions
        .iter()
        .zip(previews.iter())
        .find_map(|(action, preview)| {
            if *action == CombatActionRef::EndTurn {
                preview
                    .consequence
                    .end_turn
                    .as_ref()
                    .and_then(|et| et.net_hp_loss_if_end_turn)
            } else {
                None
            }
        })
        .unwrap_or(0);

    actions
        .iter()
        .zip(previews.iter())
        .map(|(action, preview)| score(action, preview, player, incoming, 1.25))
        .collect()
}

fn score(
    action: &CombatActionRef,
    preview: &ActionPreview,
    player: &str,
    incoming: i64,
    block_weight: f64,
) -> Result<f64, String> {
    let consequence = &preview.consequence;
    if consequence.outcome == "won" {
        return Ok(1.0e6);
    }
    if consequence.outcome == "lost" {
        return Ok(-1.0e6);
    }
    if *action == CombatActionRef::EndTurn {
        return Ok(0.0);
    }

    let own = consequence
        .actors
        .get(player)
        .and_then(|a| a.delta.as_ref())
        .ok_or_else(|| format!("preview missing player actor delta for {player}"))?;

    // `actors` is a BTreeMap, so iteration order matches Elixir `Enum.sort(preview.actors)`.
    let offense: f64 = consequence
        .actors
        .iter()
        .filter(|(id, actor)| id.as_str() != player && actor.delta.is_some())
        .map(|(_, actor)| {
            let delta = actor.delta.as_ref().expect("checked is_some");
            -(delta.hp as f64) - 0.35 * (delta.block as f64)
                + 0.4 * (delta.vulnerable as f64)
                + if actor.alive { 0.0 } else { 2.0 }
        })
        .fold(0.0, |acc, x| acc + x);

    let useful_block = own.block.min(incoming.max(0)) as f64;
    Ok(offense
        + 1.5 * (own.hp as f64)
        + block_weight * useful_block
        + 0.4 * (own.strength as f64)
        + 0.2 * (own.energy as f64)
        + 0.15 * (consequence.known_cards_drawn_count as f64))
}
