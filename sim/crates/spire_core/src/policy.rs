//! Weighted sampling and greedy selection with seeded tie-breaking.

use serde::{Deserialize, Serialize};

use crate::rng::Rng;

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
