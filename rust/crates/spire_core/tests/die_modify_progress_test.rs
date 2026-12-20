use std::collections::BTreeMap;
use std::sync::Arc;

use spire_core::ast::{
    Effect, EffectTarget, HitTargets, Program, Quantity, Rule, StructTag, Target,
};
use spire_core::belief::KnownDeck;
use spire_core::campaign_self_play::{
    default_potion_pool, play_campaign, summary_from_result, CampaignConfig,
};
use spire_core::catalog::{BoardGameCatalog, Catalog, EnemyMove, EnemyPattern, Relic};
use spire_core::combat::{CombatOptions, DecisionWindow};
use spire_core::events::{simple_trigger, EventType, Reactions};
use spire_core::ml_runner::{
    tactical_collect_episode, tactical_evaluate_case, TacticalCase, TacticalEpisodeResult,
    TacticalEvalPolicy, TacticalSuite,
};
use spire_core::model_observation::{
    engine_combat_action_with_cache, CombatActionRef, StaticObservationCache,
};
use spire_core::nn::{expected_weight_count, CampaignModel, ModelConfig, Stw2Model};
use spire_core::policy::{PolicyMode, PolicySelection};
use spire_core::position::{self, ActionPreview, FrameOptions, PositionFrame};
use spire_core::rng::Rng;
use spire_core::rollout::CharacterSelection;
use spire_core::run::{BoardGameOptions, Run, RunAction};
use spire_core::run_decks::Character;
use spire_core::runner::{
    replay_actions, run_campaign_loop, CampaignDriver, RunnerConfig, StrategicFrame,
};
use spire_core::search::{self, SearchConfig, SearchGuideOutput};
use spire_core::state::{State, Zones};
use spire_core::subsystems::PotionInventoryOps;
use spire_core::tensor::{strategic_vocab, tactical_vocab};
use spire_core::trace::campaign_playback;
use spire_core::types::{
    Actor, ActorRole, Combat, CombatAction, CombatPhase, PotionInventory, RuntimeRule,
};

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

fn zero_model(vocab_size: usize) -> Stw2Model {
    Stw2Model::from_weights(
        ModelConfig {
            width: 16,
            heads: 2,
            layers: 1,
            vocab_size,
            adam_step: 0,
        },
        &vec![0.0; expected_weight_count(16, 1, vocab_size)],
    )
    .unwrap()
}

fn die_pattern_with_intent(intent_rule: Rule) -> EnemyPattern {
    let make_move = |faces: Vec<i64>, dmg: i64, intent: Rule| EnemyMove {
        struct_tag: StructTag::default(),
        body: Box::new(Rule::Program(Program::Hits {
            source: Target::Binding("self".to_owned()),
            targets: HitTargets::Targets(vec![Target::Binding("row_player".to_owned())]),
            amounts: vec![Quantity::literal("damage", dmg)],
            count: Quantity::literal("count", 1),
            kind: "ordinary".to_owned(),
        })),
        next_index: None,
        facing: None,
        sleep_until: None,
        faces,
        intent: Box::new(intent),
        branches: Vec::new(),
        acts_last: false,
    };
    EnemyPattern {
        struct_tag: StructTag::default(),
        script: Vec::new(),
        die_moves: vec![
            make_move(vec![1, 2], 2, intent_rule.clone()),
            make_move(vec![3, 4], 3, intent_rule.clone()),
            make_move(vec![5, 6], 4, intent_rule),
        ],
        loop_start: None,
        setup: Box::new(Rule::empty_sequence()),
    }
}

fn die_pattern() -> EnemyPattern {
    die_pattern_with_intent(Rule::empty_sequence())
}

