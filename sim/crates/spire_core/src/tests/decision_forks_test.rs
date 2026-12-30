use std::sync::Arc;

use crate::campaign_self_play::default_potion_pool;
use crate::catalog::BoardGameCatalog;
use crate::decision_forks::{
    discover_forks, evaluate_fork, pair_indices, DecisionForkCategory, PairingMode,
};
use crate::merchant::Merchant;
use crate::model_observation::StaticObservationCache;
use crate::run::{BoardGameOptions, Run, RunPhase};
use crate::run_decks::Character;
use crate::run_items::{
    PurchaseItem, RunItemDeckKind, RunItemPending, RunOfferCardOp, RunOfferItem,
};
use crate::run_map::RoomKind;
use crate::run_rewards::{RevealedReward, RewardKind, RunRewards};
use crate::runner::{CampaignProgress, ContinuationConfig, ContinuationTacticalMode, RunnerConfig};
use crate::search::SearchConfig;
use crate::subsystems::PotionInventoryOps;
use crate::types::PotionInventory;
use crate::{campaign_self_play::CampaignModelDriver, nn::CampaignModel};

fn catalog() -> Arc<BoardGameCatalog> {
    let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .join("data/board_game_catalog.json");
    Arc::new(BoardGameCatalog::from_json(&std::fs::read_to_string(path).unwrap()).unwrap())
}

fn run(cat: &Arc<BoardGameCatalog>, seed: i64) -> Run {
    let _ = StaticObservationCache::init_global(cat);
    Run::board_game_seeded(
        cat.clone(),
        Character::Ironclad,
        BoardGameOptions {
            seed,
            neow: Some(false),
            ..Default::default()
        },
    )
    .unwrap()
}

fn group<'a>(
    groups: &'a [crate::decision_forks::DecisionForkGroup],
    category: DecisionForkCategory,
    slot: &str,
) -> &'a crate::decision_forks::DecisionForkGroup {
    groups
        .iter()
        .find(|g| g.category == category && g.slot == slot)
        .unwrap_or_else(|| panic!("missing {category:?}/{slot}: {groups:?}"))
}

#[test]
fn discovers_reward_upgrade_and_route_forks_with_skip_labels() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();
    let mut reward_run = run(&cat, 1091);
    // Enter a real map room, then expose a revealed normal pack as a post-combat choice.
    let entry = reward_run
        .legal_actions()
        .unwrap()
        .into_iter()
        .next()
        .unwrap();
    reward_run = reward_run.step(&entry).unwrap();
    reward_run.phase = RunPhase::Room;
    reward_run.rewards = RunRewards::default();
    let card = cat.card("BGClothesline").unwrap().clone();
    reward_run.rewards.revealed.insert(
        RewardKind::Normal,
        RevealedReward::Offer(RunItemPending::Pack {
            kind: RunItemDeckKind::Normal,
            cards: vec![
                RunOfferItem::Card(card),
                RunOfferItem::Card(cat.card("BGBash").unwrap().clone()),
                RunOfferItem::Card(cat.card("BGHeadbutt").unwrap().clone()),
            ],
            sources: vec![RunItemDeckKind::Normal; 3],
            packs: 1,
            size: 1,
            minimum: 0,
            upgraded: false,
        }),
    );
    let potion = cat.potions.values().next().unwrap().clone();
    reward_run
        .rewards
        .revealed
        .insert(RewardKind::Potion, RevealedReward::Potion(potion));
    let rewards = discover_forks(&reward_run, cache).unwrap();
    let normal = group(&rewards, DecisionForkCategory::Reward, "reward:normal");
    let potion_group = group(&rewards, DecisionForkCategory::Reward, "reward:potion");
    assert_eq!(normal.options.len(), 4);
    assert_eq!(potion_group.options.len(), 2);
    assert!(normal.options.iter().all(|o| !o.label.contains("Potion")));
    assert!(potion_group
        .options
        .iter()
        .all(|o| o.label.contains("Potion")));
    assert_eq!(normal.options.len(), 4);
    assert!(normal
        .options
        .iter()
        .any(|o| o.is_skip && o.label.to_lowercase().contains("skip")));
    assert!(normal
        .options
        .iter()
        .any(|o| !o.is_skip && o.label.contains("Clothesline")));

    // The real route phase is reached after finishing an entered room; select a node with branches.
    let mut route_run = run(&cat, 1092);
    let action = route_run.legal_actions().unwrap()[0].clone();
    route_run = route_run.step(&action).unwrap();
    route_run.phase = RunPhase::Travel;
    let map = route_run.maps.get(&route_run.region).unwrap();
    route_run.position = Some(
        map.rooms
            .values()
            .find(|r| map.exits(&r.key).len() >= 2)
            .unwrap()
            .key
            .clone(),
    );
    let routes = discover_forks(&route_run, cache).unwrap();
    let route = group(&routes, DecisionForkCategory::Route, "map");
    assert!(route.options.len() >= 2);
    assert!(route.options.iter().all(|o| o.label.contains('(')));
}

