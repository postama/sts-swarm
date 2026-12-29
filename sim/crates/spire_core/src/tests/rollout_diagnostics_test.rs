use std::sync::Arc;

use crate::ast::{Condition, Rule, StructTag, Trigger};
use crate::campaign_self_play::default_potion_pool;
use crate::catalog::{BoardGameCatalog, Power, Relic};
use crate::coupled_rng::{active_seed, CoupledRunContext};
use crate::model_observation::{CombatActionRef, RunActionRef, StaticObservationCache};
use crate::policy::{PolicyMode, PolicySelection};
use crate::position::{ActionPreview, FrameOptions};
use crate::rng::Rng;
use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
use crate::run_decks::Character;
use crate::run_items::{RunItemAction, RunItemDeckKind, RunItemPending, RunOfferItem};
use crate::run_rewards::{RevealedReward, RewardAction, RewardClaim, RewardKind, RunRewards};
use crate::runner::{
    replay_actions, run_campaign_continuation, run_campaign_loop, CampaignDriver, CampaignProgress,
    ContinuationConfig, RunStatus, RunnerConfig, StrategicFrame,
};
use crate::search::{SearchConfig, SearchGuideOutput};
use crate::types::{Combat, CombatPhase};

fn load_catalog() -> Arc<BoardGameCatalog> {
    let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .join("data")
        .join("board_game_catalog.json");
    let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
    let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse board_game_catalog.json"));
    let _ = StaticObservationCache::init_global(&cat);
    cat
}

fn settled_ironclad_run(bg: &Arc<BoardGameCatalog>, seed: i64) -> Run {
    let mut run = Run::board_game_seeded(
        Arc::clone(bg),
        Character::Ironclad,
        BoardGameOptions {
            seed,
            ascension: 0,
            ..Default::default()
        },
    )
    .unwrap();
    for _ in 0..10 {
        if run.items.settled() {
            break;
        }
        let legal = run.legal_actions().unwrap();
        run = run.step(&legal[0]).unwrap();
    }
    run
}

#[test]
fn continuation_rejects_illegal_forced_action_without_leaking_coupling() {
    let bg = load_catalog();
    let run = settled_ironclad_run(&bg, 781);
    let mut coupling = CoupledRunContext::new(91);
    let mut driver = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: false,
    };
    let config = RunnerConfig {
        limit: 10,
        ..RunnerConfig::default()
    };
    let result = run_campaign_continuation(
        run,
        CampaignProgress::default(),
        Some(RunAction::EndRun),
        &mut coupling,
        &mut driver,
        &config,
        ContinuationConfig::default(),
    );
    assert!(result.is_err());
    assert_eq!(active_seed(), None);
}

#[derive(Clone)]
struct CapturedFork {
    run: Run,
    progress: CampaignProgress,
    action: RunAction,
}

struct ForkCaptureDriver {
    captured: Option<CapturedFork>,
}

#[derive(Default)]
struct CombatObservationDriver {
    frames: Vec<(Option<i64>, Vec<String>)>,
}

impl CampaignDriver for CombatObservationDriver {
    type StrategicRecord = ();
    type TacticalRecord = ();

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        _mode: PolicyMode,
        _rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        let index = frame
            .actions
            .iter()
            .position(|a| matches!(a, RunActionRef::EnterRoom(_)))
            .unwrap_or(0);
        Ok((
            PolicySelection {
                index,
                probability: 1.0,
            },
            collect.then_some(()),
        ))
    }
    fn predict_tactical_direct(
        &mut self,
        _combat: &Combat,
        actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        Ok(SearchGuideOutput {
            policy: vec![1.0 / actions.len() as f64; actions.len()],
            value: [0.5, 0.5],
        })
    }
    fn record_tactical_direct(
        &mut self,
        combat: &Combat,
        _actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        let draw = combat
            .state
            .zones(&combat.player)?
            .draw
            .iter()
            .cloned()
            .collect();
        self.frames.push((combat.state.die.face, draw));
        Ok(())
    }
}

impl CampaignDriver for ForkCaptureDriver {
    type StrategicRecord = ();
    type TacticalRecord = ();

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        _mode: PolicyMode,
        _rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        let index = frame
            .actions
            .iter()
            .position(|a| matches!(a, RunActionRef::EnterRoom(_)))
            .unwrap_or(0);
        Ok((
            PolicySelection {
                index,
                probability: 1.0,
            },
            collect.then_some(()),
        ))
    }

    fn on_strategic_decision(
        &mut self,
        run: &Run,
        frame: &StrategicFrame,
        progress: &CampaignProgress,
        selection: &PolicySelection,
    ) -> Result<(), String> {
        if !progress.cleared.is_empty() {
            if let Some(RunActionRef::EnterRoom(room)) = frame.actions.get(selection.index) {
                self.captured = Some(CapturedFork {
                    run: run.clone(),
                    progress: progress.clone(),
                    action: RunAction::EnterRoom(room.clone()),
                });
            }
        }
        Ok(())
    }

    fn predict_tactical_direct(
        &mut self,
        _combat: &Combat,
        actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        let mut policy = vec![1e-4; actions.len()];
        if let Some(index) = actions
            .iter()
            .position(|action| matches!(action, CombatActionRef::Play(_)))
        {
            policy[index] = 0.999;
        }
        let total: f64 = policy.iter().sum();
        policy.iter_mut().for_each(|p| *p /= total);
        Ok(SearchGuideOutput {
            policy,
            value: [0.5, 0.5],
        })
    }

    fn record_tactical_direct(
        &mut self,
        _combat: &Combat,
        _actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        Ok(())
    }
}