fn build_die_modify_combat(
    bg: &BoardGameCatalog,
    seed: i64,
    relic_keys: &[&str],
    potion_keys: &[&str],
) -> (Combat, KnownDeck) {
    let strike = bg.cards["BGStrike_R"].clone();
    let mut copies = BTreeMap::new();
    let mut deck = Vec::new();
    for i in 1..=5 {
        let id = format!("s{i}");
        copies.insert(id.clone(), strike.key.clone());
        deck.push(id);
    }
    let catalog = Catalog::new(vec![strike], copies).unwrap();

    let mut actors = BTreeMap::new();
    actors.insert(
        "p".to_owned(),
        Actor::new(ActorRole::Player, 40, 40).unwrap(),
    );
    actors.insert(
        "e1".to_owned(),
        Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
    );
    let mut state = State::new(actors, seed).unwrap();
    let mut zones = Zones::new();
    zones.draw = deck.clone();
    state.put_zones("p", zones).unwrap();

    if !potion_keys.is_empty() {
        let potions = potion_keys
            .iter()
            .map(|k| bg.potions[*k].clone())
            .collect();
        state = PotionInventoryOps::put(state, "p", PotionInventory::new(potions, 3).unwrap())
            .unwrap();
    }

    let relics: Vec<Relic> = relic_keys.iter().map(|k| bg.relics[*k].clone()).collect();
    let mut rules = BTreeMap::new();
    rules.insert("e1".to_owned(), die_pattern());

    let combat = Combat::new(
        state,
        catalog,
        "p".to_owned(),
        vec!["e1".to_owned()],
        rules,
        CombatOptions {
            relics,
            ..CombatOptions::default()
        },
    )
    .unwrap();
    let (started, _) = combat.start().unwrap();
    assert_eq!(started.phase, CombatPhase::DieModify);
    (started, KnownDeck::new(deck))
}

/// Adversarial policy that strongly prefers revising the die face (alternating between two faces
/// for `select`, or toggling `adjust`) over locking the die.
fn adversarial_die_guide(
    combat: &Combat,
    actions: &[CombatActionRef],
) -> Result<SearchGuideOutput, String> {
    let current_face = combat.state.die.face.unwrap_or(1);
    let preferred_face = if current_face == 5 { 1 } else { 5 };
    let mut policy = vec![1e-4; actions.len()];
    let mut boosted = false;
    for (idx, act) in actions.iter().enumerate() {
        match act {
            CombatActionRef::DieControl {
                value: Some(face), ..
            } if *face == preferred_face => {
                policy[idx] = 0.99;
                boosted = true;
            }
            CombatActionRef::DieControl { value: None, .. } if !boosted => {
                policy[idx] = 0.99;
                boosted = true;
            }
            _ => {}
        }
    }
    let sum: f64 = policy.iter().sum();
    for p in &mut policy {
        *p /= sum;
    }
    Ok(SearchGuideOutput {
        policy,
        value: [0.5, 0.5],
    })
}

#[test]
fn adversarial_select_and_adjust_policies_advance_out_of_die_modify() {
    let bg = load_catalog();
    let cache = StaticObservationCache::global().unwrap();

    for (label, relics, potions) in [
        ("select_potion", &[][..], &["BGGamblersBrew"][..]),
        ("adjust_relic", &["BGTheAbacus"][..], &[][..]),
    ] {
        let (mut combat, known) = build_die_modify_combat(&bg, 7, relics, potions);
        let mut rng = Rng::new(42);
        let cfg = SearchConfig {
            simulations: 8,
            depth: 16,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        };

        let mut steps_in_die_modify = 0usize;
        let mut faces_seen = vec![combat.state.die.face];
        while combat.phase == CombatPhase::DieModify && steps_in_die_modify < 20 {
            let mut guide = |c: &Combat, actions: &[CombatActionRef], _: &[ActionPreview]| {
                adversarial_die_guide(c, actions)
            };
            let res =
                search::run_search_direct(&combat, &known, None, &mut rng, &mut guide, &cfg, cache)
                    .unwrap();
            combat = position::step_owned_with_cache(combat, &res.action, cache).unwrap();
            steps_in_die_modify += 1;
            faces_seen.push(combat.state.die.face);
        }

        assert_ne!(
            combat.phase,
            CombatPhase::DieModify,
            "{label}: adversarial policy looped in DieModify for {steps_in_die_modify} steps (faces={faces_seen:?})"
        );
        assert_eq!(
            steps_in_die_modify, 1,
            "{label}: expected deterministic die choice to exit DieModify in 1 step"
        );
        assert!(combat.state.die.locked);
    }
}