#[test]
fn discovers_upgrade_campfire_reward_and_run_item_forks_and_shop_skips() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();

    let mut campfire = run(&cat, 1094);
    let map = campfire.maps.get(&campfire.region).unwrap();
    campfire.position = Some(
        map.rooms
            .values()
            .find(|room| room.kind == RoomKind::Campfire)
            .unwrap()
            .key
            .clone(),
    );
    campfire.phase = RunPhase::Room;
    let campfire_forks = discover_forks(&campfire, cache).unwrap();
    let campfire_group = group(&campfire_forks, DecisionForkCategory::Upgrade, "campfire");
    assert!(campfire_group
        .options
        .iter()
        .any(|o| !o.is_skip && o.label.contains("Smith Bash")));
    assert!(campfire_group
        .options
        .iter()
        .any(|o| o.is_skip && o.label == "Rest"));

    let mut upgrade_reward = campfire.clone();
    upgrade_reward.rewards = RunRewards::default();
    let copy = upgrade_reward.items.deck[0].clone();
    upgrade_reward.rewards.revealed.insert(
        RewardKind::Upgrade,
        RevealedReward::Offer(RunItemPending::Cards {
            op: RunOfferCardOp::UpgradeCards,
            candidates: vec![copy],
            minimum: 0,
            maximum: 1,
        }),
    );
    let upgrade_forks = discover_forks(&upgrade_reward, cache).unwrap();
    let reward_upgrade = group(
        &upgrade_forks,
        DecisionForkCategory::Upgrade,
        "reward:upgrade",
    );
    assert!(reward_upgrade.options.iter().any(|o| !o.is_skip));
    assert!(reward_upgrade.options.iter().any(|o| o.is_skip));

    let mut pending_upgrade = campfire.clone();
    pending_upgrade.rewards = RunRewards::default();
    pending_upgrade.items.pending = Some(RunItemPending::Cards {
        op: RunOfferCardOp::UpgradeCards,
        candidates: vec![pending_upgrade.items.deck[0].clone()],
        minimum: 0,
        maximum: 1,
    });
    let pending_forks = discover_forks(&pending_upgrade, cache).unwrap();
    let run_upgrade = group(&pending_forks, DecisionForkCategory::Upgrade, "run_upgrade");
    assert!(run_upgrade.options.iter().any(|o| !o.is_skip));
    assert!(run_upgrade.options.iter().any(|o| o.is_skip));

    let mut shop_run = run(&cat, 1095);
    shop_run
        .items
        .state
        .actor_mut(&shop_run.items.owner)
        .unwrap()
        .gold = 70;
    let (shop, items) = Merchant::open(shop_run.items, true).unwrap();
    shop_run.items = items;
    shop_run.shop = Some(shop);
    let merchant_forks = discover_forks(&shop_run, cache).unwrap();
    let merchant_group = group(&merchant_forks, DecisionForkCategory::Shop, "merchant");
    assert!(merchant_group
        .options
        .iter()
        .any(|o| !o.is_skip && o.label.starts_with("Buy ") && o.label.contains(" gold)")));
    assert!(merchant_group
        .options
        .iter()
        .any(|o| !o.is_skip && o.label.starts_with("Remove ")));
    assert!(merchant_group
        .options
        .iter()
        .any(|o| o.is_skip && o.label == "Close shop"));
    let action = shop_run
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| {
            matches!(
                a,
                crate::run::RunAction::Shop(crate::merchant::ShopAction::CloseShop)
            )
        })
        .unwrap();
    shop_run = shop_run.step(&action).unwrap();
    assert!(shop_run.shop.as_ref().unwrap().closing);
    assert!(discover_forks(&shop_run, cache)
        .unwrap()
        .iter()
        .all(|g| g.category != DecisionForkCategory::Shop));

    let mut courier = run(&cat, 1096);
    courier.items.pending = Some(RunItemPending::Purchase {
        item: PurchaseItem::Potion(cat.potions.values().next().unwrap().clone()),
    });
    let courier_forks = discover_forks(&courier, cache).unwrap();
    let courier_group = group(&courier_forks, DecisionForkCategory::Shop, "courier");
    assert!(courier_group
        .options
        .iter()
        .any(|o| !o.is_skip && o.label == "Buy item"));
    assert!(courier_group
        .options
        .iter()
        .any(|o| o.is_skip && o.label == "Skip purchase"));
}