#[test]
fn normal_rollout_captures_progress_and_continuation_preserves_it() {
    let bg = load_catalog();
    let run = settled_ironclad_run(&bg, 782);
    let mut driver = ForkCaptureDriver { captured: None };
    let config = RunnerConfig {
        limit: 100,
        combat_limit: 25,
        evaluation: true,
        potion_pool: Some(default_potion_pool(&bg).unwrap()),
        ..RunnerConfig::default()
    };
    let _ = run_campaign_loop(run, Rng::new(7), &mut driver, &config).unwrap();
    let fork = driver
        .captured
        .expect("capture a route choice after clearing a floor");
    let initial_floors = fork.progress.cleared.len();
    let initial_bosses = fork.progress.defeated_bosses.len();
    let initial_run_bosses = fork.run.bosses_defeated.max(0) as usize;
    assert_eq!(initial_bosses, initial_run_bosses);
    let mut coupling = CoupledRunContext::new(791);
    let mut continuation_driver = ForkCaptureDriver { captured: None };
    let result = run_campaign_continuation(
        fork.run,
        fork.progress,
        Some(fork.action),
        &mut coupling,
        &mut continuation_driver,
        &config,
        ContinuationConfig {
            max_floors_after_fork: Some(1),
            ..ContinuationConfig::default()
        },
    )
    .unwrap();
    assert!(result.horizon_reached);
    assert_eq!(result.floors_after_fork, 1);
    assert_eq!(result.campaign.floors, initial_floors + 1);
    assert_eq!(
        result.boss_clears_after_fork,
        (result.campaign.final_run.bosses_defeated.max(0) as usize)
            .saturating_sub(initial_run_bosses)
    );
    assert!(result.campaign.diagnostics.total_steps() == result.campaign.steps as u64);
    assert!(result.boss_clears_after_fork + initial_bosses <= result.campaign.floors);
}

fn coupled_reward_fork(
    bg: &Arc<BoardGameCatalog>,
    seed: i64,
    coupling_seed: u64,
    claim: bool,
) -> (Run, CoupledRunContext, RunAction) {
    let mut run = settled_ironclad_run(bg, seed);
    while run.phase != RunPhase::Entry {
        let action = run.legal_actions().unwrap().into_iter().next().unwrap();
        run = run.step(&action).unwrap();
    }
    let coupled = crate::coupled_rng::prepare_coupled_fork_run(&mut run, coupling_seed).unwrap();
    let position = run
        .maps
        .get(&run.region)
        .unwrap()
        .rooms
        .values()
        .find(|room| room.kind == crate::run_map::RoomKind::Combat)
        .unwrap()
        .key
        .clone();
    run.position = Some(position);
    run.phase = RunPhase::Room;
    let card = bg.card("BGClothesline").unwrap().clone();
    run.rewards = RunRewards::default();
    run.rewards.revealed.insert(
        RewardKind::Normal,
        RevealedReward::Offer(RunItemPending::Pack {
            kind: RunItemDeckKind::Normal,
            cards: vec![RunOfferItem::Card(card)],
            sources: vec![RunItemDeckKind::Normal],
            packs: 1,
            size: 1,
            minimum: 0,
            upgraded: false,
        }),
    );
    let action = if claim {
        RunAction::Reward(RewardAction::ClaimReward(
            RewardKind::Normal,
            RewardClaim::Item(RunItemAction::ClaimRunReward(0)),
        ))
    } else {
        RunAction::Reward(RewardAction::SkipReward(RewardKind::Normal))
    };
    (run, coupled, action)
}

