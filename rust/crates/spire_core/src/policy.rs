//! Action selection policies (weighted sampling, greedy with seeded tie-breaking,
//! uniform random, and strategic heuristic), matching `SpireML.Sampling` and
//! `SpireML.Strategic.Policy` (`ml/portable/sampling.ex`, `ml/portable/strategic/policy.ex`).

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::consequence::RunConsequence;
use crate::merchant::ShopAction;
use crate::rng::Rng;
use crate::run::RunAction;
use crate::run_items::RunItemAction;
use crate::run_rewards::{RewardAction, RewardClaim};

/// Policy selection mode matching `SpireML.Strategic.Policy` (`:sample` | `:greedy`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PolicyMode {
    Sample,
    Greedy,
}

/// Selected action index and its selection probability.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PolicySelection {
    pub index: usize,
    pub probability: f64,
}

/// Samples an index from `weights` given a uniform `draw` in `[0.0, 1.0)`,
/// matching `SpireML.Sampling.index/2` bit-for-bit.
pub fn sampling_index(weights: &[f64], draw: f64) -> Option<usize> {
    let total: f64 = weights.iter().copied().fold(0.0, |acc, w| acc + w);
    let mut remaining = draw * total;
    let mut last_positive = None;

    for (idx, &p) in weights.iter().enumerate() {
        if p > 0.0 {
            if remaining < p {
                return Some(idx);
            }
            remaining -= p;
            last_positive = Some(idx);
        }
    }

    last_positive
}

/// Samples an index from `weights` using `rng`, matching `SpireML.Strategic.Policy.sample/2`.
pub fn sample_index(weights: &[f64], rng: &mut Rng) -> Option<usize> {
    let number = rng.random();
    sampling_index(weights, number)
}

/// Normalizes a slice of non-negative weights into probabilities summing to 1.0.
/// Falls back to a uniform distribution if the sum is not positive.
pub fn normalize_probabilities(weights: &[f64]) -> Vec<f64> {
    if weights.is_empty() {
        return Vec::new();
    }
    let total: f64 = weights.iter().copied().fold(0.0, |acc, w| acc + w);
    if total > 0.0 && total.is_finite() {
        weights.iter().map(|&w| w / total).collect()
    } else {
        let p = 1.0 / (weights.len() as f64);
        vec![p; weights.len()]
    }
}

/// Selects the argmax index of `scores`, breaking ties uniformly using `rng`,
/// matching `SpireML.Strategic.Policy.best/2` (always consuming one `rng.random()` draw).
pub fn best_index(scores: &[f64], rng: &mut Rng) -> Result<usize, String> {
    if scores.is_empty() {
        return Err("cannot select best index from empty scores".to_owned());
    }
    if scores.iter().any(|s| !s.is_finite()) {
        return Err("cannot select best index from non-finite scores".to_owned());
    }

    let mut top = scores[0];
    for &s in scores.iter().skip(1) {
        if s > top {
            top = s;
        }
    }

    let ties: Vec<usize> = scores
        .iter()
        .enumerate()
        .filter_map(|(idx, &s)| if s == top { Some(idx) } else { None })
        .collect();
    if ties.is_empty() {
        return Err("cannot select best index: no tied maximum found".to_owned());
    }

    let draw = rng.random();
    let pick = (draw * (ties.len() as f64)) as usize;
    Ok(ties[pick.min(ties.len() - 1)])
}

/// Selects an index according to `mode` (`Sample` or `Greedy`) matching `SpireML.Strategic.Policy`.
pub fn select_index(
    mode: PolicyMode,
    weights: &[f64],
    rng: &mut Rng,
) -> Result<PolicySelection, String> {
    if weights.is_empty() {
        return Err("cannot select from empty policy weights".to_owned());
    }

    match mode {
        PolicyMode::Sample => {
            let index = sample_index(weights, rng)
                .ok_or_else(|| "policy weights contain no positive entry".to_owned())?;
            Ok(PolicySelection {
                index,
                probability: weights[index],
            })
        }
        PolicyMode::Greedy => {
            let index = best_index(weights, rng)?;
            Ok(PolicySelection {
                index,
                probability: 1.0,
            })
        }
    }
}

/// Uniform random choice matching `SpireML.Strategic.Policy.choose(:random, frame, rng)`.
pub fn choose_random(action_count: usize, rng: &mut Rng) -> Result<PolicySelection, String> {
    if action_count == 0 {
        return Err("cannot choose random action from empty action list".to_owned());
    }
    let probability = 1.0 / (action_count as f64);
    let weights = vec![probability; action_count];
    select_index(PolicyMode::Sample, &weights, rng)
}

