//! Paired, coupled counterfactual evaluation of public Strategic choices.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::campaign_self_play::{default_potion_pool, CampaignModelDriver};
use crate::catalog::BoardGameCatalog;
use crate::coupled_rng::prepare_coupled_fork_run;
use crate::model_observation::{RunActionRef, StaticObservationCache};
use crate::nn::CampaignModel;
use crate::policy::{PolicyMode, PolicySelection};
use crate::rng::Rng;
use crate::rollout::{campaign_case, CharacterSelection};
use crate::run::{Run, RunAction, RunPhase};
use crate::run_items::{RunItemAction, RunItemPending, RunOfferCardOp};
use crate::run_rewards::{RewardAction, RewardKind};
use crate::runner::{self, CampaignDriver, CampaignProgress, ContinuationConfig, RunnerConfig};
use crate::runner::{StrategicFrame, DEFAULT_COMBAT_LIMIT, DEFAULT_DECISION_LIMIT};
use crate::search::{SearchConfig, SearchGuideOutput};
use crate::subsystems::PotionInventoryOps;
use crate::types::Combat;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DecisionForkCategory {
    Reward,
    Upgrade,
    Route,
    Shop,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ForkPairingStrategy {
    ChosenVsAlternatives,
    TakeVsSkip,
    AllPairs,
}

impl ForkPairingStrategy {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::ChosenVsAlternatives => "chosen_vs_alternatives",
            Self::TakeVsSkip => "take_vs_skip",
            Self::AllPairs => "all_pairs",
        }
    }
    pub fn from_str(s: &str) -> Result<Self, String> {
        match s {
            "chosen_vs_alternatives" => Ok(Self::ChosenVsAlternatives),
            "take_vs_skip" => Ok(Self::TakeVsSkip),
            "all_pairs" => Ok(Self::AllPairs),
            _ => Err(format!("unknown fork pairing strategy: {s}")),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ForkEvalConfig {
    pub categories: Vec<DecisionForkCategory>,
    pub pairing: ForkPairingStrategy,
    pub replicates: usize,
    pub max_forks_per_run: Option<usize>,
    pub max_forks_per_category_per_run: Option<usize>,
    pub simulations: usize,
    pub depth: usize,
    pub exploration: f64,
    #[serde(with = "tactical_mode_serde")]
    pub tactical_mode: crate::runner::ContinuationTacticalMode,
    pub max_decisions: usize,
    pub combat_limit: usize,
    pub max_floors_after_fork: Option<usize>,
}

mod tactical_mode_serde {
    use crate::runner::ContinuationTacticalMode;
    use serde::{Deserialize, Deserializer, Serializer};
    pub fn serialize<S: Serializer>(v: &ContinuationTacticalMode, s: S) -> Result<S::Ok, S::Error> {
        s.serialize_str(match v {
            ContinuationTacticalMode::Search => "search",
            ContinuationTacticalMode::GreedyPreview => "greedy_preview",
        })
    }
    pub fn deserialize<'de, D: Deserializer<'de>>(
        d: D,
    ) -> Result<ContinuationTacticalMode, D::Error> {
        match String::deserialize(d)?.as_str() {
            "search" => Ok(ContinuationTacticalMode::Search),
            "greedy_preview" => Ok(ContinuationTacticalMode::GreedyPreview),
            _ => Err(serde::de::Error::custom(
                "unknown continuation tactical mode",
            )),
        }
    }
}

impl Default for ForkEvalConfig {
    fn default() -> Self {
        Self {
            categories: vec![
                DecisionForkCategory::Reward,
                DecisionForkCategory::Upgrade,
                DecisionForkCategory::Route,
                DecisionForkCategory::Shop,
            ],
            pairing: ForkPairingStrategy::ChosenVsAlternatives,
            replicates: 1,
            max_forks_per_run: None,
            max_forks_per_category_per_run: None,
            simulations: 32,
            depth: crate::search::DEFAULT_SEARCH_DEPTH,
            exploration: crate::search::DEFAULT_EXPLORATION,
            tactical_mode: crate::runner::ContinuationTacticalMode::Search,
            max_decisions: DEFAULT_DECISION_LIMIT,
            combat_limit: DEFAULT_COMBAT_LIMIT,
            max_floors_after_fork: None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct CampaignForkCase {
    pub seed: i64,
    pub character: CharacterSelection,
    pub ascension: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct EvaluatedDecisionFork {
    pub seed: i64,
    pub character: String,
    pub ascension: u8,
    pub region: String,
    pub floor: i64,
    pub decision_index: usize,
    pub category: DecisionForkCategory,
    pub slot: String,
    pub chosen_option_index: Option<usize>,
    pub options: Vec<DecisionForkOption>,
    pub evaluation: ForkEvaluation,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct ForkCategorySummary {
    pub forks: usize,
    pub distinct_seeds: usize,
    pub pairs: usize,
    pub skip_pairs: usize,
    pub evaluated_branch_rollouts: usize,
    pub mean_progress_delta: f64,
    pub mean_win_delta: f64,
    pub mean_floors_delta: f64,
    pub better_pairs: usize,
    pub worse_pairs: usize,
    pub tied_pairs: usize,
    pub mean_chosen_regret: f64,
    /// Mean signed progress delta `(non-skip minus skip)` across take-vs-skip pairs.
    pub mean_chosen_vs_skip_progress_delta: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ForkEvalReport {
    pub cases_evaluated: usize,
    pub distinct_seeds: usize,
    pub forks: Vec<EvaluatedDecisionFork>,
    pub by_category: BTreeMap<DecisionForkCategory, ForkCategorySummary>,
    pub overall: ForkCategorySummary,
}

struct ForkSnapshot {
    run: Run,
    progress: CampaignProgress,
    group: DecisionForkGroup,
    chosen: Option<usize>,
    decision_index: usize,
}
struct RecordingDriver<'a> {
    inner: CampaignModelDriver<'a>,
    config: &'a ForkEvalConfig,
    snapshots: Vec<ForkSnapshot>,
    counts: BTreeMap<DecisionForkCategory, usize>,
    decisions: usize,
}

impl CampaignDriver for RecordingDriver<'_> {
    type StrategicRecord = serde_json::Value;
    type TacticalRecord = serde_json::Value;
    fn choose_strategic(
        &mut self,
        f: &StrategicFrame,
        m: PolicyMode,
        r: &mut Rng,
        c: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        self.inner.choose_strategic(f, m, r, c)
    }
    fn on_strategic_decision(
        &mut self,
        run: &Run,
        _frame: &StrategicFrame,
        progress: &CampaignProgress,
        selection: &PolicySelection,
    ) -> Result<(), String> {
        let index = self.decisions;
        self.decisions += 1;
        if self
            .config
            .max_forks_per_run
            .is_some_and(|max| self.snapshots.len() >= max)
        {
            return Ok(());
        }
        let cache =
            StaticObservationCache::global().ok_or("static observation cache unavailable")?;
        for group in discover_forks(run, cache)? {
            if !self.config.categories.contains(&group.category)
                || self
                    .config
                    .max_forks_per_category_per_run
                    .is_some_and(|max| {
                        self.counts.get(&group.category).copied().unwrap_or(0) >= max
                    })
            {
                continue;
            }
            let chosen = group
                .options
                .iter()
                .position(|o| o.action_index == selection.index);
            if self.config.pairing == ForkPairingStrategy::ChosenVsAlternatives && chosen.is_none()
            {
                continue;
            }
            let pairs = pairing_indices(&group, self.config.pairing, chosen)?;
            if pairs.is_empty() {
                continue;
            }
            self.snapshots.push(ForkSnapshot {
                run: run.clone(),
                progress: progress.clone(),
                group,
                chosen,
                decision_index: index,
            });
            *self
                .counts
                .entry(self.snapshots.last().unwrap().group.category)
                .or_default() += 1;
            if self
                .config
                .max_forks_per_run
                .is_some_and(|max| self.snapshots.len() >= max)
            {
                break;
            }
        }
        Ok(())
    }
    fn predict_tactical_direct(
        &mut self,
        c: &Combat,
        a: &[crate::model_observation::CombatActionRef],
        p: &[crate::position::ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        self.inner.predict_tactical_direct(c, a, p, cache)
    }
    fn record_tactical_direct(
        &mut self,
        c: &Combat,
        a: &[crate::model_observation::CombatActionRef],
        p: &[crate::position::ActionPreview],
        cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        self.inner.record_tactical_direct(c, a, p, cache)
    }
}

pub fn evaluate_campaign_forks(
    catalog: std::sync::Arc<BoardGameCatalog>,
    model: &CampaignModel,
    case: CampaignForkCase,
    config: &ForkEvalConfig,
) -> Result<ForkEvalReport, String> {
    evaluate_campaigns_forks(catalog, model, &[case], config)
}

pub fn evaluate_campaigns_forks(
    catalog: std::sync::Arc<BoardGameCatalog>,
    model: &CampaignModel,
    cases: &[CampaignForkCase],
    config: &ForkEvalConfig,
) -> Result<ForkEvalReport, String> {
    if config.replicates == 0 {
        return Err("replicates must be at least one".into());
    }
    if config.categories.is_empty() {
        return Err("categories must not be empty".into());
    }
    if config.tactical_mode == crate::runner::ContinuationTacticalMode::Search
        && (config.simulations == 0 || config.depth == 0)
    {
        return Err("search tactical mode requires positive simulations and depth".into());
    }
    let _ = StaticObservationCache::init_global(&catalog)?;
    let potion_pool = default_potion_pool(&catalog)?;
    let runner_config = RunnerConfig {
        limit: config.max_decisions,
        combat_limit: config.combat_limit,
        evaluation: true,
        collect: false,
        search: SearchConfig {
            simulations: config.simulations,
            depth: config.depth,
            exploration: config.exploration,
            dirichlet_noise: false,
            ..SearchConfig::default()
        },
        potion_pool: Some(potion_pool),
    };
    let mut forks = Vec::new();
    for case in cases {
        let campaign = campaign_case(catalog.clone(), case.seed, case.character, case.ascension)?;
        let mut driver = RecordingDriver {
            inner: CampaignModelDriver::new(model),
            config,
            snapshots: Vec::new(),
            counts: BTreeMap::new(),
            decisions: 0,
        };
        let _ = runner::run_campaign_loop_with_tactical_mode(
            campaign.run,
            campaign.policy_rng,
            &mut driver,
            &runner_config,
            config.tactical_mode,
        )?;
        for snap in driver.snapshots {
            let pairs = pairing_indices(&snap.group, config.pairing, snap.chosen)?;
            let seed = fork_seed(
                case.seed,
                snap.decision_index,
                snap.group.category,
                &snap.group.slot,
            );
            let mut evaluator = CampaignModelDriver::new(model);
            let evaluation = evaluate_fork(
                &snap.run,
                snap.progress,
                &snap.group,
                &pairs,
                config.replicates,
                seed,
                &mut evaluator,
                &runner_config,
                ContinuationConfig {
                    max_floors_after_fork: config.max_floors_after_fork,
                    tactical_mode: Some(config.tactical_mode),
                    search_seed: None,
                },
            )?;
            forks.push(EvaluatedDecisionFork {
                seed: case.seed,
                character: snap
                    .run
                    .character
                    .map_or_else(String::new, |character| character.as_str().to_owned()),
                ascension: case.ascension,
                region: snap.run.region.as_str().to_owned(),
                floor: snap.run.floor,
                decision_index: snap.decision_index,
                category: snap.group.category,
                slot: snap.group.slot,
                chosen_option_index: snap.chosen,
                options: snap.group.options,
                evaluation,
            });
        }
    }
    let distinct_seeds = cases
        .iter()
        .map(|c| c.seed)
        .collect::<std::collections::BTreeSet<_>>()
        .len();
    let mut by_category = BTreeMap::new();
    for category in [
        DecisionForkCategory::Reward,
        DecisionForkCategory::Upgrade,
        DecisionForkCategory::Route,
        DecisionForkCategory::Shop,
    ] {
        let rows: Vec<_> = forks.iter().filter(|f| f.category == category).collect();
        by_category.insert(category, summarize(&rows));
    }
    let overall = summarize(&forks.iter().collect::<Vec<_>>());
    Ok(ForkEvalReport {
        cases_evaluated: cases.len(),
        distinct_seeds,
        forks,
        by_category,
        overall,
    })
}

fn pairing_indices(
    group: &DecisionForkGroup,
    pairing: ForkPairingStrategy,
    chosen: Option<usize>,
) -> Result<Vec<(usize, usize)>, String> {
    match pairing {
        ForkPairingStrategy::ChosenVsAlternatives => pair_indices(
            group,
            &PairingMode::ChosenVsAlternatives(chosen.ok_or("chosen fork option missing")?),
        ),
        ForkPairingStrategy::TakeVsSkip => pair_indices(group, &PairingMode::TakeVsSkip),
        ForkPairingStrategy::AllPairs => pair_indices(group, &PairingMode::AllPairs),
    }
}

fn fork_seed(seed: i64, decision: usize, category: DecisionForkCategory, slot: &str) -> u64 {
    let mut h = seed as u64 ^ (decision as u64).rotate_left(17);
    for b in category.as_str().bytes().chain(slot.bytes()) {
        h = (h ^ u64::from(b)).wrapping_mul(0x100000001b3);
    }
    h
}

fn summarize(forks: &[&EvaluatedDecisionFork]) -> ForkCategorySummary {
    let mut s = ForkCategorySummary {
        forks: forks.len(),
        distinct_seeds: forks
            .iter()
            .map(|f| f.seed)
            .collect::<std::collections::BTreeSet<_>>()
            .len(),
        ..ForkCategorySummary::default()
    };
    let mut progress = 0.0;
    let mut wins = 0.0;
    let mut floors = 0.0;
    let mut regret = 0.0;
    let mut regret_n = 0;
    let mut non_skip_minus_skip = 0.0;
    let mut take_skip_n = 0;
    for f in forks {
        let mut means = vec![Vec::new(); f.options.len()];
        for p in &f.evaluation.pairs {
            s.pairs += 1;
            progress += p.mean.progress_delta;
            wins += p.mean.win_delta;
            floors += p.mean.floors_delta;
            match p.mean.comparison.as_str() {
                "better" => s.better_pairs += 1,
                "worse" => s.worse_pairs += 1,
                _ => s.tied_pairs += 1,
            };
            for (a, b, _) in &p.replicates {
                means[p.indices.0].push(a.progress);
                means[p.indices.1].push(b.progress);
            }
            let (a, b) = p.indices;
            if f.options[a].is_skip != f.options[b].is_skip {
                s.skip_pairs += 1;
                non_skip_minus_skip += if f.options[a].is_skip {
                    -p.mean.progress_delta
                } else {
                    p.mean.progress_delta
                };
                take_skip_n += 1;
            }
        }
        s.evaluated_branch_rollouts += f.evaluation.evaluated_branch_rollouts;
        if let Some(chosen) = f.chosen_option_index {
            if !means[chosen].is_empty() {
                let avg = |values: &[f64]| values.iter().sum::<f64>() / values.len() as f64;
                let best = means
                    .iter()
                    .filter(|values| !values.is_empty())
                    .map(|values| avg(values))
                    .fold(f64::NEG_INFINITY, f64::max);
                regret += tie_clamp((best - avg(&means[chosen])).max(0.0));
                regret_n += 1;
            }
        }
    }
    if s.pairs > 0 {
        let n = s.pairs as f64;
        s.mean_progress_delta = tie_clamp(progress / n);
        s.mean_win_delta = wins / n;
        s.mean_floors_delta = floors / n;
    }
    if regret_n > 0 {
        s.mean_chosen_regret = tie_clamp(regret / regret_n as f64);
    }
    if take_skip_n > 0 {
        s.mean_chosen_vs_skip_progress_delta =
            Some(tie_clamp(non_skip_minus_skip / take_skip_n as f64));
    }
    s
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
    let potion_offers = if pending.is_none() {
        PotionInventoryOps::offers(&run.items.state, &run.items.owner)
    } else {
        &[]
    };
    let potion_inventory = PotionInventoryOps::get(&run.items.state, &run.items.owner);
    let potion_discards = !potion_offers.is_empty()
        && potion_inventory.items.len() >= potion_inventory.limit
        && !crate::powers::PowerOps::blocks_gain(&run.items.state, &run.items.owner, "potions");
    let mut groups: BTreeMap<(DecisionForkCategory, String), Vec<DecisionForkOption>> =
        BTreeMap::new();
    let mut offer_discards = Vec::new();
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
            RunAction::EnterRoom(room) => format!("Enter {} ({room})", room_label(run, room)),
            RunAction::IgnorePath(_, room) => {
                format!("Ignore path to {} ({room})", room_label(run, room))
            }
            RunAction::Shop(crate::merchant::ShopAction::ShopRemove(card)) => {
                format!("Remove {}", card_label(run, card))
            }
            RunAction::Shop(crate::merchant::ShopAction::BuyShopItem(i)) => run
                .shop
                .as_ref()
                .and_then(|s| s.stock.get(*i))
                .map(|o| format!("Buy {} ({} gold)", shop_item_name(&o.item), o.price))
                .unwrap_or_else(|| format!("Buy shop item {}", i + 1)),
            RunAction::Shop(crate::merchant::ShopAction::DiscardShopPotion(i)) => {
                format!("Discard potion {}", i + 1)
            }
            RunAction::Shop(crate::merchant::ShopAction::CloseShop) => "Close shop".into(),
            RunAction::Item(RunItemAction::JumpRoom(room)) => {
                format!("Jump to {} ({room})", room_label(run, room))
            }
            RunAction::Item(RunItemAction::BuyItem) => "Buy item".into(),
            RunAction::Item(RunItemAction::SkipItemPurchase) => "Skip purchase".into(),
            RunAction::Reward(RewardAction::SkipReward(kind)) => {
                format!("Skip {} reward", crate::trace::format_label(kind.as_str()))
            }
            RunAction::Reward(RewardAction::ClaimReward(kind, claim)) => {
                reward_label(run, *kind, claim)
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
            RunAction::Item(RunItemAction::Shared(
                crate::types::CombatAction::ClaimPotionOffer(i),
            )) => format!(
                "Take {}",
                potion_offers
                    .get(*i)
                    .map(|p| crate::trace::localized_name(&p.key))
                    .unwrap_or_else(|| format!("potion {}", i + 1))
            ),
            RunAction::Item(RunItemAction::Shared(
                crate::types::CombatAction::SkipPotionOffer(i),
            )) => format!(
                "Skip {}",
                potion_offers
                    .get(*i)
                    .map(|p| crate::trace::localized_name(&p.key))
                    .unwrap_or_else(|| format!("potion {}", i + 1))
            ),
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
            RunAction::Reward(RewardAction::DiscardForReward(_)) => {
                if run.rewards.revealed.contains_key(&RewardKind::Potion) {
                    add(
                        DecisionForkCategory::Reward,
                        "reward:potion".into(),
                        &pair.public_ref,
                        false,
                    );
                }
                if !run.rewards.bonus_potions.is_empty() {
                    for i in 0..run.rewards.bonus_potions.len() {
                        add(
                            DecisionForkCategory::Reward,
                            format!("bonus_potion:{i}"),
                            &pair.public_ref,
                            false,
                        );
                    }
                }
            }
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
            RunAction::Item(RunItemAction::Shared(
                crate::types::CombatAction::ClaimPotionOffer(i),
            )) if !potion_offers.is_empty() => {
                add(
                    DecisionForkCategory::Reward,
                    format!("potion_offer:{i}"),
                    &pair.public_ref,
                    false,
                );
            }
            RunAction::Item(RunItemAction::Shared(
                crate::types::CombatAction::SkipPotionOffer(i),
            )) if !potion_offers.is_empty() => {
                add(
                    DecisionForkCategory::Reward,
                    format!("potion_offer:{i}"),
                    &pair.public_ref,
                    true,
                );
            }
            RunAction::Item(RunItemAction::Shared(crate::types::CombatAction::DiscardPotion(
                _,
            ))) if potion_discards => {
                offer_discards.push((action_index, pair.public_ref.clone(), action_label.clone()));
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
    for i in 0..potion_offers.len() {
        let options = groups
            .entry((DecisionForkCategory::Reward, format!("potion_offer:{i}")))
            .or_default();
        for (action_index, action, label) in &offer_discards {
            if !options
                .iter()
                .any(|option| option.action_index == *action_index || option.action == *action)
            {
                options.push(DecisionForkOption {
                    action: action.clone(),
                    is_skip: false,
                    label: label.clone(),
                    action_index: *action_index,
                });
            }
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

fn room_label(run: &Run, key: &str) -> String {
    run.maps
        .get(&run.region)
        .and_then(|m| m.rooms.get(key))
        .map(|r| crate::trace::format_label(r.kind.as_str()))
        .unwrap_or_else(|| "Room".into())
}
fn shop_item_name(item: &crate::merchant::ShopItem) -> String {
    match item {
        crate::merchant::ShopItem::Card(c) => crate::trace::localized_name(&c.key),
        crate::merchant::ShopItem::Relic(r) => crate::trace::localized_name(&r.key),
        crate::merchant::ShopItem::Potion(p) => crate::trace::localized_name(&p.key),
    }
}
fn reward_label(run: &Run, kind: RewardKind, claim: &crate::run_rewards::RewardClaim) -> String {
    if let crate::run_rewards::RewardClaim::Item(action) = claim {
        match action {
            RunItemAction::ClaimRunReward(index) => {
                if let Some(crate::run_rewards::RevealedReward::Offer(RunItemPending::Pack {
                    cards,
                    ..
                })) = run.rewards.revealed.get(&kind)
                {
                    if let Some(item) = cards.get(*index) {
                        return match item {
                            crate::run_items::RunOfferItem::Card(card) => {
                                format!("Claim {}", crate::trace::localized_name(&card.key))
                            }
                            crate::run_items::RunOfferItem::Relic(relic) => {
                                format!("Claim {}", crate::trace::localized_name(&relic.key))
                            }
                        };
                    }
                }
            }
            RunItemAction::ChooseRunCards(cards) if cards.is_empty() => {
                return "Skip upgrade".into();
            }
            RunItemAction::ChooseRunCards(cards) => {
                if let Some(card) = cards.first() {
                    return format!("Claim {}", card_label(run, card));
                }
            }
            _ => {}
        }
    }
    match run.rewards.revealed.get(&kind) {
        Some(crate::run_rewards::RevealedReward::Potion(p)) => {
            format!("Claim {}", crate::trace::localized_name(&p.key))
        }
        Some(crate::run_rewards::RevealedReward::Offer(RunItemPending::Pack { cards, .. })) => {
            match claim {
                crate::run_rewards::RewardClaim::Item(RunItemAction::ClaimRunReward(index)) => {
                    cards.get(*index)
                }
                _ => cards.first(),
            }
            .map(|item| match item {
                crate::run_items::RunOfferItem::Card(c) => {
                    format!("Claim {}", crate::trace::localized_name(&c.key))
                }
                crate::run_items::RunOfferItem::Relic(r) => {
                    format!("Claim {}", crate::trace::localized_name(&r.key))
                }
            })
            .unwrap_or_else(|| {
                format!("Claim {} reward", crate::trace::format_label(kind.as_str()))
            })
        }
        Some(crate::run_rewards::RevealedReward::Offer(RunItemPending::Cards {
            candidates,
            ..
        })) => match claim {
            crate::run_rewards::RewardClaim::Item(RunItemAction::ChooseRunCards(cards)) => cards
                .first()
                .map(|c| format!("Claim {}", card_label(run, c))),
            _ => candidates
                .first()
                .map(|c| format!("Claim {}", card_label(run, c))),
        }
        .unwrap_or_else(|| format!("Claim {} reward", crate::trace::format_label(kind.as_str()))),
        _ => format!("Claim {} reward", crate::trace::format_label(kind.as_str())),
    }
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

const PROGRESS_TIE_EPSILON: f64 = 1e-12;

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
        let mut mean = mean_delta(&rows);
        let scale = runner::progress_scale(runner::course_floors(run)?);
        if scale > 0 {
            let units = |o: &BranchOutcome| {
                if o.won {
                    scale
                } else {
                    runner::progress_units(o.floors, o.boss_clears).min(scale)
                }
            };
            let sum_units: i128 = rows
                .iter()
                .map(|(left, right, _)| units(left) as i128 - units(right) as i128)
                .sum();
            mean.progress_delta = exact_progress_delta(sum_units, scale, rows.len());
            mean.comparison = progress_comparison(sum_units).into();
        }
        result.pairs.push(ForkPairResult {
            indices: (a, b),
            replicates: rows,
            mean,
        });
    }
    Ok(result)
}

fn exact_progress_delta(sum_units: i128, scale: usize, replicates: usize) -> f64 {
    if scale == 0 || replicates == 0 || sum_units == 0 {
        0.0
    } else {
        sum_units as f64 / (scale as f64 * replicates as f64)
    }
}

fn progress_comparison(delta: i128) -> &'static str {
    if delta > 0 {
        "better"
    } else if delta < 0 {
        "worse"
    } else {
        "tied"
    }
}

fn delta(a: &BranchOutcome, b: &BranchOutcome) -> PairedDelta {
    let p = tie_clamp(a.progress - b.progress);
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
        d.progress_delta += x.progress_delta;
        d.win_delta += x.win_delta / n;
        d.floors_delta += x.floors_delta / n;
        d.boss_clears_delta += x.boss_clears_delta / n;
        d.hp_delta += x.hp_delta / n;
        d.combat_wins_delta += x.combat_wins_delta / n;
    }
    d.progress_delta = tie_clamp(d.progress_delta / n);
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

fn tie_clamp(value: f64) -> f64 {
    if value.abs() <= PROGRESS_TIE_EPSILON {
        0.0
    } else {
        value
    }
}

#[cfg(test)]
mod progress_tie_tests {
    use super::*;

    #[test]
    fn exact_progress_aggregation_is_permutation_safe_and_keeps_one_unit_changes() {
        let scale = 38;
        let left = [34, 13, 9];
        let right = [13, 9, 34];
        let sum: i128 = left
            .iter()
            .zip(right)
            .map(|(a, b)| *a as i128 - b as i128)
            .sum();
        assert_eq!(sum, 0);
        let tied_delta = exact_progress_delta(sum, scale, left.len());
        assert_eq!(tied_delta, 0.0);
        let tied = summarize(&[&fork_with_comparison("tied", tied_delta)]);
        assert_eq!(tied.better_pairs, 0);
        assert_eq!(tied.worse_pairs, 0);
        assert_eq!(tied.tied_pairs, 1);

        let one_unit = exact_progress_delta(1, scale, 3);
        assert_eq!(one_unit, 1.0 / 114.0);
        assert_eq!(
            fork_with_comparison(progress_comparison(1), one_unit)
                .evaluation
                .pairs[0]
                .mean
                .comparison,
            "better"
        );
        assert_eq!(
            fork_with_comparison(progress_comparison(-1), -one_unit)
                .evaluation
                .pairs[0]
                .mean
                .comparison,
            "worse"
        );
        assert_eq!(tie_clamp(1.0 / 114.0), 1.0 / 114.0);
        assert_eq!(tie_clamp(-1.0 / 114.0), -1.0 / 114.0);

        let deltas = left
            .iter()
            .zip(right)
            .map(|(a, b)| {
                let p = *a as f64 / scale as f64 - b as f64 / scale as f64;
                p
            })
            .sum::<f64>()
            / 3.0;
        assert_eq!(tie_clamp(deltas), 0.0);
    }

    fn fork_with_comparison(comparison: &str, progress_delta: f64) -> EvaluatedDecisionFork {
        let option = |is_skip| DecisionForkOption {
            action: RunActionRef::Rest,
            is_skip,
            label: String::new(),
            action_index: usize::from(is_skip),
        };
        EvaluatedDecisionFork {
            seed: 1,
            character: String::new(),
            ascension: 0,
            region: String::new(),
            floor: 0,
            decision_index: 0,
            category: DecisionForkCategory::Reward,
            slot: String::new(),
            chosen_option_index: None,
            options: vec![option(false), option(true)],
            evaluation: ForkEvaluation {
                pairs: vec![ForkPairResult {
                    indices: (0, 1),
                    replicates: Vec::new(),
                    mean: PairedDelta {
                        progress_delta,
                        win_delta: 0.0,
                        floors_delta: 0.0,
                        boss_clears_delta: 0.0,
                        hp_delta: 0.0,
                        combat_wins_delta: 0.0,
                        comparison: comparison.into(),
                    },
                }],
                evaluated_branch_rollouts: 0,
            },
        }
    }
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
    fn fork_pairing_strategy_round_trips() {
        for strategy in [
            ForkPairingStrategy::ChosenVsAlternatives,
            ForkPairingStrategy::TakeVsSkip,
            ForkPairingStrategy::AllPairs,
        ] {
            assert_eq!(
                ForkPairingStrategy::from_str(strategy.as_str()),
                Ok(strategy)
            );
        }
        assert!(ForkPairingStrategy::from_str("bad").is_err());
    }

    #[test]
    fn labels_include_revealed_reward_shop_price_and_room_kind() {
        let catalog = std::sync::Arc::new(
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .unwrap(),
        );
        let mut run = campaign_case(catalog.clone(), 7, CharacterSelection::Ironclad, 0)
            .unwrap()
            .run;
        let potion = catalog.potion_physical_copies.first().unwrap();
        let potion = catalog.potion(potion).unwrap().clone();
        let name = crate::trace::localized_name(&potion.key);
        run.rewards.revealed.insert(
            RewardKind::Potion,
            crate::run_rewards::RevealedReward::Potion(potion.clone()),
        );
        assert_eq!(
            reward_label(
                &run,
                RewardKind::Potion,
                &crate::run_rewards::RewardClaim::Take
            ),
            format!("Claim {name}")
        );
        let offered = run
            .items
            .reveal_reward_cards(crate::run_items::RunItemDeckKind::Normal, 3)
            .unwrap()
            .into_iter()
            .map(|(_, item)| item)
            .collect::<Vec<_>>();
        run.rewards.revealed.insert(
            RewardKind::Normal,
            crate::run_rewards::RevealedReward::Offer(RunItemPending::Pack {
                kind: crate::run_items::RunItemDeckKind::Normal,
                cards: offered,
                sources: vec![crate::run_items::RunItemDeckKind::Normal],
                packs: 1,
                size: 3,
                minimum: 0,
                upgraded: false,
            }),
        );
        let labels = (0..3)
            .map(|index| {
                reward_label(
                    &run,
                    RewardKind::Normal,
                    &crate::run_rewards::RewardClaim::Item(RunItemAction::ClaimRunReward(index)),
                )
            })
            .collect::<Vec<_>>();
        assert_eq!(labels.len(), 3);
        assert!(labels.iter().all(|label| label.starts_with("Claim ")));
        assert!(labels.windows(2).all(|pair| pair[0] != pair[1]));
        assert_eq!(
            reward_label(
                &run,
                RewardKind::Upgrade,
                &crate::run_rewards::RewardClaim::Item(RunItemAction::ChooseRunCards(Vec::new()))
            ),
            "Skip upgrade"
        );
        assert_eq!(
            shop_item_name(&crate::merchant::ShopItem::Potion(potion.clone())),
            name
        );
        let room = run
            .maps
            .get(&run.region)
            .unwrap()
            .rooms
            .values()
            .next()
            .unwrap();
        assert_eq!(
            room_label(&run, &room.key),
            crate::trace::format_label(room.kind.as_str())
        );
        let offer = crate::merchant::ShopOffer {
            source: crate::merchant::ShopSource::Potion,
            item: crate::merchant::ShopItem::Potion(potion),
            price: 12,
        };
        run.shop = Some(crate::merchant::Merchant {
            stock: vec![offer],
            ..crate::merchant::Merchant::default()
        });
        assert_eq!(
            format!(
                "Buy {} ({} gold)",
                shop_item_name(&run.shop.as_ref().unwrap().stock[0].item),
                run.shop.as_ref().unwrap().stock[0].price
            ),
            format!("Buy {name} (12 gold)")
        );
    }

    #[test]
    fn campaign_fork_report_is_deterministic_and_serializable() {
        let catalog = std::sync::Arc::new(
            BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json"))
                .unwrap(),
        );
        let model = CampaignModel::zero(8, 2, 1).unwrap();
        let config = ForkEvalConfig {
            simulations: 0,
            depth: 1,
            tactical_mode: crate::runner::ContinuationTacticalMode::GreedyPreview,
            max_floors_after_fork: Some(2),
            max_forks_per_run: Some(3),
            ..ForkEvalConfig::default()
        };
        let cases = [
            CampaignForkCase {
                seed: 17,
                character: CharacterSelection::Ironclad,
                ascension: 0,
            },
            CampaignForkCase {
                seed: 29,
                character: CharacterSelection::Silent,
                ascension: 0,
            },
        ];
        let first = evaluate_campaigns_forks(catalog.clone(), &model, &cases, &config).unwrap();
        assert_eq!(first.cases_evaluated, cases.len());
        assert_eq!(first.distinct_seeds, 2);
        assert!(!first.forks.is_empty());
        assert!(first.forks.iter().all(|fork| {
            matches!(fork.character.as_str(), "ironclad" | "silent") && fork.region == "exordium"
        }));
        assert!(first.overall.mean_chosen_regret >= 0.0);
        assert_eq!(
            first.forks.len(),
            first.by_category.values().map(|s| s.forks).sum::<usize>()
        );
        assert_eq!(
            first.overall.pairs,
            first.by_category.values().map(|s| s.pairs).sum::<usize>()
        );
        let json = serde_json::to_string(&first).unwrap();
        let decoded: ForkEvalReport = serde_json::from_str(&json).unwrap();
        assert_eq!(decoded.cases_evaluated, first.cases_evaluated);
        assert_eq!(decoded.distinct_seeds, first.distinct_seeds);
        assert_eq!(decoded.forks.len(), first.forks.len());
        assert_eq!(decoded.by_category.len(), first.by_category.len());
        let second = evaluate_campaigns_forks(catalog, &model, &cases, &config).unwrap();
        assert_eq!(first, second);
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