#[test]
fn coupled_continuations_align_card_forks_and_isolate_search_seed() {
    let bg = load_catalog();
    for tactical_mode in [
        crate::runner::ContinuationTacticalMode::GreedyPreview,
        crate::runner::ContinuationTacticalMode::Search,
    ] {
        let (claim, context, claim_action) = coupled_reward_fork(&bg, 783, 991, true);
        let (skip, _, skip_action) = coupled_reward_fork(&bg, 783, 991, false);
        assert_eq!(
            claim.clone().step(&claim_action).unwrap().items.deck.len(),
            skip.clone().step(&skip_action).unwrap().items.deck.len() + 1
        );
        let mut claim_context = context.clone();
        let mut skip_context = context;
        let mut claim_driver = CombatObservationDriver::default();
        let mut skip_driver = CombatObservationDriver::default();
        let config = RunnerConfig {
            limit: 20,
            combat_limit: 18,
            evaluation: true,
            collect: true,
            potion_pool: Some(default_potion_pool(&bg).unwrap()),
            search: SearchConfig {
                simulations: 2,
                depth: 3,
                exploration: 1.4,
                dirichlet_noise: false,
                frame_options: FrameOptions::default(),
            },
            ..RunnerConfig::default()
        };
        let cont = ContinuationConfig {
            tactical_mode: Some(tactical_mode),
            search_seed: Some(44),
            ..ContinuationConfig::default()
        };
        let claim_result = run_campaign_continuation(
            claim,
            CampaignProgress::default(),
            Some(claim_action),
            &mut claim_context,
            &mut claim_driver,
            &config,
            cont,
        )
        .unwrap();
        let skip_result = run_campaign_continuation(
            skip,
            CampaignProgress::default(),
            Some(skip_action),
            &mut skip_context,
            &mut skip_driver,
            &config,
            cont,
        )
        .unwrap();
        assert!(!claim_driver.frames.is_empty() && !skip_driver.frames.is_empty());
        assert_eq!(claim_driver.frames[0].0, skip_driver.frames[0].0);
        let common_claim: Vec<_> = claim_driver.frames[0]
            .1
            .iter()
            .filter(|id| skip_driver.frames[0].1.contains(id))
            .collect();
        let common_skip: Vec<_> = skip_driver.frames[0]
            .1
            .iter()
            .filter(|id| claim_driver.frames[0].1.contains(id))
            .collect();
        assert_eq!(common_claim, common_skip);
        assert_eq!(
            claim_result.campaign.diagnostics.total_steps(),
            claim_result.campaign.steps as u64
        );
        assert_eq!(
            skip_result.campaign.diagnostics.total_steps(),
            skip_result.campaign.steps as u64
        );

        if tactical_mode == crate::runner::ContinuationTacticalMode::Search {
            let (same_run, _, same_action) = coupled_reward_fork(&bg, 784, 991, false);
            let mut driver_a = CombatObservationDriver::default();
            let mut driver_b = CombatObservationDriver::default();
            let mut context_a = CoupledRunContext::new(1);
            let mut context_b = CoupledRunContext::new(2);
            let result_a = run_campaign_continuation(
                same_run.clone(),
                CampaignProgress::default(),
                Some(same_action.clone()),
                &mut context_a,
                &mut driver_a,
                &config,
                cont,
            )
            .unwrap();
            let result_b = run_campaign_continuation(
                same_run,
                CampaignProgress::default(),
                Some(same_action),
                &mut context_b,
                &mut driver_b,
                &config,
                cont,
            )
            .unwrap();
            assert_eq!(
                result_a
                    .campaign
                    .pending_combat
                    .as_ref()
                    .and_then(|x| x.first()),
                result_b
                    .campaign
                    .pending_combat
                    .as_ref()
                    .and_then(|x| x.first())
            );
        }
    }
}

#[test]
fn horizon_does_not_replace_terminal_run_status() {
    let bg = load_catalog();
    let base = settled_ironclad_run(&bg, 785);
    let mut driver = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: false,
    };
    let config = RunnerConfig::default();
    for (phase, expected) in [
        (RunPhase::Won, RunStatus::Won),
        (RunPhase::Lost, RunStatus::Lost),
    ] {
        let mut terminal = base.clone();
        terminal.phase = phase;
        let mut coupling = CoupledRunContext::new(12);
        let result = run_campaign_continuation(
            terminal,
            CampaignProgress::default(),
            None,
            &mut coupling,
            &mut driver,
            &config,
            ContinuationConfig {
                max_floors_after_fork: Some(0),
                ..ContinuationConfig::default()
            },
        )
        .unwrap();
        assert_eq!(result.campaign.status, expected);
        assert!(!result.horizon_reached);
    }
}