/// Selects an action from `actions` using `mode` and `weights`, returning the chosen action
/// reference together with its `PolicySelection`.
pub fn choose_action<'a, A>(
    mode: PolicyMode,
    actions: &'a [A],
    weights: &[f64],
    rng: &mut Rng,
) -> Result<(&'a A, PolicySelection), String> {
    if actions.len() != weights.len() {
        return Err("actions and policy weights length mismatch".to_owned());
    }
    let selection = select_index(mode, weights, rng)?;
    Ok((&actions[selection.index], selection))
}

/// Computes strategic heuristic action scores matching `SpireML.Strategic.Policy.heuristic/1`.
pub fn strategic_heuristic_scores(
    observation: &Value,
    actions: &[RunAction],
    previews: &[RunConsequence],
) -> Result<Vec<f64>, String> {
    if actions.len() != previews.len() {
        return Err("actions and previews length mismatch".to_owned());
    }

    let actors = observation
        .get("items")
        .and_then(|i| i.get("state"))
        .and_then(|s| s.get("actors"))
        .and_then(Value::as_object)
        .ok_or_else(|| "run observation missing items.state.actors".to_owned())?;

    let (player_id, player_actor) = actors
        .iter()
        .find(|(_, a)| a.get("role").and_then(Value::as_str) == Some("player"))
        .ok_or_else(|| "run observation missing player actor".to_owned())?;

    let mut scores = Vec::with_capacity(actions.len());
    for (action, preview) in actions.iter().zip(previews.iter()) {
        if preview.phase.after == "lost" {
            scores.push(-100.0);
            continue;
        }
        let delta = preview
            .actors
            .get(player_id)
            .and_then(|a| a.delta.as_ref())
            .ok_or_else(|| format!("run preview missing actor delta for {player_id}"))?;
        let base = strategic_action_score(action, observation, player_actor)?;
        scores.push(
            base + 0.8 * (delta.hp as f64)
                + 0.2 * (delta.max_hp as f64)
                + 0.2 * (delta.gold as f64),
        );
    }
    Ok(scores)
}

/// Selects a strategic action using the built-in heuristic (`Policy.choose(:heuristic, frame, rng)`).
pub fn choose_strategic_heuristic(
    observation: &Value,
    actions: &[RunAction],
    previews: &[RunConsequence],
    rng: &mut Rng,
) -> Result<PolicySelection, String> {
    let scores = strategic_heuristic_scores(observation, actions, previews)?;
    let index = best_index(&scores, rng)?;
    Ok(PolicySelection {
        index,
        probability: 1.0,
    })
}