#[test]
fn discovers_run_item_potion_offer_take_skip_and_full_inventory_discard() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();
    let potion = cat.potion("BGFire Potion").unwrap().clone();
    let mut offer_run = run(&cat, 1201);
    offer_run.items.state = PotionInventoryOps::put(
        offer_run.items.state.clone(),
        &offer_run.items.owner,
        PotionInventory::new(vec![potion.clone()], 3).unwrap(),
    )
    .unwrap();
    offer_run
        .items
        .state
        .potion_offers
        .insert(offer_run.items.owner.clone(), vec![potion.clone()]);
    let offers = discover_forks(&offer_run, cache).unwrap();
    let offer = group(&offers, DecisionForkCategory::Reward, "potion_offer:0");
    assert!(offer.options.iter().any(|o| {
        !o.is_skip
            && matches!(
                o.action,
                crate::model_observation::RunActionRef::Item(
                    crate::model_observation::RunItemActionRef::Item(
                        crate::run_items::RunItemAction::Shared(
                            crate::types::CombatAction::ClaimPotionOffer(0)
                        )
                    )
                )
            )
            && o.label.contains(&crate::trace::localized_name(&potion.key))
    }));
    assert!(offer.options.iter().any(|o| {
        o.is_skip
            && matches!(
                o.action,
                crate::model_observation::RunActionRef::Item(
                    crate::model_observation::RunItemActionRef::Item(
                        crate::run_items::RunItemAction::Shared(
                            crate::types::CombatAction::SkipPotionOffer(0)
                        )
                    )
                )
            )
    }));
    assert!(!offer.options.iter().any(|o| matches!(
        o.action,
        crate::model_observation::RunActionRef::Item(
            crate::model_observation::RunItemActionRef::Item(
                crate::run_items::RunItemAction::Shared(crate::types::CombatAction::DiscardPotion(
                    _
                ))
            )
        )
    )));

    let mut full_run = offer_run;
    full_run.items.state = PotionInventoryOps::put(
        full_run.items.state.clone(),
        &full_run.items.owner,
        PotionInventory::new(vec![potion.clone(), potion.clone(), potion], 3).unwrap(),
    )
    .unwrap();
    let full = discover_forks(&full_run, cache).unwrap();
    let offer = group(&full, DecisionForkCategory::Reward, "potion_offer:0");
    assert!(offer.options.iter().any(|o| {
        !o.is_skip
            && matches!(
                o.action,
                crate::model_observation::RunActionRef::Item(
                    crate::model_observation::RunItemActionRef::Item(
                        crate::run_items::RunItemAction::Shared(
                            crate::types::CombatAction::DiscardPotion(_)
                        )
                    )
                )
            )
    }));
    assert!(offer.options.iter().any(|o| o.is_skip));
    let mut refs = Vec::new();
    assert!(offer.options.iter().all(|o| {
        if refs.contains(&o.action) {
            false
        } else {
            refs.push(o.action.clone());
            true
        }
    }));
}

#[test]
fn discovers_full_inventory_bonus_potion_discard_vs_skip_without_regular_potion_reward() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();
    let potion = cat.potion("BGFire Potion").unwrap().clone();
    let mut run = run(&cat, 1202);
    run.items.state = PotionInventoryOps::put(
        run.items.state.clone(),
        &run.items.owner,
        PotionInventory::new(vec![potion.clone(); 3], 3).unwrap(),
    )
    .unwrap();
    run.rewards.bonus_potions.push(potion);
    let forks = discover_forks(&run, cache).unwrap();
    let bonus = group(&forks, DecisionForkCategory::Reward, "bonus_potion:0");
    assert!(bonus.options.iter().any(|o| {
        !o.is_skip
            && matches!(
                o.action,
                crate::model_observation::RunActionRef::Reward(
                    crate::model_observation::RewardActionRef::DiscardForReward(_)
                )
            )
    }));
    assert!(bonus.options.iter().any(|o| {
        o.is_skip
            && matches!(
                o.action,
                crate::model_observation::RunActionRef::Reward(
                    crate::model_observation::RewardActionRef::SkipBonusPotion(0)
                )
            )
    }));
    assert!(!forks.iter().any(|g| g.slot == "reward:potion"));
}