#[test]
fn reroll_spends_immediately_and_preserves_progress_when_face_repeats() {
    let bg = load_catalog();
    let cache = StaticObservationCache::global().unwrap();

    // Find a small deterministic seed where rerolling repeats the exact same face.
    let (combat, known, reroll_ref, initial_face) = (1..=200)
        .find_map(|seed| {
            let (combat, known) =
                build_die_modify_combat(&bg, seed, &["BGGambling Chip", "BGTheAbacus"], &[]);
            let initial_face = combat.state.die.face.unwrap();
            let frame = position::previews_with_cache(&combat, cache, FrameOptions::default())
                .unwrap();
            let reroll_ref = frame
                .actions
                .iter()
                .find(|r| {
                    matches!(
                        engine_combat_action_with_cache(&combat, r, cache).unwrap(),
                        CombatAction::DieControl { ref id, .. }
                            if combat.state.die_controls[id].mode == "reroll"
                    )
                })
                .cloned()
                .unwrap();
            let after_reroll = position::step_owned_with_cache(combat.clone(), &reroll_ref, cache)
                .unwrap();
            if after_reroll.state.die.face == Some(initial_face) {
                Some((combat, known, reroll_ref, initial_face))
            } else {
                None
            }
        })
        .expect("should find a seed where reroll repeats the rolled face");

    // Preview of reroll exposes the roll_die chance boundary.
    let frame = position::frame_with_cache(&combat, cache, FrameOptions::default()).unwrap();
    let reroll_idx = frame
        .actions
        .iter()
        .position(|a| a == &reroll_ref)
        .unwrap();
    assert_eq!(frame.previews[reroll_idx].consequence.status, "requires_chance");
    assert_eq!(
        frame.previews[reroll_idx].consequence.boundary["op"],
        "roll_die"
    );

    // Executing reroll spends it immediately and leaves a new DieModify decision with the repeated face.
    let after_reroll = position::step_owned_with_cache(combat.clone(), &reroll_ref, cache).unwrap();
    assert_eq!(after_reroll.phase, CombatPhase::DieModify);
    assert!(!after_reroll.state.die.locked);
    assert_eq!(after_reroll.state.die.face, Some(initial_face));
    let reroll_id = match engine_combat_action_with_cache(&combat, &reroll_ref, cache).unwrap() {
        CombatAction::DieControl { id, .. } => id,
        other => panic!("expected DieControl, got {other:?}"),
    };
    assert_eq!(after_reroll.state.die_control_uses.get(&reroll_id), Some(&1));

    // Reroll is no longer legal, while adjust and LockDie remain legal.
    let next_refs = position::action_references_with_cache(&after_reroll, cache).unwrap();
    assert_eq!(next_refs.len(), 2);
    assert!(next_refs.contains(&CombatActionRef::LockDie));

    // Search and execution on the repeated-face post-reroll state advance out of DieModify cleanly.
    let mut rng = Rng::new(19);
    let mut guide = |c: &Combat, actions: &[CombatActionRef], _: &[ActionPreview]| {
        adversarial_die_guide(c, actions)
    };
    let res = search::run_search_direct(
        &after_reroll,
        &known,
        None,
        &mut rng,
        &mut guide,
        &SearchConfig {
            simulations: 6,
            depth: 12,
            ..SearchConfig::default()
        },
        cache,
    )
    .unwrap();
    let after_commit = position::step_owned_with_cache(after_reroll, &res.action, cache).unwrap();
    assert_ne!(after_commit.phase, CombatPhase::DieModify);
    assert!(after_commit.state.die.locked);
}