fn noop_active_relic() -> Relic {
    let active = Trigger {
        struct_tag: StructTag::default(),
        event: "activate_item".to_owned(),
        condition: Condition::always(),
        body: Box::new(Rule::empty_sequence()),
        actor: None,
        actor_role: None,
        card: None,
        card_filter: None,
        max_per_turn: None,
        max_per_combat: None,
        resolution_condition: Condition::always(),
    };
    Relic {
        struct_tag: StructTag::default(),
        key: "TestNoopLoopRelic".to_owned(),
        abilities: Power {
            struct_tag: StructTag::default(),
            key: "TestNoopLoopRelic".to_owned(),
            triggers: Vec::new(),
            max_stacks: None,
            card_rules: Vec::new(),
            card_bonuses: Vec::new(),
            hit_bonuses: Vec::new(),
            orb_modifiers: Vec::new(),
            card_block_bonus: None,
            active: Some(active),
            hp_loss_cap: None,
            hp_floor: None,
            incoming_hit_cap: None,
            outgoing_damage_cap: None,
            incoming_hit_bonus: None,
            block_after_damage: None,
            reset_retention: Vec::new(),
            turn_bonuses: Vec::new(),
            blocked_gains: Vec::new(),
            skip_end_turn_discard: false,
            lethal_revival: None,
            stacking: "replace".to_owned(),
            trigger_resolution: "immediate".to_owned(),
            duration: "combat".to_owned(),
            expiry: None,
            death_arrival: Vec::new(),
            enemy_recovery: None,
            regrowth: None,
            escape_gold_cost: None,
            attack_retaliation: None,
            facing_role: None,
            restriction: None,
        },
        die_control: None,
        orb_board: None,
        stored_resource: None,
        price: None,
        charges: None,
        consume_on: None,
        payment: false,
        run_hooks: Vec::new(),
        inventory_marker: false,
    }
}

struct FocusedTacticalDriver {
    prefer_use_relic: bool,
    prefer_play: bool,
}

impl FocusedTacticalDriver {
    fn score_actions(&self, actions: &[CombatActionRef]) -> SearchGuideOutput {
        let mut policy = vec![1e-4; actions.len()];
        let preferred = if self.prefer_use_relic {
            actions
                .iter()
                .position(|a| matches!(a, CombatActionRef::UseRelic(_)))
        } else if self.prefer_play {
            actions
                .iter()
                .position(|a| matches!(a, CombatActionRef::Play(_)))
        } else {
            None
        };
        if let Some(idx) = preferred {
            policy[idx] = 0.999;
        }
        let sum: f64 = policy.iter().sum();
        for p in &mut policy {
            *p /= sum;
        }
        SearchGuideOutput {
            policy,
            value: [0.5, 0.5],
        }
    }
}

impl CampaignDriver for FocusedTacticalDriver {
    type StrategicRecord = ();
    type TacticalRecord = ();

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        _mode: PolicyMode,
        _rng: &mut Rng,
        collect: bool,
    ) -> Result<(PolicySelection, Option<Self::StrategicRecord>), String> {
        let idx = frame
            .actions
            .iter()
            .position(|a| matches!(a, RunActionRef::EnterRoom(_)))
            .unwrap_or(0);
        Ok((
            PolicySelection {
                index: idx,
                probability: 1.0,
            },
            collect.then_some(()),
        ))
    }

    fn predict_tactical_direct(
        &mut self,
        _combat: &Combat,
        actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        Ok(self.score_actions(actions))
    }

    fn record_tactical_direct(
        &mut self,
        _combat: &Combat,
        _actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<Self::TacticalRecord, String> {
        Ok(())
    }
}

fn extract_replay_indices<S, T>(
    result: &crate::runner::CampaignRunResult<S, T>,
) -> (Vec<usize>, Vec<Vec<usize>>) {
    let strategic: Vec<usize> = match &result.capped_strategic {
        Some(indices) => indices.clone(),
        None => result.strategic.iter().map(|d| d.selected).collect(),
    };
    let mut combats: Vec<Vec<usize>> = result
        .combats
        .iter()
        .map(|c| c.decisions.iter().map(|d| d.selected).collect())
        .collect();
    if let Some(pending) = &result.pending_combat {
        combats.push(pending.clone());
    }
    (strategic, combats)
}