#[test]
fn evaluates_coupled_reward_upgrade_route_and_shop_forks() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();
    let model = CampaignModel::zero(16, 2, 1).unwrap();
    let mut driver = CampaignModelDriver::new(&model);
    let config = RunnerConfig {
        limit: 8,
        combat_limit: 8,
        evaluation: true,
        collect: false,
        search: SearchConfig {
            simulations: 2,
            depth: 1,
            dirichlet_noise: false,
            ..Default::default()
        },
        potion_pool: Some(default_potion_pool(&cat).unwrap()),
    };
    let continuation = |mode| ContinuationConfig {
        max_floors_after_fork: Some(1),
        tactical_mode: Some(mode),
        search_seed: None,
    };

    let mut reward = run(&cat, 1191);
    let enter = reward.legal_actions().unwrap()[0].clone();
    reward = reward.step(&enter).unwrap();
    reward.phase = RunPhase::Room;
    reward.position = Some(reward.maps.get(&reward.region).unwrap().start.clone());
    reward.rewards = RunRewards::default();
    reward.rewards.revealed.insert(
        RewardKind::Normal,
        RevealedReward::Offer(RunItemPending::Pack {
            kind: RunItemDeckKind::Normal,
            cards: vec![RunOfferItem::Card(
                cat.card("BGClothesline").unwrap().clone(),
            )],
            sources: vec![RunItemDeckKind::Normal],
            packs: 1,
            size: 1,
            minimum: 0,
            upgraded: false,
        }),
    );
    let reward_forks = discover_forks(&reward, cache).unwrap();
    let reward_group = group(&reward_forks, DecisionForkCategory::Reward, "reward:normal").clone();
    let reward_pair = pair_indices(&reward_group, &PairingMode::TakeVsSkip).unwrap();
    for mode in [
        ContinuationTacticalMode::GreedyPreview,
        ContinuationTacticalMode::Search,
    ] {
        let evaluation = evaluate_fork(
            &reward,
            CampaignProgress::default(),
            &reward_group,
            &reward_pair,
            1,
            991,
            &mut driver,
            &config,
            continuation(mode),
        )
        .unwrap();
        assert_eq!(evaluation.evaluated_branch_rollouts, 2);
    }

    let mut campfire = run(&cat, 1192);
    let map = campfire.maps.get(&campfire.region).unwrap();
    campfire.position = Some(
        map.rooms
            .values()
            .find(|r| r.kind == RoomKind::Campfire)
            .unwrap()
            .key
            .clone(),
    );
    campfire.phase = RunPhase::Room;
    let campfire_forks = discover_forks(&campfire, cache).unwrap();
    let campfire_group = group(&campfire_forks, DecisionForkCategory::Upgrade, "campfire").clone();
    let smith = campfire_group
        .options
        .iter()
        .position(|o| !o.is_skip)
        .unwrap();
    let rest = campfire_group
        .options
        .iter()
        .position(|o| o.is_skip)
        .unwrap();
    let upgrade_eval = evaluate_fork(
        &campfire,
        CampaignProgress::default(),
        &campfire_group,
        &[(smith, rest)],
        1,
        992,
        &mut driver,
        &config,
        continuation(ContinuationTacticalMode::GreedyPreview),
    )
    .unwrap();
    assert_eq!(upgrade_eval.evaluated_branch_rollouts, 2);

    let mut low_hp = campfire.clone();
    low_hp
        .items
        .state
        .actor_mut(&low_hp.items.owner)
        .unwrap()
        .hp = 1;
    let low_hp_forks = discover_forks(&low_hp, cache).unwrap();
    let low_hp_group = group(&low_hp_forks, DecisionForkCategory::Upgrade, "campfire").clone();
    let low_hp_smith = low_hp_group
        .options
        .iter()
        .position(|o| !o.is_skip)
        .unwrap();
    let low_hp_rest = low_hp_group.options.iter().position(|o| o.is_skip).unwrap();
    let superiority = evaluate_fork(
        &low_hp,
        CampaignProgress::default(),
        &low_hp_group,
        &[(low_hp_rest, low_hp_smith)],
        1,
        992,
        &mut driver,
        &config,
        continuation(ContinuationTacticalMode::GreedyPreview),
    )
    .unwrap();
    let delta = &superiority.pairs[0].mean;
    assert!(
        delta.hp_delta > 0.0 || delta.progress_delta > 0.0 || delta.comparison == "better",
        "expected Rest to beat Smith, got {delta:?}"
    );

    let mut route = run(&cat, 1193);
    let map = route.maps.get(&route.region).unwrap();
    route.phase = RunPhase::Travel;
    route.position = Some(
        map.rooms
            .values()
            .find(|r| map.exits(&r.key).len() >= 2)
            .unwrap()
            .key
            .clone(),
    );
    let route_forks = discover_forks(&route, cache).unwrap();
    let route_group = group(&route_forks, DecisionForkCategory::Route, "map").clone();
    let route_eval = evaluate_fork(
        &route,
        CampaignProgress::default(),
        &route_group,
        &[(0, 1)],
        1,
        993,
        &mut driver,
        &config,
        continuation(ContinuationTacticalMode::GreedyPreview),
    )
    .unwrap();
    assert_eq!(route_eval.evaluated_branch_rollouts, 2);

    let mut shop_run = run(&cat, 1194);
    shop_run
        .items
        .state
        .actor_mut(&shop_run.items.owner)
        .unwrap()
        .gold = 70;
    let (shop, items) = Merchant::open(shop_run.items, true).unwrap();
    shop_run.items = items;
    shop_run.shop = Some(shop);
    let shop_forks = discover_forks(&shop_run, cache).unwrap();
    let shop_group = group(&shop_forks, DecisionForkCategory::Shop, "merchant").clone();
    let buy = shop_group
        .options
        .iter()
        .position(|o| !o.is_skip && o.label.starts_with("Buy "))
        .unwrap();
    let close = shop_group.options.iter().position(|o| o.is_skip).unwrap();
    let shop_eval = evaluate_fork(
        &shop_run,
        CampaignProgress::default(),
        &shop_group,
        &[(buy, close)],
        1,
        994,
        &mut driver,
        &config,
        continuation(ContinuationTacticalMode::GreedyPreview),
    )
    .unwrap();
    assert_eq!(shop_eval.evaluated_branch_rollouts, 2);
}

