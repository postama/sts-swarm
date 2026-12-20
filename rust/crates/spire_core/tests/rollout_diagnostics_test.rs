use std::sync::Arc;

use spire_core::ast::{Condition, Rule, StructTag, Trigger};
use spire_core::campaign_self_play::default_potion_pool;
use spire_core::catalog::{BoardGameCatalog, Power, Relic};
use spire_core::model_observation::{CombatActionRef, StaticObservationCache};
use spire_core::policy::{PolicyMode, PolicySelection};
use spire_core::position::{ActionPreview, FrameOptions, PositionFrame};
use spire_core::rng::Rng;
use spire_core::run::{BoardGameOptions, Run, RunAction, RunPhase};
use spire_core::run_decks::Character;
use spire_core::runner::{
    replay_actions, run_campaign_loop, CampaignDriver, RunStatus, RunnerConfig, StrategicFrame,
};
use spire_core::search::{SearchConfig, SearchGuideOutput};
use spire_core::types::{Combat, CombatPhase};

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
            .engine_actions
            .iter()
            .position(|a| matches!(a, RunAction::EnterRoom(_)))
            .unwrap_or(0);
        Ok((
            PolicySelection {
                index: idx,
                probability: 1.0,
            },
            collect.then_some(()),
        ))
    }

    fn predict_tactical(&mut self, frame: &PositionFrame) -> Result<SearchGuideOutput, String> {
        Ok(self.score_actions(&frame.actions))
    }

    fn record_tactical(&mut self, _frame: &PositionFrame) -> Result<Self::TacticalRecord, String> {
        Ok(())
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
    result: &spire_core::runner::CampaignRunResult<S, T>,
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
    let progress_res =
        run_campaign_loop(progress_run, Rng::new(7), &mut progress_driver, &progress_cfg).unwrap();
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

    // Advance into the opening combat before calling `run_campaign_loop` so `known_deck`
    // does not yet account for concealed draw-pile copies (`belief::accounted == false`),
    // exercising genuine greedy preview fallbacks at generation.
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
    assert_eq!(cd.tactical.belief_fallback, capped_res.preview_fallbacks as u64);
    assert_eq!(cd.tactical.unfinished_belief_fallback, cd.tactical.belief_fallback);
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
    assert!(!done_res.combats.is_empty(), "expected at least one completed combat");
    assert!(dd.tactical.trained_belief_fallback > 0);
    assert_eq!(
        dd.tactical.belief_fallback,
        dd.tactical.trained_belief_fallback + dd.tactical.unfinished_belief_fallback
    );
    assert_eq!(dd.tactical.belief_fallback, done_res.preview_fallbacks as u64);
    assert_eq!(dd.strategic.combat_finishes, done_res.combats.len() as u64);
    assert_eq!(dd.total_steps(), done_res.steps as u64);
}