#[test]
fn repeated_public_combat_state_detected_and_distinguished_from_progress() {
    let bg = load_catalog();
    let potion_pool = default_potion_pool(&bg).unwrap();

    // Case 1: Genuine repeated public combat decision state via an unlimited no-op active relic.
    let mut loop_run = settled_ironclad_run(&bg, 101);
    loop_run.items.equip(noop_active_relic(), None).unwrap();
    let initial_loop = loop_run.clone();
    let mut loop_driver = FocusedTacticalDriver {
        prefer_use_relic: true,
        prefer_play: false,
    };
    let loop_cfg = RunnerConfig {
        limit: 40,
        combat_limit: 5,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 2,
            depth: 4,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool.clone()),
    };
    let loop_res = run_campaign_loop(loop_run, Rng::new(7), &mut loop_driver, &loop_cfg).unwrap();
    let d = loop_res.diagnostics;
    assert_eq!(d.status, RunStatus::CombatLimit);
    assert_eq!(d.run_phase, RunPhase::Combat);
    assert_eq!(d.combat_phase, Some(CombatPhase::Play));
    assert_eq!(d.total_steps(), loop_res.steps as u64);
    assert!(
        d.tactical.repeated_states >= 3,
        "expected repeated public combat states on no-op relic loop, got {}",
        d.tactical.repeated_states
    );
    assert_eq!(d.tactical.trained_search, 0);
    assert_eq!(d.tactical.trained_forced, 0);
    assert_eq!(d.tactical.trained_belief_fallback, 0);
    assert_eq!(
        d.tactical.unfinished_search
            + d.tactical.unfinished_forced
            + d.tactical.unfinished_belief_fallback,
        loop_res.pending_combat.as_ref().unwrap().len() as u64
    );
    assert_eq!(d.strategic.trained, 0);

    let (s_idx, c_idx) = extract_replay_indices(&loop_res);
    let loop_replay = replay_actions(
        initial_loop,
        s_idx,
        c_idx,
        loop_cfg.limit,
        loop_cfg.combat_limit,
    )
    .unwrap();
    assert!(d.matches_replay(&loop_replay.diagnostics));
    assert_eq!(
        d.tactical.repeated_states,
        loop_replay.diagnostics.tactical.repeated_states
    );

    // Case 2: Resource expenditure & newly revealed information (playing cards including draw).
    let mut progress_run = settled_ironclad_run(&bg, 101);
    let shrug = bg.card("BGShrug It Off").unwrap().clone();
    progress_run.items.obtain_card(shrug).unwrap();
    let initial_progress = progress_run.clone();
    let mut progress_driver = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let progress_cfg = RunnerConfig {
        limit: 40,
        combat_limit: 150,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 2,
            depth: 4,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool),
    };
    let progress_res = run_campaign_loop(
        progress_run,
        Rng::new(7),
        &mut progress_driver,
        &progress_cfg,
    )
    .unwrap();
    let pd = progress_res.diagnostics;
    assert_eq!(pd.total_steps(), progress_res.steps as u64);
    assert!(
        pd.tactical.search > 0,
        "expected tactical search decisions during combat"
    );
    assert_eq!(
        pd.tactical.repeated_states, 0,
        "spending energy/playing cards/drawing new cards must not count as repeated public states"
    );
    let (ps_idx, pc_idx) = extract_replay_indices(&progress_res);
    let progress_replay = replay_actions(
        initial_progress,
        ps_idx,
        pc_idx,
        progress_cfg.limit,
        progress_cfg.combat_limit,
    )
    .unwrap();
    assert!(pd.matches_replay(&progress_replay.diagnostics));
}

#[test]
fn belief_fallback_classification_at_generation_trained_and_unfinished() {
    let bg = load_catalog();
    let potion_pool = default_potion_pool(&bg).unwrap();

    // Model a combat whose starting pile was only partially observed.
    let mut run = settled_ironclad_run(&bg, 101);
    for _ in 0..20 {
        if run.phase == RunPhase::Combat {
            break;
        }
        let legal = run.legal_actions().unwrap();
        let next_act = legal
            .iter()
            .find(|a| matches!(a, RunAction::EnterRoom(_) | RunAction::BeginCombat))
            .unwrap_or(&legal[0])
            .clone();
        run = run.step(&next_act).unwrap();
    }
    assert_eq!(run.phase, RunPhase::Combat);

    let combat = run.combat.as_mut().unwrap();
    let mut zones = combat.state.zones(&combat.player).unwrap().clone();
    assert!(zones.known_draw.pop().is_some());
    zones.known_top.clear();
    combat.state.put_zones(&combat.player, zones).unwrap();
    assert!(!crate::belief::accounted(combat).unwrap());

    // 1. Capped mid-combat: belief fallbacks belong to unfinished combat.
    let mut capped_driver = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let capped_cfg = RunnerConfig {
        limit: 40,
        combat_limit: 4,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 2,
            depth: 4,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool.clone()),
    };
    let capped_res =
        run_campaign_loop(run.clone(), Rng::new(7), &mut capped_driver, &capped_cfg).unwrap();
    let cd = capped_res.diagnostics;
    assert_eq!(cd.status, RunStatus::CombatLimit);
    assert_eq!(cd.run_phase, RunPhase::Combat);
    assert!(cd.combat_phase.is_some());
    assert!(cd.tactical.belief_fallback > 0);
    assert_eq!(
        cd.tactical.belief_fallback,
        capped_res.preview_fallbacks as u64
    );
    assert_eq!(
        cd.tactical.unfinished_belief_fallback,
        cd.tactical.belief_fallback
    );
    assert_eq!(cd.tactical.trained_belief_fallback, 0);
    assert_eq!(cd.total_steps(), capped_res.steps as u64);

    // 2. Completed combat: belief fallbacks are attributed to trained (completed-combat) decisions.
    let mut done_driver = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let done_cfg = RunnerConfig {
        limit: 120,
        combat_limit: 150,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 2,
            depth: 4,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool),
    };
    let done_res = run_campaign_loop(run, Rng::new(7), &mut done_driver, &done_cfg).unwrap();
    let dd = done_res.diagnostics;
    assert!(
        !done_res.combats.is_empty(),
        "expected at least one completed combat"
    );
    assert!(dd.tactical.trained_belief_fallback > 0);
    assert_eq!(
        dd.tactical.belief_fallback,
        dd.tactical.trained_belief_fallback + dd.tactical.unfinished_belief_fallback
    );
    assert_eq!(
        dd.tactical.belief_fallback,
        done_res.preview_fallbacks as u64
    );
    assert_eq!(dd.strategic.combat_finishes, done_res.combats.len() as u64);
    assert_eq!(dd.total_steps(), done_res.steps as u64);
}