#[test]
fn unchanged_face_locking_reversible_primitives_and_distinct_provider_costs() {
    let bg = load_catalog();
    let cache = StaticObservationCache::global().unwrap();

    // Both BGTheAbacus (relic, adjust +1) and BGGamblersBrew (potion, select 1..6) can reach target_face.
    let (combat, _known) =
        build_die_modify_combat(&bg, 7, &["BGTheAbacus"], &["BGGamblersBrew"]);
    let initial_face = combat.state.die.face.unwrap();
    let target_face = (initial_face % 6) + 1;

    // 1. Primitive simulator actions remain reversible and only charge on LockDie.
    let abacus_id = combat
        .state
        .die_controls
        .iter()
        .find(|(_, c)| c.mode == "adjust")
        .map(|(id, _)| id.clone())
        .unwrap();
    let potion_id = combat
        .state
        .die_controls
        .iter()
        .find(|(_, c)| c.mode == "select")
        .map(|(id, _)| id.clone())
        .unwrap();

    let (tentative_abacus, _) = combat
        .clone()
        .step(&CombatAction::DieControl {
            id: abacus_id.clone(),
            choice: None,
        })
        .unwrap();
    assert_eq!(tentative_abacus.phase, CombatPhase::DieModify);
    assert_eq!(tentative_abacus.state.die.face, Some(target_face));
    assert_eq!(
        tentative_abacus.state.die.pending.as_deref(),
        Some(abacus_id.as_str())
    );
    assert!(tentative_abacus.state.die_control_uses.is_empty());

    // Revising back to initial via primitive action clears pending and charges neither provider on LockDie.
    let (reverted, _) = tentative_abacus
        .step(&CombatAction::DieControl {
            id: potion_id.clone(),
            choice: Some(initial_face),
        })
        .unwrap();
    assert_eq!(reverted.state.die.face, Some(initial_face));
    assert!(reverted.state.die.pending.is_none());
    let (locked_reverted, _) = reverted.step(&CombatAction::LockDie).unwrap();
    assert_eq!(locked_reverted.phase, CombatPhase::Play);
    assert_eq!(locked_reverted.state.die.face, Some(initial_face));
    assert!(locked_reverted.state.die_control_uses.is_empty());
    assert_eq!(locked_reverted.state.potions["p"].items.len(), 1);

    // 2. Policy frame & direct previews agree exactly in actions and previews.
    let full_frame = position::frame_with_cache(&combat, cache, FrameOptions::default()).unwrap();
    let direct_frame =
        position::previews_with_cache(&combat, cache, FrameOptions::default()).unwrap();
    assert_eq!(full_frame.actions, direct_frame.actions);
    assert_eq!(full_frame.previews, direct_frame.previews);

    // 3. Unchanged-face locking spends neither provider.
    let locked_unchanged =
        position::step_owned_with_cache(combat.clone(), &CombatActionRef::LockDie, cache).unwrap();
    assert_eq!(locked_unchanged.phase, CombatPhase::Play);
    assert_eq!(locked_unchanged.state.die.face, Some(initial_face));
    assert!(locked_unchanged.state.die_control_uses.is_empty());
    assert_eq!(locked_unchanged.state.potions["p"].items.len(), 1);

    // 4. Two providers reaching the same target_face remain distinct policy choices; only the chosen one pays.
    let mut abacus_ref = None;
    let mut potion_same_face_ref = None;
    for action_ref in &direct_frame.actions {
        if let CombatAction::DieControl { id, choice } =
            engine_combat_action_with_cache(&combat, action_ref, cache).unwrap()
        {
            if id == abacus_id {
                abacus_ref = Some(action_ref.clone());
            } else if id == potion_id && choice == Some(target_face) {
                potion_same_face_ref = Some(action_ref.clone());
            }
        }
    }
    let abacus_ref = abacus_ref.expect("abacus action ref");
    let potion_same_face_ref = potion_same_face_ref.expect("potion same-face action ref");
    assert_ne!(abacus_ref, potion_same_face_ref);

    let after_abacus = position::step_owned_with_cache(combat.clone(), &abacus_ref, cache).unwrap();
    assert_eq!(after_abacus.phase, CombatPhase::Play);
    assert_eq!(after_abacus.state.die.face, Some(target_face));
    assert_eq!(after_abacus.state.die_control_uses.get(&abacus_id), Some(&1));
    assert_eq!(after_abacus.state.potions["p"].items.len(), 1);

    let after_potion =
        position::step_owned_with_cache(combat.clone(), &potion_same_face_ref, cache).unwrap();
    assert_eq!(after_potion.phase, CombatPhase::Play);
    assert_eq!(after_potion.state.die.face, Some(target_face));
    assert_eq!(after_potion.state.die_control_uses.get(&abacus_id), None);
    assert!(after_potion.state.potions["p"].items.is_empty());
}