#[test]
fn paired_evaluation_memoizes_actions_and_is_deterministic() {
    let cat = catalog();
    let _ = StaticObservationCache::init_global(&cat);
    let cache = StaticObservationCache::global().unwrap();
    let mut run = run(&cat, 1093);
    let action = run.legal_actions().unwrap()[0].clone();
    run = run.step(&action).unwrap();
    // Construct a legal reward fork, with its skipped arm included in the same action group.
    run.phase = RunPhase::Room;
    run.position = Some(run.maps.get(&run.region).unwrap().start.clone());
    run.rewards = RunRewards::default();
    let card = cat.card("BGClothesline").unwrap().clone();
    run.rewards.revealed.insert(
        RewardKind::Normal,
        RevealedReward::Offer(RunItemPending::Pack {
            kind: RunItemDeckKind::Normal,
            cards: vec![
                RunOfferItem::Card(card),
                RunOfferItem::Card(cat.card("BGBash").unwrap().clone()),
                RunOfferItem::Card(cat.card("BGHeadbutt").unwrap().clone()),
            ],
            sources: vec![RunItemDeckKind::Normal; 3],
            packs: 1,
            size: 1,
            minimum: 0,
            upgraded: false,
        }),
    );
    let _ = StaticObservationCache::init_global(&cat);
    let fork = group(
        &discover_forks(&run, cache).unwrap(),
        DecisionForkCategory::Reward,
        "reward:normal",
    )
    .clone();
    // Three offered cards plus skip make a legal four-action public fork.
    let pairs = pair_indices(&fork, &PairingMode::AllPairs).unwrap();
    let model = CampaignModel::zero(16, 2, 1).unwrap();
    let mut driver = CampaignModelDriver::new(&model);
    let config = RunnerConfig {
        limit: 8,
        combat_limit: 8,
        evaluation: true,
        collect: false,
        search: SearchConfig {
            simulations: 2,
            depth: 1,
            dirichlet_noise: false,
            ..Default::default()
        },
        ..Default::default()
    };
    let continuation = ContinuationConfig {
        max_floors_after_fork: Some(1),
        tactical_mode: Some(ContinuationTacticalMode::GreedyPreview),
        search_seed: None,
    };
    let first = evaluate_fork(
        &run,
        CampaignProgress::default(),
        &fork,
        &pairs,
        2,
        8123,
        &mut driver,
        &config,
        continuation,
    )
    .unwrap();
    let second = evaluate_fork(
        &run,
        CampaignProgress::default(),
        &fork,
        &pairs,
        2,
        8123,
        &mut driver,
        &config,
        continuation,
    )
    .unwrap();
    assert_eq!(first, second);
    assert_eq!(first.pairs.len(), 6);
    assert_eq!(first.evaluated_branch_rollouts, 8);
}
