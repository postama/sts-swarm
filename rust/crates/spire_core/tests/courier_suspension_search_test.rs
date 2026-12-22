use std::sync::Arc;

use spire_core::campaign_self_play::default_potion_pool;
use spire_core::catalog::BoardGameCatalog;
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
use spire_core::subsystems::PotionInventoryOps;
use spire_core::types::{Combat, PotionInventory};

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

struct CourierPreferringDriver {
    courier_seen_in_search: usize,
}

impl CampaignDriver for CourierPreferringDriver {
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
        self.predict_actions(&frame.actions)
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
        self.predict_actions(actions)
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

impl CourierPreferringDriver {
    fn predict_actions(
        &mut self,
        actions: &[CombatActionRef],
    ) -> Result<SearchGuideOutput, String> {
        let mut policy = vec![0.001; actions.len()];
        if let Some(idx) = actions
            .iter()
            .position(|a| matches!(a, CombatActionRef::UseRelic(_)))
        {
            self.courier_seen_in_search += 1;
            policy[idx] = 0.999;
        }
        let sum: f64 = policy.iter().sum();
        for p in &mut policy {
            *p /= sum;
        }
        Ok(SearchGuideOutput {
            policy,
            value: [0.75, 0.85],
        })
    }
}

#[test]
fn campaign_courier_handoff_with_full_potion_belt_and_replay_roundtrip() {
    let bg = load_catalog();
    let mut run = Run::board_game_seeded(
        Arc::clone(&bg),
        Character::Ironclad,
        BoardGameOptions {
            seed: 101,
            ascension: 0,
            ..Default::default()
        },
    )
    .unwrap();

    // Settle initial Neow/item setup before equipping Courier and filling the potion belt.
    for _ in 0..10 {
        if run.items.settled() {
            break;
        }
        let legal = run.legal_actions().unwrap();
        run = run.step(&legal[0]).unwrap();
    }

    let owner = run.items.owner.clone();
    let mut actor = run.items.state.actor(&owner).unwrap().clone();
    actor.gold = 20;
    run.items.state.put_actor(&owner, actor).unwrap();

    let courier = bg.relic("BGTheCourier").unwrap().clone();
    run.items.equip(courier, None).unwrap();

    let fire_potion = bg.potion("BGFire Potion").unwrap().clone();
    let block_potion = bg.potion("BGBlock Potion").unwrap().clone();
    let cap = PotionInventoryOps::get(&run.items.state, &owner).limit;
    let mut belt = vec![fire_potion.clone(), block_potion.clone()];
    while belt.len() < cap {
        belt.push(block_potion.clone());
    }
    belt.truncate(cap);
    let inv = PotionInventory::new(belt.clone(), cap).unwrap();
    run.items.state = PotionInventoryOps::put(run.items.state, &owner, inv).unwrap();

    let mut potion_pool = default_potion_pool(&bg).unwrap();
    potion_pool.extend(belt);

    let initial_run = run.clone();
    let mut driver = CourierPreferringDriver {
        courier_seen_in_search: 0,
    };
    let config = RunnerConfig {
        limit: 40,
        combat_limit: 150,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 4,
            depth: 6,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool),
    };

    let result = run_campaign_loop(run, Rng::new(7), &mut driver, &config).unwrap();
    assert!(
        driver.courier_seen_in_search > 0,
        "expected Tactical search to evaluate a combat decision with BGTheCourier"
    );
    assert!(
        result.handoff_decisions > 0,
        "expected campaign runner to execute the mid-combat Courier handoff"
    );
    assert_ne!(
        result.status,
        RunStatus::NoCombatActions,
        "suspended combat must hand off to RunItems and resume cleanly"
    );

    // Collect recorded strategic & tactical indices and verify exact replay parity.
    let strategic_indices: Vec<usize> = match &result.capped_strategic {
        Some(indices) => indices.clone(),
        None => result.strategic.iter().map(|d| d.selected).collect(),
    };
    let mut tactical_indices: Vec<Vec<usize>> = result
        .combats
        .iter()
        .map(|c| c.decisions.iter().map(|d| d.selected).collect())
        .collect();
    if let Some(pending) = &result.pending_combat {
        tactical_indices.push(pending.clone());
    }

    let replayed = replay_actions(
        initial_run,
        strategic_indices,
        tactical_indices,
        config.limit,
        config.combat_limit,
    )
    .expect("campaign Courier handoff must replay cleanly");

    assert_eq!(replayed.status, result.status);
    assert_eq!(replayed.steps, result.steps);
    assert_eq!(replayed.floors, result.floors);
    assert_eq!(replayed.won, result.won);
    assert_eq!(replayed.handoff_decisions, result.handoff_decisions);
    assert_eq!(replayed.final_run.phase, result.final_run.phase);
    let orig_hp = match &result.final_run.combat {
        Some(c) if result.final_run.phase == RunPhase::Combat => {
            c.state.actor(&c.player).unwrap().hp
        }
        _ => result.final_run.items.state.actor(&owner).unwrap().hp,
    };
    let replay_hp = match &replayed.final_run.combat {
        Some(c) if replayed.final_run.phase == RunPhase::Combat => {
            c.state.actor(&c.player).unwrap().hp
        }
        _ => replayed.final_run.items.state.actor(&owner).unwrap().hp,
    };
    assert_eq!(replay_hp, orig_hp);
}