#[test]
fn committed_die_previews_preserve_reactions_and_chance_boundaries() {
    let bg = load_catalog();
    let cache = StaticObservationCache::global().unwrap();

    // Case A: DieLocked reaction is preserved in preview and execution.
    let (mut reaction_combat, _) = build_die_modify_combat(&bg, 7, &["BGTheAbacus"], &[]);
    let trig = simple_trigger(
        EventType::DieLocked,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Id("p".to_owned())),
            amount: Quantity::literal("block", 2),
            source: None,
        })),
        Some(Target::Id("p".to_owned())),
        None,
    );
    reaction_combat.state =
        Reactions::register(reaction_combat.state, "test_die_lock_rx".to_owned(), trig).unwrap();

    let frame =
        position::previews_with_cache(&reaction_combat, cache, FrameOptions::default()).unwrap();
    let abacus_idx = frame
        .actions
        .iter()
        .position(|a| matches!(a, CombatActionRef::DieControl { .. }))
        .unwrap();
    let preview = &frame.previews[abacus_idx].consequence;
    assert_eq!(preview.phase.before, "die_modify");
    assert_ne!(preview.phase.after, "die_modify");
    assert_eq!(preview.status, "requires_reaction");
    assert!(preview.queued_reaction_count >= 1);

    let stepped =
        position::step_owned_with_cache(reaction_combat, &frame.actions[abacus_idx], cache)
            .unwrap();
    assert!(stepped.state.die.locked);
    assert_eq!(stepped.decision_window(), DecisionWindow::Reaction);

    // Case B: Chance boundary during IntentEffects is preserved in committed preview.
    let strike = bg.cards["BGStrike_R"].clone();
    let mut copies = BTreeMap::new();
    let mut deck = Vec::new();
    for i in 1..=7 {
        let id = format!("s{i}");
        copies.insert(id.clone(), strike.key.clone());
        deck.push(id);
    }
    let catalog = Catalog::new(vec![strike], copies).unwrap();
    let mut actors = BTreeMap::new();
    actors.insert(
        "p".to_owned(),
        Actor::new(ActorRole::Player, 40, 40).unwrap(),
    );
    actors.insert(
        "e1".to_owned(),
        Actor::new(ActorRole::Enemy, 12, 12).unwrap(),
    );
    let mut state = State::new(actors, 7).unwrap();
    let mut zones = Zones::new();
    zones.draw = deck;
    state.put_zones("p", zones).unwrap();

    let mut rules = BTreeMap::new();
    rules.insert(
        "e1".to_owned(),
        die_pattern_with_intent(Rule::Effect(Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(Target::Binding("row_player".to_owned())),
            amount: Quantity::literal("count", 1),
            source: None,
        })),
    );
    let chance_combat = Combat::new(
        state,
        catalog,
        "p".to_owned(),
        vec!["e1".to_owned()],
        rules,
        CombatOptions {
            relics: vec![bg.relics["BGTheAbacus"].clone()],
            ..CombatOptions::default()
        },
    )
    .unwrap();
    let (chance_combat, _) = chance_combat.start().unwrap();
    assert_eq!(chance_combat.phase, CombatPhase::DieModify);

    let frame =
        position::previews_with_cache(&chance_combat, cache, FrameOptions::default()).unwrap();
    let abacus_idx = frame
        .actions
        .iter()
        .position(|a| matches!(a, CombatActionRef::DieControl { .. }))
        .unwrap();
    assert_eq!(
        frame.previews[abacus_idx].consequence.status,
        "requires_chance"
    );
    assert_eq!(
        frame.previews[abacus_idx].consequence.boundary["op"],
        "draw"
    );
}