#[test]
fn play_campaign_and_playback_verify_diagnostics_for_capped_and_completed_runs() {
    use crate::campaign_self_play::{play_campaign, CampaignConfig};
    use crate::nn::{expected_weight_count, CampaignModel, ModelConfig, Stw2Model};
    use crate::rollout::CharacterSelection;
    use crate::tensor::{strategic_vocab, tactical_vocab};
    use crate::trace::campaign_playback_with_diagnostics;

    let bg = load_catalog();
    let s_vocab = strategic_vocab().vocab_size();
    let t_vocab = tactical_vocab().vocab_size();
    let model = CampaignModel {
        strategic: Stw2Model::from_weights(
            ModelConfig {
                width: 16,
                heads: 2,
                layers: 1,
                vocab_size: s_vocab,
                adam_step: 0,
            },
            &vec![0.0; expected_weight_count(16, 1, s_vocab)],
        )
        .unwrap(),
        tactical: Stw2Model::from_weights(
            ModelConfig {
                width: 16,
                heads: 2,
                layers: 1,
                vocab_size: t_vocab,
                adam_step: 0,
            },
            &vec![0.0; expected_weight_count(16, 1, t_vocab)],
        )
        .unwrap(),
    };

    // 1. Capped run stopping mid-combat (`DecisionLimit`).
    let capped_cfg = CampaignConfig {
        character: CharacterSelection::Ironclad,
        ascension: 0,
        simulations: 1,
        depth: 8,
        evaluation: true,
        max_decisions: Some(10),
        ..CampaignConfig::new(101)
    };
    let capped = play_campaign(Arc::clone(&bg), &model, &capped_cfg).unwrap();
    assert_eq!(capped.summary.truncated, 1);
    assert_eq!(capped.diagnostics.status, RunStatus::DecisionLimit);
    assert_eq!(capped.diagnostics.run_phase, RunPhase::Combat);
    assert!(capped.diagnostics.combat_phase.is_some());
    assert_eq!(capped.diagnostics.total_steps(), capped.summary.decisions);
    assert_eq!(capped.diagnostics.strategic.trained, 0);
    assert!(
        capped.diagnostics.tactical.unfinished_search
            + capped.diagnostics.tactical.unfinished_forced
            + capped.diagnostics.tactical.unfinished_belief_fallback
            > 0
    );

    let raw_capped: serde_json::Value = serde_json::from_str(&capped.raw_episode_json).unwrap();
    assert_eq!(raw_capped.as_array().unwrap().len(), 7);
    assert_eq!(raw_capped[6], capped.diagnostics.to_json_value());
    let capped_strategic: Vec<usize> = serde_json::from_value(raw_capped[2].clone()).unwrap();
    let capped_combats: Vec<Vec<usize>> = raw_capped[3]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| {
            if let Some(frames) = c.get("frames").and_then(serde_json::Value::as_array) {
                frames
                    .iter()
                    .map(|f| f[2].as_u64().unwrap() as usize)
                    .collect()
            } else {
                serde_json::from_value(c["selected"].clone()).unwrap()
            }
        })
        .collect();
    let capped_summary_val = capped.summary.to_json_value();
    let capped_diag_val = capped.diagnostics.to_json_value();

    let capped_trace = campaign_playback_with_diagnostics(
        Arc::clone(&bg),
        101,
        CharacterSelection::Ironclad,
        0,
        &capped_strategic,
        &capped_combats,
        Some(&capped_summary_val),
        Some(&capped_diag_val),
    )
    .expect("capped playback with diagnostics must succeed");
    assert_eq!(capped_trace["summary"]["outcome"], "capped");
    assert_eq!(capped_trace["diagnostics"]["status"], "decision_limit");
    assert_eq!(capped_trace["diagnostics"]["run_phase"], "combat");

    // Tampered diagnostics must be rejected by deterministic playback verification.
    let mut bad_diag = capped_diag_val.clone();
    bad_diag["tactical"]["repeated_states"] = serde_json::json!(999);
    assert!(campaign_playback_with_diagnostics(
        Arc::clone(&bg),
        101,
        CharacterSelection::Ironclad,
        0,
        &capped_strategic,
        &capped_combats,
        Some(&capped_summary_val),
        Some(&bad_diag),
    )
    .is_err());

    // 2. Completed run with completed combats.
    let complete_cfg = CampaignConfig {
        character: CharacterSelection::Ironclad,
        ascension: 0,
        simulations: 1,
        depth: 8,
        evaluation: true,
        max_decisions: None,
        ..CampaignConfig::new(101)
    };
    let complete = play_campaign(Arc::clone(&bg), &model, &complete_cfg).unwrap();
    assert_eq!(complete.summary.truncated, 0);
    assert!(complete.diagnostics.status.is_complete());
    assert!(complete.summary.combats >= 1);
    assert_eq!(
        complete.diagnostics.total_steps(),
        complete.summary.decisions
    );
    assert_eq!(complete.diagnostics.tactical.unfinished_search, 0);
    assert_eq!(complete.diagnostics.tactical.unfinished_forced, 0);
    assert_eq!(complete.diagnostics.tactical.unfinished_belief_fallback, 0);
    assert_eq!(
        complete.diagnostics.strategic.trained,
        complete.diagnostics.strategic.policy
    );

    let raw_complete: serde_json::Value = serde_json::from_str(&complete.raw_episode_json).unwrap();
    assert_eq!(raw_complete.as_array().unwrap().len(), 7);
    assert_eq!(raw_complete[6], complete.diagnostics.to_json_value());
    let complete_strategic: Vec<usize> = raw_complete[2]
        .as_array()
        .unwrap()
        .iter()
        .map(|row| row[1].as_u64().unwrap() as usize)
        .collect();
    let complete_combats: Vec<Vec<usize>> = raw_complete[3]
        .as_array()
        .unwrap()
        .iter()
        .map(|c| {
            c["frames"]
                .as_array()
                .unwrap()
                .iter()
                .map(|f| f[2].as_u64().unwrap() as usize)
                .collect()
        })
        .collect();
    let total_tactical_frames: u64 = complete_combats.iter().map(|c| c.len() as u64).sum();
    assert_eq!(
        complete.diagnostics.tactical.trained_search
            + complete.diagnostics.tactical.trained_forced
            + complete.diagnostics.tactical.trained_belief_fallback,
        total_tactical_frames
    );

    let complete_summary_val = complete.summary.to_json_value();
    let complete_diag_val = complete.diagnostics.to_json_value();
    let complete_trace = campaign_playback_with_diagnostics(
        bg,
        101,
        CharacterSelection::Ironclad,
        0,
        &complete_strategic,
        &complete_combats,
        Some(&complete_summary_val),
        Some(&complete_diag_val),
    )
    .expect("completed campaign playback with diagnostics must succeed");
    assert_eq!(
        complete_trace["diagnostics"]["status"],
        complete.diagnostics.status.as_str()
    );
    assert_eq!(
        complete_trace["diagnostics"]["run_phase"],
        complete.diagnostics.run_phase.as_str()
    );
}