fn strategic_action_score(
    action: &RunAction,
    observation: &Value,
    player_actor: &Value,
) -> Result<f64, String> {
    let score = match action {
        RunAction::Rest => {
            let hp = actor_quantity(player_actor, "hp");
            let max_hp = actor_quantity(player_actor, "max_hp");
            if max_hp - hp >= 3 {
                7.0
            } else {
                -1.0
            }
        }
        RunAction::Smith(_) => 6.0,
        RunAction::EnterRoom(room) => {
            let dest = observation
                .get("map")
                .and_then(|m| m.get("rooms"))
                .and_then(|r| r.get("items"))
                .and_then(Value::as_array)
                .and_then(|rooms| {
                    rooms
                        .iter()
                        .find(|r| r.get("key").and_then(Value::as_str) == Some(room.as_str()))
                });
            match dest {
                Some(r) => match r.get("kind").and_then(Value::as_str) {
                    Some("treasure" | "campfire") => 6.0,
                    Some("event" | "shop" | "boss") => 4.0,
                    Some("elite") => -3.0,
                    _ => {
                        if r.get("token_back").and_then(Value::as_str) == Some("light") {
                            3.0
                        } else {
                            1.0
                        }
                    }
                },
                None => 1.0,
            }
        }
        RunAction::Reward(RewardAction::ClaimGoldReward) => 11.0,
        RunAction::Reward(RewardAction::RevealReward(_)) => 10.0,
        RunAction::Reward(RewardAction::ClaimBonusPotion(_)) => 8.0,
        RunAction::Reward(RewardAction::ClaimReward(
            kind,
            RewardClaim::Item(RunItemAction::ClaimRunReward(index)),
        )) => {
            let offer = observation
                .get("rewards")
                .and_then(|r| r.get("revealed"))
                .and_then(|r| r.get(kind.as_str()))
                .ok_or_else(|| format!("missing revealed reward for {}", kind.as_str()))?;
            reward_score(offer, *index, observation)?
        }
        RunAction::Reward(RewardAction::ClaimReward(_, _)) => 5.0,
        RunAction::Item(RunItemAction::ClaimRunReward(index)) => {
            let offer = observation
                .get("items")
                .and_then(|i| i.get("pending"))
                .ok_or_else(|| "missing items.pending for claim_run_reward".to_owned())?;
            reward_score(offer, *index, observation)?
        }
        RunAction::Item(RunItemAction::ChooseRunCards(copies)) => 2.0 + (copies.len() as f64),
        RunAction::Item(RunItemAction::RevealEncounterReward(_))
        | RunAction::Item(RunItemAction::Shared(crate::types::CombatAction::ClaimPotionOffer(_))) => {
            8.0
        }
        RunAction::Item(RunItemAction::ClaimGold) => 8.0,
        RunAction::Shop(ShopAction::BuyShopItem(index)) => {
            let offer = observation
                .get("shop")
                .and_then(|s| s.get("stock"))
                .and_then(|s| s.get("items"))
                .and_then(Value::as_array)
                .and_then(|arr| arr.get(*index))
                .ok_or_else(|| format!("missing shop.stock.items[{index}]"))?;
            match offer.get("source").and_then(Value::as_str) {
                Some("relic") => 10.0,
                Some("potion") => 4.0,
                _ => {
                    let item = offer
                        .get("item")
                        .ok_or_else(|| "shop offer missing item".to_owned())?;
                    card_score(item, observation) - 2.0
                }
            }
        }
        RunAction::Shop(ShopAction::ReturnShopStock) => 5.0,
        RunAction::Shop(ShopAction::CloseShop) => 2.0,
        RunAction::Shop(ShopAction::ShopRemove(copy)) => {
            let is_curse = observation
                .get("items")
                .and_then(|i| i.get("deck"))
                .and_then(|d| d.get("items"))
                .and_then(Value::as_object)
                .and_then(|deck| deck.get(copy.as_str()))
                .and_then(|card| card.get("kind"))
                .and_then(Value::as_str)
                == Some("curse");
            if is_curse {
                12.0
            } else {
                -1.0
            }
        }
        RunAction::Item(RunItemAction::Shared(crate::types::CombatAction::UsePotion(_))) => -1.0,
        RunAction::ActivateRelic(_) => -2.0,
        RunAction::Reward(RewardAction::SkipReward(_)) => 1.0,
        _ => 0.0,
    };
    Ok(score)
}

fn reward_score(offer: &Value, index: usize, observation: &Value) -> Result<f64, String> {
    if matches!(
        offer.get("kind").and_then(Value::as_str),
        Some("relic" | "boss")
    ) {
        return Ok(9.0);
    }
    let card = offer
        .get("cards")
        .and_then(|c| c.get("items"))
        .and_then(Value::as_array)
        .and_then(|arr| arr.get(index))
        .ok_or_else(|| format!("missing offer.cards.items[{index}]"))?;
    Ok(card_score(card, observation))
}

fn card_score(card: &Value, observation: &Value) -> f64 {
    let deck_size = observation
        .get("items")
        .and_then(|i| i.get("deck"))
        .and_then(|d| d.get("items"))
        .and_then(Value::as_object)
        .map_or(0i64, |m| m.len() as i64);
    let base = if card.get("kind").and_then(Value::as_str) == Some("attack") {
        5.0
    } else {
        4.0
    };
    base - ((deck_size - 14).max(0) as f64)
}

fn actor_quantity(actor: &Value, field: &str) -> i64 {
    match actor.get(field) {
        Some(Value::Number(n)) => n.as_i64().unwrap_or(0),
        Some(Value::Object(m)) => m.get("value").and_then(Value::as_i64).unwrap_or(0),
        _ => 0,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn best_index_rejects_non_finite_scores() {
        let mut rng = Rng::new(1);
        assert!(best_index(&[f64::NAN, 1.0], &mut rng).is_err());
        assert!(best_index(&[1.0, f64::INFINITY], &mut rng).is_err());
        assert!(best_index(&[f64::NEG_INFINITY, 0.0], &mut rng).is_err());
        assert_eq!(best_index(&[0.2, 0.9, 0.5], &mut rng).unwrap(), 1);
    }
}