#[test]
fn standalone_ml_runner_advances_out_of_die_modify() {
    let bg = load_catalog();
    let (combat, known) = build_die_modify_combat(&bg, 7, &["BGTheAbacus"], &["BGGamblersBrew"]);
    let test_case = TacticalCase {
        suite: TacticalSuite::ActOne,
        character: Some(Character::Ironclad),
        variant: "die_modify_fixture".to_owned(),
        seed: 7,
        combat,
        rng: Rng::new(77),
        deck: known.deck.clone(),
        max_loss: 0,
        min_damage: 0,
    };

    let model = zero_model(tactical_vocab().vocab_size());
    let search_cfg = SearchConfig {
        simulations: 4,
        depth: 8,
        exploration: 1.4,
        dirichlet_noise: false,
        frame_options: FrameOptions::default(),
    };

    let collected =
        tactical_collect_episode(&bg, &test_case, &model, &search_cfg, 80, true).unwrap();
    assert!(
        matches!(collected, TacticalEpisodeResult::Completed { .. }),
        "expected standalone tactical_collect_episode to complete without truncating in DieModify"
    );

    for policy in [
        TacticalEvalPolicy::Random,
        TacticalEvalPolicy::Greedy,
        TacticalEvalPolicy::DirectPolicy(&model),
        TacticalEvalPolicy::Mcts {
            model: &model,
            search: search_cfg,
        },
    ] {
        let row = tactical_evaluate_case(&bg, &test_case, &policy, 80).unwrap();
        assert!(
            !row.truncated,
            "expected standalone tactical_evaluate_case to finish without truncating"
        );
    }
}

struct AdversarialDieCampaignDriver {
    die_modify_decisions: usize,
}