#[test]
fn collect_flag_controls_trained_counts_without_changing_decisions_or_totals() {
    let bg = load_catalog();
    let potion_pool = default_potion_pool(&bg).unwrap();
    let base_run = settled_ironclad_run(&bg, 101);

    let make_cfg = |limit: usize, collect: bool| RunnerConfig {
        limit,
        combat_limit: 150,
        evaluation: true,
        collect,
        search: SearchConfig {
            simulations: 1,
            depth: 8,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool.clone()),
    };

    // 1. Completed run: identical decisions/outcomes/totals; trained counts match emitted rows.
    let mut d_collect = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let mut d_nocollect = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let with_collect = run_campaign_loop(
        base_run.clone(),
        Rng::new(7),
        &mut d_collect,
        &make_cfg(2_000, true),
    )
    .unwrap();
    let without_collect = run_campaign_loop(
        base_run.clone(),
        Rng::new(7),
        &mut d_nocollect,
        &make_cfg(2_000, false),
    )
    .unwrap();

    assert!(with_collect.status.is_complete());
    assert_eq!(with_collect.status, without_collect.status);
    assert_eq!(with_collect.won, without_collect.won);
    assert_eq!(with_collect.steps, without_collect.steps);
    assert_eq!(with_collect.floors, without_collect.floors);
    assert_eq!(
        with_collect.final_run.phase,
        without_collect.final_run.phase
    );
    assert_eq!(with_collect.combats.len(), without_collect.combats.len());
    assert!(!with_collect.combats.is_empty());

    let dc = with_collect.diagnostics;
    let dn = without_collect.diagnostics;
    assert_eq!(dc.total_steps(), with_collect.steps as u64);
    assert_eq!(dn.total_steps(), without_collect.steps as u64);
    assert_eq!(dc.status, dn.status);
    assert_eq!(dc.run_phase, dn.run_phase);
    assert_eq!(dc.combat_phase, dn.combat_phase);
    assert_eq!(dc.tactical.search, dn.tactical.search);
    assert_eq!(dc.tactical.forced, dn.tactical.forced);
    assert_eq!(dc.tactical.belief_fallback, dn.tactical.belief_fallback);
    assert_eq!(dc.tactical.handoff, dn.tactical.handoff);
    assert_eq!(dc.tactical.unfinished_search, dn.tactical.unfinished_search);
    assert_eq!(dc.tactical.unfinished_forced, dn.tactical.unfinished_forced);
    assert_eq!(
        dc.tactical.unfinished_belief_fallback,
        dn.tactical.unfinished_belief_fallback
    );
    assert_eq!(dc.tactical.repeated_states, dn.tactical.repeated_states);
    assert_eq!(dc.strategic.policy, dn.strategic.policy);
    assert_eq!(dc.strategic.forced, dn.strategic.forced);
    assert_eq!(dc.strategic.combat_finishes, dn.strategic.combat_finishes);

    // Collected run: trained counts match actual emitted rows.
    let emitted_tactical_collect: u64 = with_collect
        .combats
        .iter()
        .map(|c| c.decisions.len() as u64)
        .sum();
    assert!(emitted_tactical_collect > 0);
    assert_eq!(
        dc.tactical.trained_search
            + dc.tactical.trained_forced
            + dc.tactical.trained_belief_fallback,
        emitted_tactical_collect
    );
    assert!(with_collect.strategic.len() > 0);
    assert_eq!(dc.strategic.trained, with_collect.strategic.len() as u64);

    // Uncollected run: no rows emitted, trained counts are all zero.
    let emitted_tactical_nocollect: u64 = without_collect
        .combats
        .iter()
        .map(|c| c.decisions.len() as u64)
        .sum();
    assert_eq!(emitted_tactical_nocollect, 0);
    assert_eq!(without_collect.strategic.len(), 0);
    assert_eq!(dn.tactical.trained_search, 0);
    assert_eq!(dn.tactical.trained_forced, 0);
    assert_eq!(dn.tactical.trained_belief_fallback, 0);
    assert_eq!(dn.strategic.trained, 0);

    // Replay verifies both collected and uncollected diagnostics, and rejects tampered training counts.
    let (s_idx, c_idx) = extract_replay_indices(&with_collect);
    let replayed = replay_actions(base_run.clone(), s_idx, c_idx, 2_000, 150).unwrap();
    assert!(dc.matches_replay(&replayed.diagnostics));
    assert!(dn.matches_replay(&replayed.diagnostics));
    let mut bad_trained = dc;
    bad_trained.tactical.trained_search = bad_trained.tactical.trained_search.saturating_sub(1);
    assert!(!bad_trained.matches_replay(&replayed.diagnostics));

    // 2. Capped mid-combat run: unfinished counts and totals match in both modes.
    let mut d_cap_collect = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let mut d_cap_nocollect = FocusedTacticalDriver {
        prefer_use_relic: false,
        prefer_play: true,
    };
    let cap_collect = run_campaign_loop(
        base_run.clone(),
        Rng::new(7),
        &mut d_cap_collect,
        &make_cfg(10, true),
    )
    .unwrap();
    let cap_nocollect = run_campaign_loop(
        base_run.clone(),
        Rng::new(7),
        &mut d_cap_nocollect,
        &make_cfg(10, false),
    )
    .unwrap();
    assert_eq!(cap_collect.status, RunStatus::DecisionLimit);
    assert_eq!(cap_collect.status, cap_nocollect.status);
    assert_eq!(cap_collect.steps, cap_nocollect.steps);
    assert_eq!(
        cap_collect.diagnostics.total_steps(),
        cap_collect.steps as u64
    );
    assert_eq!(
        cap_nocollect.diagnostics.total_steps(),
        cap_nocollect.steps as u64
    );
    assert_eq!(
        cap_collect.diagnostics.tactical.unfinished_search,
        cap_nocollect.diagnostics.tactical.unfinished_search
    );
    assert_eq!(
        cap_collect.diagnostics.tactical.unfinished_forced,
        cap_nocollect.diagnostics.tactical.unfinished_forced
    );
    assert_eq!(cap_collect.diagnostics.strategic.trained, 0);
    assert_eq!(cap_nocollect.diagnostics.strategic.trained, 0);

    let (cs_idx, cc_idx) = extract_replay_indices(&cap_collect);
    let cap_replayed = replay_actions(base_run, cs_idx, cc_idx, 10, 150).unwrap();
    assert!(cap_collect
        .diagnostics
        .matches_replay(&cap_replayed.diagnostics));
    assert!(cap_nocollect
        .diagnostics
        .matches_replay(&cap_replayed.diagnostics));
}
