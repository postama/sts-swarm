//! Paired, coupled counterfactual evaluation of public Strategic choices.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::coupled_rng::prepare_coupled_fork_run;
use crate::model_observation::{RunActionRef, StaticObservationCache};
use crate::run::{Run, RunAction, RunPhase};
use crate::run_items::{RunItemAction, RunItemPending, RunOfferCardOp};
use crate::run_rewards::{RewardAction, RewardKind};
use crate::runner::{self, CampaignDriver, CampaignProgress, ContinuationConfig, RunnerConfig};

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DecisionForkCategory {
    Reward,
    Upgrade,
    Route,
    Shop,
}

impl DecisionForkCategory {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Reward => "reward",
            Self::Upgrade => "upgrade",
            Self::Route => "route",
            Self::Shop => "shop",
        }
    }

    pub fn from_str(value: &str) -> Result<Self, String> {
        match value {
            "reward" => Ok(Self::Reward),
            "upgrade" => Ok(Self::Upgrade),
            "route" => Ok(Self::Route),
            "shop" => Ok(Self::Shop),
            _ => Err(format!("unknown decision fork category: {value}")),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DecisionForkOption {
    pub action: RunActionRef,
    pub is_skip: bool,
    pub label: String,
    pub action_index: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DecisionForkGroup {
    pub category: DecisionForkCategory,
    pub slot: String,
    pub options: Vec<DecisionForkOption>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PairingMode {
    ChosenVsAlternatives(usize),
    TakeVsSkip,
    AllPairs,
    Explicit(Vec<(usize, usize)>),
}

fn card_label(run: &Run, copy: &str) -> String {
    run.items
        .catalog
        .card_in_state(&run.items.state, copy)
        .map(|card| crate::trace::localized_name(&card.key))
        .unwrap_or_else(|_| crate::trace::localized_name(copy))
}

/// Finds mutually exclusive public action groups at the current decision.
pub fn discover_forks(
    run: &Run,
    cache: &StaticObservationCache,
) -> Result<Vec<DecisionForkGroup>, String> {
    let pairs = match runner::strategic_action_pairs(run, cache)? {
        runner::StrategicActions::Choices(p) => p,
        _ => return Ok(Vec::new()),
    };
    let pending = run.items.pending.as_ref();
    let mut groups: BTreeMap<(DecisionForkCategory, String), Vec<DecisionForkOption>> =
        BTreeMap::new();
    let mut add = |cat, slot: String, r: &RunActionRef, skip, action_index, label: String| {
        groups
            .entry((cat, slot))
            .or_default()
            .push(DecisionForkOption {
                action: r.clone(),
                is_skip: skip,
                label,
                action_index,
            })
    };
    for (action_index, pair) in pairs.into_iter().enumerate() {
        let a = &pair.engine_action;
        let action_label = match a {
            RunAction::Smith(card) => format!("Smith {}", card_label(run, card)),
            RunAction::EnterRoom(room) => format!("Enter {}", crate::trace::format_label(room)),
            RunAction::IgnorePath(_, room) => {
                format!("Ignore path to {}", crate::trace::format_label(room))
            }
            RunAction::Shop(crate::merchant::ShopAction::ShopRemove(card)) => {
                format!("Remove {}", card_label(run, card))
            }
            RunAction::Shop(crate::merchant::ShopAction::BuyShopItem(i)) => {
                format!("Buy shop item {}", i + 1)
            }
            RunAction::Shop(crate::merchant::ShopAction::DiscardShopPotion(i)) => {
                format!("Discard potion {}", i + 1)
            }
            RunAction::Shop(crate::merchant::ShopAction::CloseShop) => "Close shop".into(),
            RunAction::Item(RunItemAction::JumpRoom(room)) => {
                format!("Jump to {}", crate::trace::format_label(room))
            }
            RunAction::Item(RunItemAction::BuyItem) => "Buy item".into(),
            RunAction::Item(RunItemAction::SkipItemPurchase) => "Skip purchase".into(),
            RunAction::Reward(RewardAction::SkipReward(kind)) => {
                format!("Skip {} reward", crate::trace::format_label(kind.as_str()))
            }
            RunAction::Reward(RewardAction::ClaimReward(kind, _)) => {
                format!("Claim {} reward", crate::trace::format_label(kind.as_str()))
            }
            RunAction::Reward(RewardAction::ClaimBonusPotion(i)) => {
                format!("Take bonus potion {}", i + 1)
            }
            RunAction::Reward(RewardAction::SkipBonusPotion(i)) => {
                format!("Skip bonus potion {}", i + 1)
            }
            RunAction::Reward(RewardAction::DiscardForReward(i)) => {
                format!("Discard potion {}", i + 1)
            }
            RunAction::ClaimSapphire => "Claim sapphire".into(),
            RunAction::Item(RunItemAction::ClaimRunReward(i)) => run
                .items
                .pending
                .as_ref()
                .and_then(|pending| match pending {
                    RunItemPending::Pack { cards, .. } => {
                        cards.get(*i).and_then(|item| match item {
                            crate::run_items::RunOfferItem::Card(card) => {
                                Some(format!("Claim {}", crate::trace::localized_name(&card.key)))
                            }
                            _ => None,
                        })
                    }
                    _ => None,
                })
                .unwrap_or_else(|| format!("Claim pack card {}", i + 1)),
            RunAction::Item(RunItemAction::SkipRunReward) => "Skip pack".into(),
            RunAction::Item(RunItemAction::ChooseRunCards(cards)) if cards.is_empty() => {
                "Skip upgrade".into()
            }
            RunAction::Item(RunItemAction::ChooseRunCards(cards)) => {
                format!("Upgrade {}", card_label(run, &cards[0]))
            }
            RunAction::Rest => "Rest".into(),
            RunAction::Recall => "Recall".into(),
            _ => crate::trace::format_label(&format!("{a:?}")),
        };
        let mut add = |cat, slot: String, r: &RunActionRef, skip| {
            add(cat, slot, r, skip, action_index, action_label.clone())
        };
        match a {
            RunAction::Reward(RewardAction::ClaimReward(RewardKind::Upgrade, claim)) => add(
                DecisionForkCategory::Upgrade,
                "reward:upgrade".into(),
                &pair.public_ref,
                matches!(claim, crate::run_rewards::RewardClaim::Item(RunItemAction::ChooseRunCards(cards)) if cards.is_empty()),
            ),
            RunAction::Reward(RewardAction::ClaimReward(kind, _)) => add(
                DecisionForkCategory::Reward,
                format!("reward:{}", kind.as_str()),
                &pair.public_ref,
                false,
            ),
            RunAction::Reward(RewardAction::SkipReward(RewardKind::Upgrade)) => add(
                DecisionForkCategory::Upgrade,
                "reward:upgrade".into(),
                &pair.public_ref,
                true,
            ),
            RunAction::Reward(RewardAction::SkipReward(kind)) => add(
                DecisionForkCategory::Reward,
                format!("reward:{}", kind.as_str()),
                &pair.public_ref,
                true,
            ),
            RunAction::Reward(RewardAction::ClaimBonusPotion(i)) => add(
                DecisionForkCategory::Reward,
                format!("bonus_potion:{i}"),
                &pair.public_ref,
                false,
            ),
            RunAction::Reward(RewardAction::DiscardForReward(_)) => add(
                DecisionForkCategory::Reward,
                "reward:potion".into(),
                &pair.public_ref,
                false,
            ),
            RunAction::ClaimSapphire => add(
                DecisionForkCategory::Reward,
                "reward:relic".into(),
                &pair.public_ref,
                false,
            ),
            RunAction::Reward(RewardAction::SkipBonusPotion(i)) => add(
                DecisionForkCategory::Reward,
                format!("bonus_potion:{i}"),
                &pair.public_ref,
                true,
            ),
            RunAction::Item(RunItemAction::ClaimRunReward(i))
                if matches!(pending, Some(RunItemPending::Pack { .. })) =>
            {
                add(
                    DecisionForkCategory::Reward,
                    "run_pack".into(),
                    &pair.public_ref,
                    false,
                )
            }
            RunAction::Item(RunItemAction::SkipRunReward)
                if matches!(pending, Some(RunItemPending::Pack { .. })) =>
            {
                add(
                    DecisionForkCategory::Reward,
                    "run_pack".into(),
                    &pair.public_ref,
                    true,
                )
            }
            RunAction::Item(RunItemAction::ChooseRunCards(cards))
                if matches!(
                    pending,
                    Some(RunItemPending::Cards {
                        op: RunOfferCardOp::UpgradeCards,
                        ..
                    })
                ) =>
            {
                add(
                    DecisionForkCategory::Upgrade,
                    "run_upgrade".into(),
                    &pair.public_ref,
                    cards.is_empty(),
                )
            }
            RunAction::Item(RunItemAction::ChooseRunCards(cards))
                if run.rewards.revealed.contains_key(&RewardKind::Upgrade) =>
            {
                add(
                    DecisionForkCategory::Upgrade,
                    "reward:upgrade".into(),
                    &pair.public_ref,
                    cards.is_empty(),
                )
            }
            RunAction::Smith(_) => add(
                DecisionForkCategory::Upgrade,
                "campfire".into(),
                &pair.public_ref,
                false,
            ),
            RunAction::Rest | RunAction::Recall => add(
                DecisionForkCategory::Upgrade,
                "campfire".into(),
                &pair.public_ref,
                true,
            ),
            RunAction::EnterRoom(_) | RunAction::IgnorePath(_, _)
                if run.phase == RunPhase::Travel =>
            {
                add(
                    DecisionForkCategory::Route,
                    "map".into(),
                    &pair.public_ref,
                    false,
                )
            }
            RunAction::Item(RunItemAction::JumpRoom(_))
                if matches!(pending, Some(RunItemPending::Rooms { .. })) =>
            {
                add(
                    DecisionForkCategory::Route,
                    "room_jump".into(),
                    &pair.public_ref,
                    false,
                )
            }
            RunAction::Shop(crate::merchant::ShopAction::CloseShop)
                if run.shop.as_ref().is_some_and(|s| !s.closing) =>
            {
                add(
                    DecisionForkCategory::Shop,
                    "merchant".into(),
                    &pair.public_ref,
                    true,
                )
            }
            RunAction::Shop(
                crate::merchant::ShopAction::BuyShopItem(_)
                | crate::merchant::ShopAction::ShopRemove(_)
                | crate::merchant::ShopAction::DiscardShopPotion(_),
            ) if run.shop.as_ref().is_some_and(|s| !s.closing) => add(
                DecisionForkCategory::Shop,
                "merchant".into(),
                &pair.public_ref,
                false,
            ),
            RunAction::Item(RunItemAction::BuyItem)
                if matches!(pending, Some(RunItemPending::Purchase { .. })) =>
            {
                add(
                    DecisionForkCategory::Shop,
                    "courier".into(),
                    &pair.public_ref,
                    false,
                )
            }
            RunAction::Item(RunItemAction::SkipItemPurchase)
                if matches!(pending, Some(RunItemPending::Purchase { .. })) =>
            {
                add(
                    DecisionForkCategory::Shop,
                    "courier".into(),
                    &pair.public_ref,
                    true,
                )
            }
            _ => {}
        }
    }
    Ok(groups
        .into_iter()
        .filter(|(_, v)| v.len() >= 2)
        .map(|((category, slot), options)| DecisionForkGroup {
            category,
            slot,
            options,
        })
        .collect())
}

pub fn pair_indices(
    group: &DecisionForkGroup,
    mode: &PairingMode,
) -> Result<Vec<(usize, usize)>, String> {
    let n = group.options.len();
    let pairs = match mode {
        PairingMode::ChosenVsAlternatives(i) => {
            if *i >= n {
                return Err("chosen index out of range".into());
            }
            (0..n).filter(|j| j != i).map(|j| (*i, j)).collect()
        }
        PairingMode::TakeVsSkip => {
            let mut p = Vec::new();
            for (i, a) in group.options.iter().enumerate() {
                if !a.is_skip {
                    for (j, b) in group.options.iter().enumerate() {
                        if b.is_skip {
                            p.push((i, j));
                        }
                    }
                }
            }
            p
        }
        PairingMode::AllPairs => (0..n)
            .flat_map(|i| (i + 1..n).map(move |j| (i, j)))
            .collect(),
        PairingMode::Explicit(p) => {
            for &(a, b) in p {
                if a >= n || b >= n || a == b {
                    return Err("explicit pairs require distinct in-range indices".into());
                }
            }
            p.clone()
        }
    };
    Ok(pairs)
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BranchOutcome {
    pub status: String,
    pub won: bool,
    pub floors: usize,
    pub boss_clears: usize,
    pub progress: f64,
    pub floors_after_fork: usize,
    pub boss_clears_after_fork: usize,
    pub progress_after_fork: f64,
    pub hp: i64,
    pub max_hp: i64,
    pub gold: i64,
    pub deck_size: usize,
    pub combats: usize,
    pub combat_wins: usize,
    pub steps: usize,
    pub horizon_reached: bool,
    pub diagnostics: crate::runner::RolloutDiagnostics,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PairedDelta {
    pub progress_delta: f64,
    pub win_delta: f64,
    pub floors_delta: f64,
    pub boss_clears_delta: f64,
    pub hp_delta: f64,
    pub combat_wins_delta: f64,
    pub comparison: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ForkPairResult {
    pub indices: (usize, usize),
    pub replicates: Vec<(BranchOutcome, BranchOutcome, PairedDelta)>,
    pub mean: PairedDelta,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ForkEvaluation {
    pub pairs: Vec<ForkPairResult>,
    pub evaluated_branch_rollouts: usize,
}

/// Evaluates requested pairs using one coupled seed and one memoized rollout per action and replicate.
pub fn evaluate_fork<D: CampaignDriver>(
    run: &Run,
    progress: CampaignProgress,
    group: &DecisionForkGroup,
    pairs: &[(usize, usize)],
    replicates: usize,
    seed: u64,
    driver: &mut D,
    runner_config: &RunnerConfig,
    continuation: ContinuationConfig,
) -> Result<ForkEvaluation, String> {
    if replicates == 0 {
        return Err("replicates must be at least one".into());
    }
    for &(a, b) in pairs {
        if a >= group.options.len() || b >= group.options.len() || a == b {
            return Err("pair indices must be distinct and in range".into());
        }
    }
    let mut result = ForkEvaluation {
        pairs: Vec::new(),
        evaluated_branch_rollouts: 0,
    };
    let empty_cache = StaticObservationCache::new();
    if let Some(catalog) = run.catalog.as_deref() {
        let _ = StaticObservationCache::init_global(catalog)?;
    }
    let cache = StaticObservationCache::global().unwrap_or(&empty_cache);
    let mut memo = (0..replicates)
        .map(|_| BTreeMap::<usize, BranchOutcome>::new())
        .collect::<Vec<_>>();
    for &(a, b) in pairs {
        let mut rows = Vec::new();
        for r in 0..replicates {
            let coupling_seed = seed.wrapping_add((r as u64).wrapping_mul(0x9e3779b97f4a7c15));
            for index in [a, b] {
                if !memo[r].contains_key(&index) {
                    let mut fork_run = run.clone();
                    let mut coupled = prepare_coupled_fork_run(&mut fork_run, coupling_seed)?;
                    // Re-resolve only through the public reference to its legal canonical engine pair.
                    let actions = runner::strategic_action_pairs(&fork_run, &cache)?;
                    let choices = match actions {
                        runner::StrategicActions::Choices(v) => v,
                        _ => return Err("fork no longer has strategic choices".into()),
                    };
                    let target = choices
                        .iter()
                        .find(|p| p.public_ref == group.options[index].action)
                        .ok_or("fork action unavailable after coupling preparation")?;
                    let first = target.engine_action.clone();
                    let out = runner::run_campaign_continuation(
                        fork_run,
                        progress.clone(),
                        Some(first),
                        &mut coupled,
                        driver,
                        runner_config,
                        continuation,
                    )?;
                    let c = &out.campaign;
                    let course = runner::course_floors(run)?;
                    let boss = progress.defeated_bosses.len() + out.boss_clears_after_fork;
                    let actor = match &c.final_run.combat {
                        Some(combat) => combat.state.actor(&combat.player)?,
                        None => c.final_run.items.state.actor(&c.final_run.items.owner)?,
                    };
                    let outcome = BranchOutcome {
                        status: c.status.as_str().into(),
                        won: c.won,
                        floors: c.floors,
                        boss_clears: boss,
                        progress: runner::campaign_value(c.floors, boss, c.won, course)[0],
                        floors_after_fork: out.floors_after_fork,
                        boss_clears_after_fork: out.boss_clears_after_fork,
                        progress_after_fork: runner::progress(
                            out.floors_after_fork,
                            out.boss_clears_after_fork,
                            course,
                        ),
                        hp: actor.hp,
                        max_hp: actor.max_hp,
                        gold: actor.gold,
                        deck_size: c.final_run.items.deck.len(),
                        combats: c.combats.len(),
                        combat_wins: c.combats.iter().filter(|c| c.outcome.won).count(),
                        steps: c.steps,
                        horizon_reached: out.horizon_reached,
                        diagnostics: c.diagnostics,
                    };
                    memo[r].insert(index, outcome);
                    result.evaluated_branch_rollouts += 1;
                }
            }
            let left = memo[r][&a].clone();
            let right = memo[r][&b].clone();
            rows.push((left.clone(), right.clone(), delta(&left, &right)));
        }
        let mean = mean_delta(&rows);
        result.pairs.push(ForkPairResult {
            indices: (a, b),
            replicates: rows,
            mean,
        });
    }
    Ok(result)
}

fn delta(a: &BranchOutcome, b: &BranchOutcome) -> PairedDelta {
    let p = a.progress - b.progress;
    PairedDelta {
        progress_delta: p,
        win_delta: f64::from(a.won) - f64::from(b.won),
        floors_delta: a.floors as f64 - b.floors as f64,
        boss_clears_delta: a.boss_clears as f64 - b.boss_clears as f64,
        hp_delta: (a.hp - b.hp) as f64,
        combat_wins_delta: a.combat_wins as f64 - b.combat_wins as f64,
        comparison: if p > 0.0 {
            "better"
        } else if p < 0.0 {
            "worse"
        } else {
            "tied"
        }
        .into(),
    }
}
fn mean_delta(rows: &[(BranchOutcome, BranchOutcome, PairedDelta)]) -> PairedDelta {
    let n = rows.len() as f64;
    if n == 0.0 {
        return PairedDelta {
            progress_delta: 0.0,
            win_delta: 0.0,
            floors_delta: 0.0,
            boss_clears_delta: 0.0,
            hp_delta: 0.0,
            combat_wins_delta: 0.0,
            comparison: "tied".into(),
        };
    };
    let mut d = PairedDelta {
        progress_delta: 0.0,
        win_delta: 0.0,
        floors_delta: 0.0,
        boss_clears_delta: 0.0,
        hp_delta: 0.0,
        combat_wins_delta: 0.0,
        comparison: "tied".into(),
    };
    for (_, _, x) in rows {
        d.progress_delta += x.progress_delta / n;
        d.win_delta += x.win_delta / n;
        d.floors_delta += x.floors_delta / n;
        d.boss_clears_delta += x.boss_clears_delta / n;
        d.hp_delta += x.hp_delta / n;
        d.combat_wins_delta += x.combat_wins_delta / n;
    }
    d.comparison = if d.progress_delta > 0.0 {
        "better"
    } else if d.progress_delta < 0.0 {
        "worse"
    } else {
        "tied"
    }
    .into();
    d
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairing_modes_validate_and_emit_unordered_pairs() {
        let group = DecisionForkGroup {
            category: DecisionForkCategory::Reward,
            slot: "normal".into(),
            options: (0..4)
                .map(|i| DecisionForkOption {
                    action: RunActionRef::EndRun,
                    is_skip: i == 3,
                    label: format!("option {i}"),
                    action_index: i,
                })
                .collect(),
        };
        assert_eq!(
            pair_indices(&group, &PairingMode::AllPairs).unwrap().len(),
            6
        );
        assert_eq!(
            pair_indices(&group, &PairingMode::TakeVsSkip).unwrap(),
            vec![(0, 3), (1, 3), (2, 3)]
        );
        assert_eq!(
            pair_indices(&group, &PairingMode::ChosenVsAlternatives(2)).unwrap(),
            vec![(2, 0), (2, 1), (2, 3)]
        );
        assert_eq!(
            pair_indices(&group, &PairingMode::Explicit(vec![(3, 1), (0, 2)])).unwrap(),
            vec![(3, 1), (0, 2)]
        );
        assert!(pair_indices(&group, &PairingMode::ChosenVsAlternatives(4)).is_err());
        assert!(pair_indices(&group, &PairingMode::Explicit(vec![(1, 1)])).is_err());
        assert!(pair_indices(&group, &PairingMode::Explicit(vec![(0, 4)])).is_err());
    }

    #[test]
    fn category_names_round_trip() {
        for category in [
            DecisionForkCategory::Reward,
            DecisionForkCategory::Upgrade,
            DecisionForkCategory::Route,
            DecisionForkCategory::Shop,
        ] {
            assert_eq!(
                DecisionForkCategory::from_str(category.as_str()),
                Ok(category)
            );
        }
        assert!(DecisionForkCategory::from_str("unknown").is_err());
    }

    #[test]
    fn fractional_means_preserve_precision() {
        let outcome = |progress, hp| BranchOutcome {
            status: "active".into(),
            won: false,
            floors: 0,
            boss_clears: 0,
            progress,
            floors_after_fork: 0,
            boss_clears_after_fork: 0,
            progress_after_fork: progress,
            hp,
            max_hp: 80,
            gold: 0,
            deck_size: 10,
            combats: 0,
            combat_wins: 0,
            steps: 0,
            horizon_reached: false,
            diagnostics: crate::runner::RolloutDiagnostics {
                status: crate::runner::RunStatus::DecisionLimit,
                run_phase: RunPhase::Travel,
                combat_phase: None,
                tactical: crate::runner::TacticalDecisionCounts::default(),
                strategic: crate::runner::StrategicDecisionCounts::default(),
            },
        };
        let rows = vec![
            (
                outcome(1.0, 20),
                outcome(0.0, 10),
                delta(&outcome(1.0, 20), &outcome(0.0, 10)),
            ),
            (
                outcome(0.0, 12),
                outcome(1.0, 8),
                delta(&outcome(0.0, 12), &outcome(1.0, 8)),
            ),
        ];
        let mean = mean_delta(&rows);
        assert_eq!(mean.progress_delta, 0.0);
        assert_eq!(mean.hp_delta, 7.0);
    }

    #[test]
    fn zero_campaign_model_uses_both_vocabularies() {
        assert!(crate::nn::CampaignModel::zero(4, 2, 0).is_ok());
    }
}