impl CampaignDriver for AdversarialDieCampaignDriver {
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
        let n = frame.actions.len().max(1);
        Ok(SearchGuideOutput {
            policy: vec![1.0 / (n as f64); frame.actions.len()],
            value: [0.5, 0.5],
        })
    }

    fn record_tactical(&mut self, _frame: &PositionFrame) -> Result<Self::TacticalRecord, String> {
        Ok(())
    }

    fn predict_tactical_direct(
        &mut self,
        combat: &Combat,
        actions: &[CombatActionRef],
        _previews: &[ActionPreview],
        _cache: &StaticObservationCache,
    ) -> Result<SearchGuideOutput, String> {
        if combat.phase == CombatPhase::DieModify {
            self.die_modify_decisions += 1;
            return adversarial_die_guide(combat, actions);
        }
        let n = actions.len().max(1);
        Ok(SearchGuideOutput {
            policy: vec![1.0 / (n as f64); actions.len()],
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
fn campaign_runner_and_replay_match_with_committed_combat_die_choices() {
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
    // Advance past any initial Neow/item setup until items are settled, then equip BGTheAbacus + BGGamblersBrew.
    for _ in 0..10 {
        if run.items.settled() {
            break;
        }
        let legal = run.legal_actions().unwrap();
        run = run.step(&legal[0]).unwrap();
    }
    let abacus = bg.relics["BGTheAbacus"].clone();
    run.items.equip(abacus, None).unwrap();
    let brew = bg.potions["BGGamblersBrew"].clone();
    let owner = run.items.owner.clone();
    run.items
        .state
        .potions
        .entry(owner)
        .or_default()
        .items
        .push(brew.clone());
    let mut potion_pool = default_potion_pool(&bg).unwrap();
    potion_pool.push(brew);

    let initial_run = run.clone();
    let mut driver = AdversarialDieCampaignDriver {
        die_modify_decisions: 0,
    };
    let config = RunnerConfig {
        limit: 40,
        combat_limit: 150,
        evaluation: true,
        collect: true,
        search: SearchConfig {
            simulations: 4,
            depth: 12,
            exploration: 1.4,
            dirichlet_noise: false,
            frame_options: FrameOptions::default(),
        },
        potion_pool: Some(potion_pool),
    };

    let result = run_campaign_loop(run, Rng::new(7), &mut driver, &config).unwrap();
    assert!(
        driver.die_modify_decisions > 0,
        "expected campaign to exercise DieModify"
    );
    assert_ne!(
        result.final_run.combat.as_ref().map(|c| c.phase),
        Some(CombatPhase::DieModify),
        "campaign should not stall in DieModify"
    );

    let strategic_indices: Vec<usize> = match &result.capped_strategic {
        Some(indices) => indices.clone(),
        None => result.strategic.iter().map(|d| d.selected).collect(),
    };
    let mut combat_lists: Vec<Vec<usize>> = result
        .combats
        .iter()
        .map(|c| c.decisions.iter().map(|d| d.selected).collect())
        .collect();
    if let Some(pending) = &result.pending_combat {
        combat_lists.push(pending.clone());
    }

    let replayed = replay_actions(
        initial_run,
        strategic_indices,
        combat_lists,
        config.limit,
        config.combat_limit,
    )
    .unwrap();
    assert_eq!(result.status, replayed.status);
    assert_eq!(result.steps, replayed.steps);
    assert_eq!(
        summary_from_result(&result).unwrap(),
        summary_from_result(&replayed).unwrap()
    );
    assert_eq!(result.final_run.phase, replayed.final_run.phase);
    assert_eq!(result.final_run.floor, replayed.final_run.floor);
}

#[test]
fn seeded_campaign_playback_matches_recorded_summary_and_outcome() {
    let bg = load_catalog();
    let model = CampaignModel {
        strategic: zero_model(strategic_vocab().vocab_size()),
        tactical: zero_model(tactical_vocab().vocab_size()),
    };
    let cfg = CampaignConfig {
        character: CharacterSelection::Ironclad,
        ascension: 0,
        simulations: 2,
        depth: 8,
        evaluation: true,
        max_decisions: Some(60),
        ..CampaignConfig::new(101)
    };
    let out = play_campaign(Arc::clone(&bg), &model, &cfg).unwrap();
    let raw: serde_json::Value = serde_json::from_str(&out.raw_episode_json).unwrap();
    let strategic_indices: Vec<usize> = if raw[2]
        .as_array()
        .and_then(|a| a.first())
        .is_some_and(serde_json::Value::is_array)
    {
        raw[2]
            .as_array()
            .unwrap()
            .iter()
            .map(|row| row[1].as_u64().unwrap() as usize)
            .collect()
    } else {
        serde_json::from_value(raw[2].clone()).unwrap()
    };
    let combat_lists: Vec<Vec<usize>> = raw[3]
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
    let summary_val = out.summary.to_json_value();

    let trace = campaign_playback(
        bg,
        101,
        CharacterSelection::Ironclad,
        0,
        &strategic_indices,
        &combat_lists,
        Some(&summary_val),
    )
    .expect("seeded campaign playback must match recorded summary");
    assert_eq!(trace["summary"]["decisions"], out.summary.decisions);
}
