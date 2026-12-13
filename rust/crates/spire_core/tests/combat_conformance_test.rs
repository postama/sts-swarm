mod common;

use std::collections::BTreeMap;

use serde_json::Value;

use common::consequence_schema::ConsequenceJson;
use common::diff_helpers::{
    assert_combat_codec_eq, assert_consequence_eq, canonicalize_json,
    extract_combat_snapshot_summary, phase_to_str,
};
use common::fixtures::{
    load_fixture, CombatFixtureAction, CombatFixtureSuite, CombatSnapshotSummary,
};
use common::oracle::{CharacterCombatSpec, ElixirOracle};

use spire_core::ast::{
    CardCopy, CardMove, CardRef, ChooseOption, Condition, DieControl, Effect, EffectTarget,
    EnemySelection, Program, Quantity, Rule, RunItemEffect, RunItemHandoff, Scry, StructTag,
    Target, Trigger,
};
use spire_core::catalog::{BoardGameCatalog, Card, Catalog, EnemyMove, EnemyPattern, Power, Relic};
use spire_core::codec;
use spire_core::combat::{CombatOptions, CombatTransition, DecisionWindow};
use spire_core::consequence::Consequence;
use spire_core::enemies::m2b_host;
use spire_core::events::{simple_trigger, EventType, Reactions};
use spire_core::powers::{PowerChangeOps, RelicOps};
use spire_core::rng::Rng;
use spire_core::state::{State, Zones};
use spire_core::types::{
    Action, Actor, ActorRole, Combat, CombatAction, CombatPhase, Die, Outcome, PotionInventory,
    RuntimeRule,
};

fn load_bg_catalog() -> BoardGameCatalog {
    let path = ElixirOracle::repo_root()
        .join("rust")
        .join("data")
        .join("board_game_catalog.json");
    let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
    BoardGameCatalog::from_json(&raw).expect("parse board_game_catalog.json")
}

fn outcome_to_str(outcome: Outcome) -> &'static str {
    match outcome {
        Outcome::Ongoing => "ongoing",
        Outcome::Won => "won",
        Outcome::Lost => "lost",
    }
}

fn q(unit: &str, value: i64) -> Quantity {
    Quantity::literal(unit, value)
}

fn empty_power(key: &str) -> Power {
    Power {
        struct_tag: StructTag::default(),
        key: key.to_owned(),
        triggers: Vec::new(),
        max_stacks: None,
        card_rules: Vec::new(),
        card_bonuses: Vec::new(),
        hit_bonuses: Vec::new(),
        orb_modifiers: Vec::new(),
        card_block_bonus: None,
        active: None,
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
        trigger_resolution: "scaled".to_owned(),
        duration: "combat".to_owned(),
        expiry: None,
        death_arrival: Vec::new(),
        enemy_recovery: None,
        regrowth: None,
        escape_gold_cost: None,
        attack_retaliation: None,
        facing_role: None,
        restriction: None,
    }
}

fn empty_relic(key: &str, abilities: Power) -> Relic {
    Relic {
        struct_tag: StructTag::default(),
        key: key.to_owned(),
        abilities,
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

fn simple_card(key: &str, cost: i64, kind: &str, target: &str, body: Rule, playable: bool) -> Card {
    Card {
        struct_tag: StructTag::default(),
        key: key.to_owned(),
        cost: spire_core::ast::CardCostSpec::Fixed(q("energy", cost)),
        printed_cost: None,
        kind: kind.to_owned(),
        body: Box::new(body),
        upgrade: None,
        rarity: None,
        character: None,
        on_scry_discard: None,
        on_draw: None,
        on_master_deck_remove: None,
        target: target.to_owned(),
        destination: if kind == "power" {
            "powers".to_owned()
        } else {
            "discard".to_owned()
        },
        playable,
        copyable: true,
        replayable: true,
        copyable_by_history: true,
        unplayable_destination: "discard".to_owned(),
        play_condition: Condition::always(),
        retain: false,
        ethereal: false,
        exhaust_destination: "exhaust".to_owned(),
        intrinsic: Vec::new(),
        tags: Vec::new(),
        contains_strike: false,
        recoverable_from_exhaust: false,
        purgeable: true,
    }
}

fn simple_move(body: Rule) -> EnemyMove {
    EnemyMove {
        struct_tag: StructTag::default(),
        body: Box::new(body),
        next_index: None,
        facing: None,
        sleep_until: None,
        faces: Vec::new(),
        intent: Box::new(Rule::empty_sequence()),
        branches: Vec::new(),
        acts_last: false,
    }
}

fn fixed_pattern(body: Rule) -> EnemyPattern {
    EnemyPattern {
        struct_tag: StructTag::default(),
        script: vec![simple_move(body)],
        die_moves: Vec::new(),
        loop_start: Some(0),
        setup: Box::new(Rule::empty_sequence()),
    }
}

fn attack_target_rule(target: Target, damage: i64) -> Rule {
    Rule::Program(Program::Hits {
        source: Target::Binding("self".to_owned()),
        targets: spire_core::ast::HitTargets::Targets(vec![target]),
        amounts: vec![q("damage", damage)],
        count: q("count", 1),
        kind: "ordinary".to_owned(),
    })
}

fn encode_action_val(action: &CombatAction) -> Value {
    let s = codec::encode_combat_action(action).expect("encode combat action");
    serde_json::from_str(&s).expect("parse encoded combat action")
}

fn encode_combat_val(combat: &Combat) -> Value {
    let s = codec::encode_combat(combat).expect("encode combat");
    serde_json::from_str(&s).expect("parse encoded combat")
}

fn rust_consequence_json(combat: &Combat, action: &CombatAction) -> ConsequenceJson {
    let cons = Consequence::preview(combat, action)
        .unwrap_or_else(|e| panic!("Consequence::preview failed: {e}"));
    let val = serde_json::to_value(&cons).expect("serialize Consequence");
    serde_json::from_value(val).expect("deserialize ConsequenceJson")
}

fn assert_legal_actions_match(
    oracle: &mut ElixirOracle,
    combat: &Combat,
    elixir_combat: &Value,
    ctx: &str,
) -> Vec<CombatAction> {
    let rust_actions = combat
        .legal_actions()
        .unwrap_or_else(|e| panic!("Rust legal_actions failed ({ctx}): {e}"));
    let rust_encoded: Vec<Value> = rust_actions.iter().map(encode_action_val).collect();
    let elixir_actions = oracle.legal_actions(elixir_combat);
    assert_eq!(
        canonicalize_json(&Value::Array(rust_encoded)),
        canonicalize_json(&Value::Array(elixir_actions)),
        "legal_actions mismatch ({ctx})"
    );
    for action in &rust_actions {
        assert!(
            combat
                .is_legal_action(action)
                .expect("is_legal_action should succeed"),
            "legal action reported illegal ({ctx}): {action:?}"
        );
    }
    rust_actions
}

fn assert_preview_parity(
    oracle: &mut ElixirOracle,
    combat: &Combat,
    elixir_combat: &Value,
    action: &CombatAction,
    ctx: &str,
) {
    let action_val = encode_action_val(action);

    // 1. Consequence::preview parity
    let rust_cons = rust_consequence_json(combat, action);
    let elixir_cons = oracle.preview_consequence(elixir_combat, &action_val);
    assert_consequence_eq(&rust_cons, &elixir_cons, ctx);

    // 2. Combat::preview_transition parity
    let rust_pt = combat
        .clone()
        .preview_transition(action)
        .unwrap_or_else(|e| panic!("Rust preview_transition failed ({ctx}): {e}"));
    let elixir_pt = oracle.preview_transition(elixir_combat, &action_val);

    let (rust_status, rust_pt_combat, rust_blocked_op) = match &rust_pt {
        CombatTransition::Resolved { combat, .. } => ("resolved", combat, None),
        CombatTransition::RequiresChoice { combat, .. } => ("requires_choice", combat, None),
        CombatTransition::RequiresRunChoice { combat, .. } => ("requires_run_choice", combat, None),
        CombatTransition::RequiresChance {
            combat,
            blocked_effect,
            ..
        } => ("requires_chance", combat, Some(blocked_effect.op.as_str())),
    };

    assert_eq!(
        rust_status, elixir_pt.status,
        "preview_transition status mismatch ({ctx})"
    );
    if let Some(op) = rust_blocked_op {
        let elixir_op = elixir_pt
            .blocked_effect
            .as_ref()
            .and_then(|b| b.get("op"))
            .and_then(Value::as_str);
        assert_eq!(
            Some(op),
            elixir_op,
            "preview_transition blocked_effect.op mismatch ({ctx})"
        );
    }
    assert_combat_codec_eq(
        rust_pt_combat,
        &elixir_pt.combat,
        &format!("{ctx} [preview_transition.combat]"),
    );

    // 3. Consequence::preview_with_transition consistency
    let (cons2, pt2) = Consequence::preview_with_transition(combat, action)
        .expect("preview_with_transition should succeed");
    assert_eq!(
        serde_json::from_value::<ConsequenceJson>(serde_json::to_value(cons2).unwrap()).unwrap(),
        rust_cons,
        "preview_with_transition consequence mismatch ({ctx})"
    );
    assert_eq!(
        pt2, rust_pt,
        "preview_with_transition transition mismatch ({ctx})"
    );
}

fn lockstep_step(
    oracle: &mut ElixirOracle,
    combat: Combat,
    elixir_combat: &Value,
    action: &CombatAction,
    ctx: &str,
) -> (Combat, Value) {
    assert_legal_actions_match(oracle, &combat, elixir_combat, ctx);
    assert_preview_parity(oracle, &combat, elixir_combat, action, ctx);

    let action_val = encode_action_val(action);
    let (next_rust, _trace) = combat
        .step(action)
        .unwrap_or_else(|e| panic!("Rust Combat::step failed ({ctx}): {e}"));
    let next_elixir = oracle.step(elixir_combat, &action_val);

    assert_combat_codec_eq(
        &next_rust,
        &next_elixir.combat,
        &format!("{ctx} [step.combat]"),
    );
    assert_eq!(
        phase_to_str(next_rust.phase),
        next_elixir.phase,
        "phase mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.turn as u64, next_elixir.turn,
        "turn mismatch ({ctx})"
    );
    assert_eq!(
        outcome_to_str(next_rust.state.outcome()),
        next_elixir.outcome,
        "outcome mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.state.rng.state(),
        next_elixir.rng_state,
        "rng.state mismatch ({ctx})"
    );

    let next_elixir_legal = oracle.legal_actions(&next_elixir.combat);
    let next_rust_legal: Vec<Value> = next_rust
        .legal_actions()
        .expect("next legal_actions")
        .iter()
        .map(encode_action_val)
        .collect();
    assert_eq!(
        canonicalize_json(&Value::Array(next_rust_legal)),
        canonicalize_json(&Value::Array(next_elixir_legal)),
        "post-step legal_actions mismatch ({ctx})"
    );

    (next_rust, next_elixir.combat)
}

fn validate_and_sync_with_elixir(oracle: &mut ElixirOracle, combat: &Combat, ctx: &str) -> Value {
    let encoded = encode_combat_val(combat);
    let validated = oracle.validate_codec("combat", &encoded);
    assert_combat_codec_eq(combat, &validated, ctx);
    validated
}

fn fixture_action_to_combat(action: &CombatFixtureAction) -> CombatAction {
    match action {
        CombatFixtureAction::Play { copy, target } => CombatAction::Play(
            Action::play_card(copy.clone(), target.clone(), None).expect("valid fixture action"),
        ),
        CombatFixtureAction::EndTurn => CombatAction::EndTurn,
    }
}

fn combat_actions_to_fixture(actions: &[CombatAction]) -> Vec<CombatFixtureAction> {
    actions
        .iter()
        .map(|a| match a {
            CombatAction::Play(play) => CombatFixtureAction::Play {
                copy: play.copy.clone(),
                target: play.target.clone(),
            },
            CombatAction::EndTurn => CombatFixtureAction::EndTurn,
            other => panic!("unexpected non-fixture action in combat.json replay: {other:?}"),
        })
        .collect()
}

fn assert_snapshot_eq(
    actual: &CombatSnapshotSummary,
    expected: &CombatSnapshotSummary,
    overrides: Option<&BTreeMap<String, Value>>,
    ctx: &str,
) {
    let expected_block = overrides
        .and_then(|ov| ov.get("block"))
        .and_then(Value::as_i64)
        .unwrap_or(expected.block);

    assert_eq!(actual.turn, expected.turn, "turn ({ctx})");
    assert_eq!(actual.hp, expected.hp, "hp ({ctx})");
    assert_eq!(actual.block, expected_block, "block ({ctx})");
    assert_eq!(actual.energy, expected.energy, "energy ({ctx})");
    assert_eq!(actual.enemy_hp, expected.enemy_hp, "enemy_hp ({ctx})");
    assert_eq!(
        actual.enemy_block, expected.enemy_block,
        "enemy_block ({ctx})"
    );
    assert_eq!(actual.hand, expected.hand, "hand ({ctx})");
    assert_eq!(actual.draw, expected.draw, "draw ({ctx})");
    assert_eq!(actual.discard, expected.discard, "discard ({ctx})");
    assert_eq!(actual.exhaust, expected.exhaust, "exhaust ({ctx})");
    assert_eq!(actual.powers, expected.powers, "powers ({ctx})");
    assert_eq!(actual.rng_state, expected.rng_state, "rng_state ({ctx})");
    assert_eq!(actual.die_face, expected.die_face, "die_face ({ctx})");
    assert_eq!(actual.die_locked, expected.die_locked, "die_locked ({ctx})");
    assert_eq!(actual.winner, expected.winner, "winner ({ctx})");
    assert_eq!(actual.legal, expected.legal, "legal ({ctx})");
}

#[test]
fn fixture_combat_json_full_replay_and_consequence_parity() {
    let suite: CombatFixtureSuite = load_fixture("combat.json");
    assert_eq!(suite.schema_version, 1);
    assert!(!suite.cases.is_empty());

    let mut oracle = ElixirOracle::shared();

    for (case_idx, case) in suite.cases.iter().enumerate() {
        let built = oracle.build_combat_test_fixture(case.seed, case.hp, case.initial_block, true);
        let mut elixir_combat = built.combat.clone();
        let combat_str = serde_json::to_string(&elixir_combat).unwrap();
        let mut combat = codec::decode_combat(&combat_str)
            .unwrap_or_else(|e| panic!("decode combat.json case {case_idx}: {e}"));

        assert_combat_codec_eq(
            &combat,
            &elixir_combat,
            &format!("combat.json case {case_idx} initial"),
        );

        let initial_legal = assert_legal_actions_match(
            &mut oracle,
            &combat,
            &elixir_combat,
            &format!("combat.json case {case_idx} initial"),
        );
        let initial_summary =
            extract_combat_snapshot_summary(&combat, combat_actions_to_fixture(&initial_legal));
        assert_snapshot_eq(
            &initial_summary,
            &case.initial,
            None,
            &format!("combat.json case {case_idx} initial snapshot"),
        );

        for (step_idx, step) in case.steps.iter().enumerate() {
            let ctx = format!("combat.json case {case_idx} step {step_idx}");
            let action = fixture_action_to_combat(&step.action);

            let (mut next_rust, mut next_elixir) =
                lockstep_step(&mut oracle, combat, &elixir_combat, &action, &ctx);

            // Mirror `combat_test.exs` `finish_discards/1`
            let mut discard_i = 0usize;
            while next_rust.decision_window() == DecisionWindow::Discard {
                let legal = next_rust.legal_actions().expect("discard legal actions");
                let discard_action = legal
                    .first()
                    .unwrap_or_else(|| panic!("expected discard action ({ctx})"))
                    .clone();
                assert!(matches!(discard_action, CombatAction::Discard(_)));
                let (r, e) = lockstep_step(
                    &mut oracle,
                    next_rust,
                    &next_elixir,
                    &discard_action,
                    &format!("{ctx} discard {discard_i}"),
                );
                next_rust = r;
                next_elixir = e;
                discard_i += 1;
            }

            let post_legal = next_rust.legal_actions().expect("post-step legal actions");
            let actual_summary =
                extract_combat_snapshot_summary(&next_rust, combat_actions_to_fixture(&post_legal));
            assert_snapshot_eq(
                &actual_summary,
                &step.after,
                step.rule_after_overrides.as_ref(),
                &ctx,
            );

            combat = next_rust;
            elixir_combat = next_elixir;
        }
    }
}

#[test]
fn combat_test_parity_victory_combat_end_window_and_choose_option() {
    let mut oracle = ElixirOracle::shared();
    let built = oracle.build_combat_test_fixture(0, 5, None, false);
    let base_str = serde_json::to_string(&built.combat).unwrap();
    let base = codec::decode_combat(&base_str).unwrap();

    let mut state = base.state.clone();
    let mut enemy = state.actor("enemy").unwrap().clone();
    enemy.hp = 2;
    state.put_actor("enemy", enemy).unwrap();
    let mut player = state.actor("player").unwrap().clone();
    player.hp = 5;
    player.energy = 3;
    state.put_actor("player", player).unwrap();
    let mut zones = Zones::new();
    zones.hand = vec!["hit".to_owned()];
    state.put_zones("player", zones).unwrap();
    state.die = Die {
        initial: Some(1),
        face: Some(1),
        locked: true,
        pending: None,
    };

    let heal_choice = Rule::ChooseOption(ChooseOption {
        owner: Target::Id("player".to_owned()),
        options: vec![
            Rule::Effect(Effect {
                op: "heal".to_owned(),
                target: EffectTarget::Target(Target::Id("player".to_owned())),
                amount: q("hp", 2),
                source: None,
            }),
            Rule::Effect(Effect {
                op: "heal".to_owned(),
                target: EffectTarget::Target(Target::Id("player".to_owned())),
                amount: q("hp", 3),
                source: None,
            }),
        ],
    });
    let mut relic_power = empty_power("victory-heal");
    relic_power.triggers.push(simple_trigger(
        EventType::CombatEnd,
        RuntimeRule::Ast(heal_choice),
        None,
        None,
    ));
    let relic = empty_relic("victory-heal", relic_power);
    let state = RelicOps::install(state, "player", &relic, &m2b_host()).unwrap();

    let combat = Combat::new(
        state,
        base.catalog.clone(),
        base.player.clone(),
        base.enemy_order.clone(),
        (*base.enemy_rules).clone(),
        CombatOptions {
            phase: Some(CombatPhase::Play),
            turn: Some(1),
            ..CombatOptions::default()
        },
    )
    .unwrap();

    let elixir_combat = validate_and_sync_with_elixir(&mut oracle, &combat, "victory-heal init");

    let attack =
        CombatAction::Play(Action::play_card("hit", Some("enemy".to_owned()), None).unwrap());
    let (ending, ending_elix) = lockstep_step(
        &mut oracle,
        combat,
        &elixir_combat,
        &attack,
        "combat_end trigger",
    );
    assert_eq!(ending.phase, CombatPhase::CombatEnd);

    let rx_actions = ending.legal_actions().unwrap();
    assert_eq!(rx_actions.len(), 1);
    assert!(matches!(rx_actions[0], CombatAction::Reaction(_)));

    let (choosing, choosing_elix) = lockstep_step(
        &mut oracle,
        ending,
        &ending_elix,
        &rx_actions[0],
        "combat_end reaction",
    );
    assert_eq!(choosing.decision_window(), DecisionWindow::Choice);

    let (won, won_elix) = lockstep_step(
        &mut oracle,
        choosing,
        &choosing_elix,
        &CombatAction::ChooseOption(1),
        "combat_end choose_option(1)",
    );
    assert_eq!(won.phase, CombatPhase::Won);
    assert_eq!(won.state.actor("player").unwrap().hp, 8);
    assert_eq!(
        won.state
            .reactions
            .combat_uses
            .values()
            .copied()
            .collect::<Vec<_>>(),
        vec![1]
    );
    assert_legal_actions_match(&mut oracle, &won, &won_elix, "won terminal");
}

#[test]
fn combat_test_parity_simultaneous_start_reactions_and_end_turn_discard_ethereal() {
    let mut oracle = ElixirOracle::shared();

    // Part 1: `turn_start` + `combat_start` simultaneous reactions from `Combat::start`
    let built = oracle.build_combat_test_fixture(0, 10, None, false);
    let mut combat = codec::decode_combat(&serde_json::to_string(&built.combat).unwrap()).unwrap();

    let turn_trig = simple_trigger(
        EventType::TurnStart,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Id("player".to_owned())),
            amount: Quantity {
                struct_tag: StructTag::default(),
                unit: "block".to_owned(),
                expression: spire_core::ast::QuantityExpr::As(Box::new(Quantity {
                    struct_tag: StructTag::default(),
                    unit: "count".to_owned(),
                    expression: spire_core::ast::QuantityExpr::Resource(
                        Target::Id("player".to_owned()),
                        "hand_count".to_owned(),
                    ),
                })),
            },
            source: None,
        })),
        None,
        None,
    );
    let combat_trig = simple_trigger(
        EventType::CombatStart,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_energy".to_owned(),
            target: EffectTarget::Target(Target::Id("player".to_owned())),
            amount: q("energy", 1),
            source: None,
        })),
        None,
        None,
    );
    combat.state = Reactions::register(combat.state, "turn".to_owned(), turn_trig).unwrap();
    combat.state = Reactions::register(combat.state, "combat".to_owned(), combat_trig).unwrap();

    let setup_elix =
        validate_and_sync_with_elixir(&mut oracle, &combat, "simultaneous start setup");
    let (started_rust, _) = combat.start().unwrap();
    let started_elix = oracle.start(&setup_elix);
    assert_combat_codec_eq(&started_rust, &started_elix.combat, "Combat::start parity");

    let legal = assert_legal_actions_match(
        &mut oracle,
        &started_rust,
        &started_elix.combat,
        "simultaneous start reactions",
    );
    assert_eq!(legal.len(), 2);
    assert!(legal.iter().all(|a| matches!(a, CombatAction::Reaction(_))));
    assert_eq!(started_rust.state.zones("player").unwrap().hand.len(), 3);

    let turn_rx_id = started_rust
        .state
        .reactions
        .pending
        .iter()
        .find(|r| r.trigger == "turn")
        .expect("turn reaction")
        .id;
    let (after_turn_rx, _) = lockstep_step(
        &mut oracle,
        started_rust,
        &started_elix.combat,
        &CombatAction::Reaction(turn_rx_id),
        "resolve turn_start reaction",
    );
    assert_eq!(after_turn_rx.state.actor("player").unwrap().block, 3);

    // Part 2: `end_turn` reactions precede Discard, and Play is forbidden during Discard
    let built2 = oracle.build_combat_test_fixture(0, 10, None, false);
    let mut combat2 =
        codec::decode_combat(&serde_json::to_string(&built2.combat).unwrap()).unwrap();
    let end_trig = simple_trigger(
        EventType::TurnEnd,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(Target::Id("player".to_owned())),
            amount: q("block", 2),
            source: None,
        })),
        None,
        None,
    );
    combat2.state = Reactions::register(combat2.state, "end".to_owned(), end_trig).unwrap();
    let setup2_elix = validate_and_sync_with_elixir(&mut oracle, &combat2, "end_turn setup");
    let (c2, _) = combat2.start().unwrap();
    let c2_elix = oracle.start(&setup2_elix);
    assert_combat_codec_eq(&c2, &c2_elix.combat, "end_turn start");

    let hand = c2.state.zones("player").unwrap().hand.clone();
    let (ending, ending_elix) = lockstep_step(
        &mut oracle,
        c2,
        &c2_elix.combat,
        &CombatAction::EndTurn,
        "end_turn before reaction",
    );
    assert_eq!(ending.phase, CombatPhase::Discard);

    let rx = ending.legal_actions().unwrap();
    assert_eq!(rx.len(), 1);
    let (discarding, discarding_elix) = lockstep_step(
        &mut oracle,
        ending,
        &ending_elix,
        &rx[0],
        "end_turn reaction",
    );
    let expected_discards: Vec<CombatAction> =
        hand.iter().cloned().map(CombatAction::Discard).collect();
    assert_eq!(discarding.legal_actions().unwrap(), expected_discards);

    let chosen = hand.last().unwrap().clone();
    let (after_discard, _) = lockstep_step(
        &mut oracle,
        discarding,
        &discarding_elix,
        &CombatAction::Discard(chosen.clone()),
        "manual discard",
    );
    assert_eq!(
        after_discard.state.zones("player").unwrap().discard,
        vec![chosen]
    );
    let forbidden_play =
        CombatAction::Play(Action::play_card(hand[0].clone(), None, None).unwrap());
    assert!(!after_discard.is_legal_action(&forbidden_play).unwrap());
    assert!(after_discard.clone().step(&forbidden_play).is_err());
    assert_eq!(
        after_discard
            .clone()
            .preview_transition_if_legal(&forbidden_play)
            .unwrap(),
        None
    );

    // Part 3: Ethereal exhaust + `end_protected` draw protection during Discard
    let bg = load_bg_catalog();
    let strike = bg.cards["BGStrike_R"].clone();
    let dazed = bg.cards["BGDazed"].clone();
    let defend = bg.cards["BGDefend_R"].clone();
    let mut copies = BTreeMap::new();
    copies.insert("s1".to_owned(), strike.key.clone());
    copies.insert("dz1".to_owned(), dazed.key.clone());
    copies.insert("d1".to_owned(), defend.key.clone());
    copies.insert("s2".to_owned(), strike.key.clone());
    let catalog = Catalog::new(vec![strike, dazed, defend], copies).unwrap();

    let mut actors = BTreeMap::new();
    actors.insert(
        "p".to_owned(),
        Actor::new(ActorRole::Player, 40, 40).unwrap(),
    );
    actors.insert(
        "e1".to_owned(),
        Actor::new(ActorRole::Enemy, 20, 20).unwrap(),
    );
    let mut state = State::new(actors, 9).unwrap();
    let mut z = Zones::new();
    z.hand = vec!["s1".to_owned(), "dz1".to_owned()];
    z.draw = vec!["s2".to_owned(), "d1".to_owned()];
    z.known_top = vec!["d1".to_owned()];
    state.put_zones("p", z).unwrap();
    let draw_on_exhaust = simple_trigger(
        EventType::CardExhausted,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(Target::Id("p".to_owned())),
            amount: q("count", 1),
            source: None,
        })),
        Some(Target::Id("p".to_owned())),
        None,
    );
    state = Reactions::register(state, "dark_embrace".to_owned(), draw_on_exhaust).unwrap();
    state.die = Die {
        initial: Some(1),
        face: Some(1),
        locked: true,
        pending: None,
    };

    let mut rules = BTreeMap::new();
    rules.insert(
        "e1".to_owned(),
        fixed_pattern(attack_target_rule(Target::Binding("target".to_owned()), 3)),
    );

    let eth_combat = Combat::new(
        state,
        catalog,
        "p".to_owned(),
        vec!["e1".to_owned()],
        rules,
        CombatOptions {
            phase: Some(CombatPhase::Play),
            turn: Some(1),
            hand_size: Some(1),
            ..CombatOptions::default()
        },
    )
    .unwrap();
    let eth_elix = validate_and_sync_with_elixir(&mut oracle, &eth_combat, "ethereal init");

    let (eth1, eth1_elix) = lockstep_step(
        &mut oracle,
        eth_combat,
        &eth_elix,
        &CombatAction::EndTurn,
        "ethereal end_turn",
    );
    let rx1 = eth1.legal_actions().unwrap();
    assert_eq!(rx1.len(), 1);
    let (eth2, eth2_elix) = lockstep_step(
        &mut oracle,
        eth1,
        &eth1_elix,
        &rx1[0],
        "ethereal exhaust reaction",
    );
    assert_eq!(eth2.ethereal_reactions.len(), 1);
    let rx2 = eth2.legal_actions().unwrap();
    let (eth3, eth3_elix) = lockstep_step(
        &mut oracle,
        eth2,
        &eth2_elix,
        &rx2[0],
        "dark embrace draw during discard",
    );
    assert_eq!(eth3.end_protected, vec!["d1".to_owned()]);
    assert_eq!(
        eth3.legal_actions().unwrap(),
        vec![CombatAction::Discard("s1".to_owned())]
    );
    let (eth4, _) = lockstep_step(
        &mut oracle,
        eth3,
        &eth3_elix,
        &CombatAction::Discard("s1".to_owned()),
        "discard non-protected s1 -> turn 2",
    );
    assert_eq!(eth4.turn, 2);
    assert!(eth4
        .state
        .zones("p")
        .unwrap()
        .hand
        .contains(&"d1".to_owned()));
}

#[test]
fn combat_test_parity_end_turn_chance_boundary_block_reset_and_enemy_start_kill() {
    let mut oracle = ElixirOracle::shared();

    // Part 1: Post-enemy next-turn draws remain unknown behind chance & separate player/enemy block reset
    let built = oracle.build_combat_test_fixture(0, 10, None, true);
    let mut combat = codec::decode_combat(&serde_json::to_string(&built.combat).unwrap()).unwrap();
    let mut z = combat.state.zones("player").unwrap().clone();
    z.discard.extend(z.hand.drain(..));
    combat.state.put_zones("player", z).unwrap();
    combat.state.actor_mut("player").unwrap().block = 3;
    combat.state.actor_mut("enemy").unwrap().block = 5;

    let elix_combat = validate_and_sync_with_elixir(&mut oracle, &combat, "end_turn block reset");
    let cons = rust_consequence_json(&combat, &CombatAction::EndTurn);
    assert_eq!(cons.status, "requires_chance");
    assert_eq!(cons.boundary["op"], "draw");
    assert_eq!(cons.boundary["unknown_draws_remaining"], 3);
    assert_eq!(cons.actors["player"].delta.as_ref().unwrap().hp, 0);
    assert_eq!(cons.actors["player"].delta.as_ref().unwrap().block, -3);
    assert_eq!(cons.actors["enemy"].delta.as_ref().unwrap().block, -5);
    assert!(cons.end_turn.as_ref().unwrap().reached_end_of_enemy_turn);

    let (next, _) = lockstep_step(
        &mut oracle,
        combat,
        &elix_combat,
        &CombatAction::EndTurn,
        "end_turn across enemy turn",
    );
    assert_eq!(next.turn, 2);
    assert_eq!(next.phase, CombatPhase::Play);
    assert_eq!(next.state.actor("player").unwrap().hp, 10);
    assert_eq!(next.state.actor("player").unwrap().energy, 3);

    // Part 2: `enemy_turn_start` reaction killing acting enemy skips `enemy_body`
    let built2 = oracle.build_combat_test_fixture(0, 10, None, true);
    let base = codec::decode_combat(&serde_json::to_string(&built2.combat).unwrap()).unwrap();
    let mut state = base.state.clone();
    let mut z2 = state.zones("player").unwrap().clone();
    z2.discard.extend(z2.hand.drain(..));
    state.put_zones("player", z2).unwrap();
    state.actors.insert(
        "second".to_owned(),
        Actor::new(ActorRole::Enemy, 5, 5).unwrap(),
    );
    state.enemy_layout.rows.insert("second".to_owned(), 0);

    let kill_trig = simple_trigger(
        EventType::EnemyTurnStart,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "damage".to_owned(),
            target: EffectTarget::Target(Target::Id("enemy".to_owned())),
            amount: q("damage", 99),
            source: None,
        })),
        Some(Target::Id("enemy".to_owned())),
        None,
    );
    state = Reactions::register(state, "interrupt".to_owned(), kill_trig).unwrap();

    let mut rules = (*base.enemy_rules).clone();
    let enemy_rule = rules["enemy"].clone();
    rules.insert("second".to_owned(), enemy_rule);

    let combat2 = Combat::new(
        state,
        base.catalog,
        "player".to_owned(),
        vec!["enemy".to_owned(), "second".to_owned()],
        rules,
        CombatOptions {
            phase: Some(CombatPhase::Play),
            turn: Some(1),
            hand_size: Some(3),
            ..CombatOptions::default()
        },
    )
    .unwrap();
    let elix2 = validate_and_sync_with_elixir(&mut oracle, &combat2, "enemy_turn_start init");

    let (paused, paused_elix) = lockstep_step(
        &mut oracle,
        combat2,
        &elix2,
        &CombatAction::EndTurn,
        "enemy_turn_start pause",
    );
    assert_eq!(paused.phase, CombatPhase::EnemyBody);
    assert_eq!(paused.acting_enemy.as_deref(), Some("enemy"));

    let rx = paused.legal_actions().unwrap();
    assert_eq!(rx.len(), 1);
    let (resumed, _) = lockstep_step(
        &mut oracle,
        paused,
        &paused_elix,
        &rx[0],
        "enemy_turn_start kill reaction",
    );
    assert_eq!(resumed.phase, CombatPhase::Play);
    assert_eq!(resumed.turn, 2);
    assert_eq!(resumed.state.actor("enemy").unwrap().hp, 0);
    assert_eq!(resumed.state.actor("player").unwrap().hp, 8);
}

fn build_consequence_test_combat(
    body: Rule,
    attack: bool,
    enemy_hp: i64,
    seed: i64,
    zones: Zones,
    on_draw_put_back: bool,
) -> Combat {
    let own = Target::Binding("self".to_owned());
    let target = Target::Binding("target".to_owned());

    let test_card = simple_card(
        "test",
        1,
        if attack { "attack" } else { "skill" },
        if attack { "enemy" } else { "none" },
        body,
        true,
    );

    let mut known_card = simple_card("known", 0, "status", "none", Rule::empty_sequence(), true);
    if on_draw_put_back {
        known_card.on_draw = Some(Box::new(Rule::CardMove(CardMove {
            owner: own.clone(),
            card: CardRef::Binding("source".to_owned()),
            from: "hand".to_owned(),
            to: "draw".to_owned(),
            reason: "effect".to_owned(),
        })));
    } else {
        known_card.on_draw = Some(Box::new(Rule::Effect(Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("hp", 1),
            source: None,
        })));
    }

    let mut card_a = simple_card("a", 0, "skill", "none", Rule::empty_sequence(), true);
    card_a.intrinsic.push(Trigger {
        struct_tag: StructTag::default(),
        event: "card_drawn".to_owned(),
        body: Box::new(Rule::Effect(Effect {
            op: "gain_energy".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("energy", 2),
            source: None,
        })),
        actor: Some(own.clone()),
        actor_role: None,
        card: Some(CardRef::Binding("source".to_owned())),
        card_filter: None,
        max_per_turn: None,
        max_per_combat: None,
        condition: Condition::always(),
        resolution_condition: Condition::always(),
    });

    let card_b = simple_card("b", 0, "skill", "none", Rule::empty_sequence(), true);

    let cards = vec![test_card, known_card, card_a, card_b];
    let copies: BTreeMap<String, String> = cards
        .iter()
        .map(|c| (c.key.clone(), c.key.clone()))
        .collect();
    let catalog = Catalog::new(cards, copies).unwrap();

    let mut player = Actor::new(ActorRole::Player, 8, 10).unwrap();
    player.energy = 3;
    player.block = 19;
    player.weak = 1;

    let mut enemy = Actor::new(ActorRole::Enemy, enemy_hp, 7).unwrap();
    enemy.block = 2;
    enemy.vulnerable = 2;

    let mut actors = BTreeMap::new();
    actors.insert("p".to_owned(), player);
    actors.insert("e".to_owned(), enemy);

    let mut state = State::new(actors, seed).unwrap();
    state.put_zones("p", zones).unwrap();
    state.die = Die {
        initial: Some(2),
        face: Some(2),
        locked: true,
        pending: None,
    };

    let mut rules = BTreeMap::new();
    rules.insert("e".to_owned(), fixed_pattern(attack_target_rule(target, 2)));

    Combat::new(
        state,
        catalog,
        "p".to_owned(),
        vec!["e".to_owned()],
        rules,
        CombatOptions {
            phase: Some(CombatPhase::Play),
            turn: Some(1),
            ..CombatOptions::default()
        },
    )
    .unwrap()
}

#[test]
fn consequence_test_parity_arithmetic_known_draw_poison_and_scry() {
    let mut oracle = ElixirOracle::shared();
    let own = Target::Binding("self".to_owned());
    let target = Target::Binding("target".to_owned());

    // 1. Per-hit arithmetic, block_discarded_from_grants, weak/vulnerable consumed, lethal tokens_cleared
    let body = Rule::Program(Program::Sequence(vec![
        Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("block", 4),
            source: None,
        }),
        Rule::Effect(Effect {
            op: "lose_hp".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("hp", 2),
            source: None,
        }),
        Rule::Effect(Effect {
            op: "heal".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("hp", 1),
            source: None,
        }),
        Rule::Program(Program::Hits {
            source: own.clone(),
            targets: spire_core::ast::HitTargets::Targets(vec![target]),
            amounts: vec![q("damage", 3)],
            count: q("count", 2),
            kind: "ordinary".to_owned(),
        }),
    ]));

    let mut z1 = Zones::new();
    z1.hand = vec!["test".to_owned()];
    let attack_action =
        CombatAction::Play(Action::play_card("test", Some("e".to_owned()), None).unwrap());

    let c1 = build_consequence_test_combat(body.clone(), true, 7, 0, z1.clone(), false);
    let elix1 = validate_and_sync_with_elixir(&mut oracle, &c1, "consequence hit arithmetic");
    let (_, _) = lockstep_step(&mut oracle, c1, &elix1, &attack_action, "hit arithmetic");

    let c_lethal = build_consequence_test_combat(body, true, 3, 0, z1, false);
    let elix_lethal = validate_and_sync_with_elixir(&mut oracle, &c_lethal, "consequence lethal");
    assert_preview_parity(
        &mut oracle,
        &c_lethal,
        &elix_lethal,
        &attack_action,
        "lethal tokens_cleared",
    );

    // 2. Known draw + on_draw callback + hidden suffix chance boundary, plus all-known requires_reaction
    let play_action = CombatAction::Play(Action::play_card("test", None, None).unwrap());
    let draw_body = Rule::Program(Program::Sequence(vec![
        Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("block", 4),
            source: None,
        }),
        Rule::Effect(Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("count", 2),
            source: None,
        }),
        Rule::Effect(Effect {
            op: "gain_energy".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("energy", 5),
            source: None,
        }),
    ]));
    let mut z_partial = Zones::new();
    z_partial.hand = vec!["test".to_owned()];
    z_partial.draw = vec!["a".to_owned(), "b".to_owned(), "known".to_owned()];
    z_partial.known_top = vec!["known".to_owned()];
    let c_partial = build_consequence_test_combat(draw_body.clone(), false, 7, 0, z_partial, false);
    let elix_partial = validate_and_sync_with_elixir(&mut oracle, &c_partial, "partial known draw");
    assert_preview_parity(
        &mut oracle,
        &c_partial,
        &elix_partial,
        &play_action,
        "partial known draw",
    );

    let mut z_known = Zones::new();
    z_known.hand = vec!["test".to_owned()];
    z_known.draw = vec!["a".to_owned(), "known".to_owned()];
    z_known.known_top = vec!["known".to_owned(), "a".to_owned()];
    let c_known = build_consequence_test_combat(draw_body, false, 7, 0, z_known, false);
    let elix_known = validate_and_sync_with_elixir(&mut oracle, &c_known, "all known draw");
    assert_preview_parity(
        &mut oracle,
        &c_known,
        &elix_known,
        &play_action,
        "all known draw reaction",
    );

    // 3. `on_draw` putting known card back on top remains visible to second draw
    let mut z_putback = Zones::new();
    z_putback.hand = vec!["test".to_owned()];
    z_putback.draw = vec!["a".to_owned(), "b".to_owned(), "known".to_owned()];
    z_putback.known_top = vec!["known".to_owned()];
    let c_putback = build_consequence_test_combat(
        Rule::Effect(Effect {
            op: "draw".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("count", 2),
            source: None,
        }),
        false,
        7,
        0,
        z_putback,
        true,
    );
    let elix_putback = validate_and_sync_with_elixir(&mut oracle, &c_putback, "on_draw put back");
    assert_preview_parity(
        &mut oracle,
        &c_putback,
        &elix_putback,
        &play_action,
        "on_draw put back",
    );

    // 4. Scarce AoE poison allocation boundary
    let mut z_poison = Zones::new();
    z_poison.hand = vec!["test".to_owned()];
    let aoe_poison = Rule::Effect(Effect {
        op: "apply_poison".to_owned(),
        target: EffectTarget::Selection(EnemySelection {
            struct_tag: StructTag::default(),
            scope: "all_enemies".to_owned(),
            anchor: None,
            trait_name: None,
        }),
        amount: q("poison", 1),
        source: None,
    });
    let mut c_poison = build_consequence_test_combat(aoe_poison, false, 7, 0, z_poison, false);
    c_poison.state.actors.insert(
        "other".to_owned(),
        Actor::new(ActorRole::Enemy, 8, 8).unwrap(),
    );
    c_poison
        .state
        .enemy_layout
        .rows
        .insert("other".to_owned(), 0);
    c_poison.enemy_order.push("other".to_owned());
    c_poison
        .enemy_rules
        .insert("other".to_owned(), fixed_pattern(Rule::empty_sequence()));
    c_poison
        .enemy_tracks
        .insert("other".to_owned(), c_poison.enemy_tracks["e"].clone());
    c_poison.state.poison.insert("e".to_owned(), 29);
    c_poison.state.reactions.triggers.insert(
        "@poison/proc".to_owned(),
        simple_trigger(
            EventType::TurnEnd,
            RuntimeRule::Poison(spire_core::ast::Poison {}),
            None,
            None,
        ),
    );
    spire_core::enemies::EnemyIntentOps::sync(&mut c_poison).unwrap();
    let elix_poison = validate_and_sync_with_elixir(&mut oracle, &c_poison, "scarce AoE poison");
    assert_preview_parity(
        &mut oracle,
        &c_poison,
        &elix_poison,
        &play_action,
        "scarce AoE poison",
    );

    // 5. Scry hidden chance vs visible choice
    let scry_rule = Rule::Scry(Scry {
        owner: own,
        count: q("count", 2),
    });
    let mut z_scry_hidden = Zones::new();
    z_scry_hidden.hand = vec!["test".to_owned()];
    z_scry_hidden.draw = vec!["a".to_owned(), "b".to_owned(), "known".to_owned()];
    z_scry_hidden.known_top = vec!["known".to_owned()];
    let c_scry_hidden =
        build_consequence_test_combat(scry_rule.clone(), false, 7, 0, z_scry_hidden, false);
    let elix_scry_hidden =
        validate_and_sync_with_elixir(&mut oracle, &c_scry_hidden, "scry hidden");
    assert_preview_parity(
        &mut oracle,
        &c_scry_hidden,
        &elix_scry_hidden,
        &play_action,
        "scry hidden chance",
    );

    let mut z_scry_vis = Zones::new();
    z_scry_vis.hand = vec!["test".to_owned()];
    z_scry_vis.draw = vec!["a".to_owned(), "b".to_owned(), "known".to_owned()];
    z_scry_vis.known_top = vec!["known".to_owned(), "b".to_owned()];
    let c_scry_vis = build_consequence_test_combat(scry_rule, false, 7, 0, z_scry_vis, false);
    let elix_scry_vis = validate_and_sync_with_elixir(&mut oracle, &c_scry_vis, "scry visible");
    let (scrying, scrying_elix) = lockstep_step(
        &mut oracle,
        c_scry_vis,
        &elix_scry_vis,
        &play_action,
        "scry visible choice",
    );
    assert_eq!(scrying.decision_window(), DecisionWindow::Choice);
    let _ = lockstep_step(
        &mut oracle,
        scrying,
        &scrying_elix,
        &CombatAction::ChooseScryDiscards(vec!["b".to_owned()]),
        "scry choose discard",
    );
}

#[test]
fn consequence_test_parity_die_controls_queued_reactions_card_history_and_active_abilities() {
    let mut oracle = ElixirOracle::shared();
    let bg = load_bg_catalog();
    let own = Target::Binding("self".to_owned());

    // 1. DieControl relics (`BGTheAbacus`, `BGToolbox`, `BoardGame:BGTheDieRelic`) + `reroll` + `select` + `LockDie`
    let mut c_die =
        build_consequence_test_combat(Rule::empty_sequence(), false, 7, 0, Zones::new(), false);
    c_die.phase = CombatPhase::DieModify;
    c_die.state.die.locked = false;
    c_die.state.die.face = Some(3);
    c_die.state.die.initial = Some(3);
    c_die.state.die_controls.insert(
        "reroll".to_owned(),
        DieControl {
            struct_tag: StructTag::default(),
            mode: "reroll".to_owned(),
            delta: 0,
            max_uses: 1,
            condition: Condition::always(),
        },
    );
    let mut select_relic = empty_relic("selector-relic", empty_power("selector-power"));
    select_relic.die_control = Some(DieControl {
        struct_tag: StructTag::default(),
        mode: "select".to_owned(),
        delta: 0,
        max_uses: 1,
        condition: Condition::always(),
    });
    for relic in [
        bg.relics["BGTheAbacus"].clone(),
        bg.relics["BGToolbox"].clone(),
        bg.relics["BoardGame:BGTheDieRelic"].clone(),
        select_relic,
    ] {
        c_die.state = RelicOps::install(c_die.state, "p", &relic, &m2b_host()).unwrap();
    }
    let elix_die = validate_and_sync_with_elixir(&mut oracle, &c_die, "die controls init");

    let reroll_action = CombatAction::DieControl {
        id: "reroll".to_owned(),
        choice: None,
    };
    assert_preview_parity(
        &mut oracle,
        &c_die,
        &elix_die,
        &reroll_action,
        "die reroll chance",
    );

    let die_legal = c_die.legal_actions().unwrap();
    let abacus_action = die_legal
        .iter()
        .find(|a| matches!(a, CombatAction::DieControl { id, choice: None } if id != "reroll"))
        .expect("BGTheAbacus die_control action")
        .clone();
    let (c_die2, elix_die2) = lockstep_step(
        &mut oracle,
        c_die,
        &elix_die,
        &abacus_action,
        "die adjust BGTheAbacus",
    );
    let select_action = c_die2
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| {
            matches!(
                a,
                CombatAction::DieControl {
                    choice: Some(6),
                    ..
                }
            )
        })
        .expect("select 6 die_control action");
    let (c_die3, elix_die3) = lockstep_step(
        &mut oracle,
        c_die2,
        &elix_die2,
        &select_action,
        "die select 6",
    );
    let _ = lockstep_step(
        &mut oracle,
        c_die3,
        &elix_die3,
        &CombatAction::LockDie,
        "lock die",
    );

    // 2. Queued reactions multiplicities + HistoryCopy `card_history` slot rebasing + active Power & Relic
    let mut z_rx = Zones::new();
    z_rx.hand = vec!["test".to_owned(), "a".to_owned()];
    z_rx.retained = vec!["test".to_owned()];
    z_rx.retain_grants = vec!["a".to_owned()];
    z_rx.free_grants = vec!["test".to_owned()];
    z_rx.cost_discounts.insert("a".to_owned(), 2);
    z_rx.discard = vec!["b".to_owned(), "known".to_owned()];

    let mut c_rx = build_consequence_test_combat(Rule::empty_sequence(), false, 7, 0, z_rx, false);

    let mut trig_power = empty_power("rename-me");
    trig_power.triggers.push(Trigger {
        struct_tag: StructTag::default(),
        event: "card_played".to_owned(),
        body: Box::new(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("block", 1),
            source: None,
        })),
        actor: None,
        actor_role: None,
        card: None,
        card_filter: None,
        max_per_turn: Some(2),
        max_per_combat: None,
        condition: Condition::always(),
        resolution_condition: Condition::always(),
    });
    let (s1, _) = PowerChangeOps::resolve(
        c_rx.state,
        &spire_core::ast::PowerChange {
            op: "apply_power".to_owned(),
            owner: Target::Id("p".to_owned()),
            power: Box::new(trig_power),
            amount: q("count", 1),
        },
        &m2b_host(),
    )
    .unwrap();
    c_rx.state = s1;

    // Schedule a second reaction with HistoryCopy so `card_history` rebasing is exercised in `queued_reactions`
    let hist_card = c_rx.catalog.card("a").unwrap().clone();
    c_rx.state
        .card_history
        .push(spire_core::types::CardHistoryEntry {
            id: 1,
            owner: "p".to_owned(),
            source: Some("a".to_owned()),
            card: hist_card,
            x_energy: 0,
            fixed_zero: false,
        });
    c_rx.state.next_card_history = 2;
    let hist_rule = RuntimeRule::CardCopy(CardCopy {
        op: "play_history_card_copy".to_owned(),
        owner: Target::Id("p".to_owned()),
        source: None,
        target: None,
        copy: None,
        kind: None,
        x_energy: Some(q("energy", 0)),
        retained_last_turn: Some(q("count", 0)),
        eligibility: Some(spire_core::card_play::history_copy_eligible_filter()),
        history: Some(1),
    });
    let (s2, _) = Reactions::schedule(
        c_rx.state,
        simple_trigger(EventType::CardPlayed, hist_rule, None, None),
    )
    .unwrap();
    c_rx.state = s2;

    // Also install an active Power (`ActivatePower`) and active Relic (`UseRelic`)
    let mut act_power = empty_power("active-power");
    let mut act_trig = simple_trigger(
        EventType::TurnEnd,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_block".to_owned(),
            target: EffectTarget::Target(own.clone()),
            amount: q("block", 1),
            source: None,
        })),
        Some(own.clone()),
        None,
    );
    act_trig.max_per_turn = Some(1);
    act_power.active = Some(act_trig);
    let (s3, _) = PowerChangeOps::resolve(
        c_rx.state,
        &spire_core::ast::PowerChange {
            op: "apply_power".to_owned(),
            owner: Target::Id("p".to_owned()),
            power: Box::new(act_power),
            amount: q("count", 1),
        },
        &m2b_host(),
    )
    .unwrap();
    c_rx.state = s3;

    let mut act_relic_power = empty_power("active-relic");
    let mut act_relic_trig = simple_trigger(
        EventType::ActivateItem,
        RuntimeRule::Ast(Rule::Effect(Effect {
            op: "gain_energy".to_owned(),
            target: EffectTarget::Target(own),
            amount: q("energy", 1),
            source: None,
        })),
        Some(Target::Binding("self".to_owned())),
        None,
    );
    act_relic_trig.max_per_combat = Some(1);
    act_relic_power.active = Some(act_relic_trig);
    let act_relic = empty_relic("active-relic", act_relic_power);
    c_rx.state = RelicOps::install(c_rx.state, "p", &act_relic, &m2b_host()).unwrap();
    c_rx.end_protected = vec!["a".to_owned()];

    let elix_rx = validate_and_sync_with_elixir(&mut oracle, &c_rx, "queued reactions + active");
    let play_test = CombatAction::Play(Action::play_card("test", None, None).unwrap());
    assert_preview_parity(
        &mut oracle,
        &c_rx,
        &elix_rx,
        &play_test,
        "queued reactions multiplicities + history_slot",
    );

    // Step active power and active relic
    let legal = c_rx.legal_actions().unwrap();
    let act_power_action = legal
        .iter()
        .find(|a| matches!(a, CombatAction::ActivatePower(_)))
        .expect("ActivatePower legal")
        .clone();
    let (c_rx2, elix_rx2) = lockstep_step(
        &mut oracle,
        c_rx,
        &elix_rx,
        &act_power_action,
        "activate power",
    );
    let use_relic_action = c_rx2
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| matches!(a, CombatAction::UseRelic(_)))
        .expect("UseRelic legal");
    let _ = lockstep_step(
        &mut oracle,
        c_rx2,
        &elix_rx2,
        &use_relic_action,
        "use active relic",
    );
}

#[test]
fn combat_conformance_facing_potion_rewards_outside_combat_and_run_handoff() {
    let mut oracle = ElixirOracle::shared();
    let bg = load_bg_catalog();

    // 1. `ChooseFacing` (`FaceRow`) + `distinct_enemy_rows` on `"BoardGame:Shield and Spear"`
    let mut ss_spec = CharacterCombatSpec::new("ironclad", 0, "BoardGame:Shield and Spear", 7);
    ss_spec.started = false;
    let built_ss = oracle.build_character_combat(&ss_spec);
    let mut rust_ss =
        codec::decode_combat(&serde_json::to_string(&built_ss.combat).unwrap()).unwrap();
    // Ensure distinct_enemy_rows requirement passes (rows are 0 and 1) and test start -> ChooseFacing
    let (started_ss, _) = rust_ss.clone().start().unwrap();
    let elix_started_ss = oracle.start(&built_ss.combat);
    assert_combat_codec_eq(
        &started_ss,
        &elix_started_ss.combat,
        "Shield & Spear start -> ChooseFacing",
    );
    assert_eq!(started_ss.phase, CombatPhase::ChooseFacing);
    let facing_legal = assert_legal_actions_match(
        &mut oracle,
        &started_ss,
        &elix_started_ss.combat,
        "Shield & Spear ChooseFacing",
    );
    assert_eq!(
        facing_legal,
        vec![CombatAction::FaceRow(0), CombatAction::FaceRow(1)]
    );
    let (faced_ss, _) = lockstep_step(
        &mut oracle,
        started_ss,
        &elix_started_ss.combat,
        &CombatAction::FaceRow(1),
        "Shield & Spear FaceRow(1)",
    );
    assert_eq!(faced_ss.phase, CombatPhase::Play);
    assert_eq!(
        faced_ss.state.enemy_layout.player_rows.get("player"),
        Some(&1)
    );

    // Also verify `distinct_enemy_rows` error when both enemies share a row
    let second_enemy = rust_ss.enemy_order[1].clone();
    rust_ss.state.enemy_layout.rows.insert(second_enemy, 0);
    assert!(rust_ss.start().is_err());

    // 2. `Won`-phase potion reward offers (`ClaimPotionOffer`, `SkipPotionOffer`, `DiscardPotion`) + `outside_combat` potion use
    let mut built_pot = oracle.build_combat_test_fixture(0, 5, None, true);
    let mut pot_combat =
        codec::decode_combat(&serde_json::to_string(&built_pot.combat).unwrap()).unwrap();
    pot_combat.state.actor_mut("enemy").unwrap().hp = 0;
    pot_combat.phase = CombatPhase::Won;
    pot_combat.state.potions.insert(
        "player".to_owned(),
        PotionInventory::new(
            vec![
                bg.potions["BGBloodPotion"].clone(),
                bg.potions["BGFire Potion"].clone(),
                bg.potions["BGBlock Potion"].clone(),
            ],
            3,
        )
        .unwrap(),
    );
    pot_combat.state.potion_offers.insert(
        "player".to_owned(),
        vec![
            bg.potions["BGEnergy Potion"].clone(),
            bg.potions["BGSwift Potion"].clone(),
        ],
    );
    let pot_elix = validate_and_sync_with_elixir(&mut oracle, &pot_combat, "won potion offers");

    // In Won phase, BGBloodPotion (`outside_combat: true`) is usable (`combat: false`), plus DiscardPotion & SkipPotionOffer
    let (pot1, pot1_elix) = lockstep_step(
        &mut oracle,
        pot_combat,
        &pot_elix,
        &CombatAction::UsePotion(0),
        "won outside_combat BGBloodPotion",
    );
    assert_eq!(pot1.state.actor("player").unwrap().hp, 7);

    // Now inventory has 2/3 potions -> ClaimPotionOffer(0) is legal!
    let (pot2, pot2_elix) = lockstep_step(
        &mut oracle,
        pot1,
        &pot1_elix,
        &CombatAction::ClaimPotionOffer(0),
        "won ClaimPotionOffer(0)",
    );
    assert_eq!(pot2.state.potions["player"].items.len(), 3);

    // DiscardPotion(1) then SkipPotionOffer(0)
    let (pot3, pot3_elix) = lockstep_step(
        &mut oracle,
        pot2,
        &pot2_elix,
        &CombatAction::DiscardPotion(1),
        "won DiscardPotion(1)",
    );
    let (pot4, _) = lockstep_step(
        &mut oracle,
        pot3,
        &pot3_elix,
        &CombatAction::SkipPotionOffer(0),
        "won SkipPotionOffer(0)",
    );
    assert!(pot4.state.potion_offers.is_empty());

    // 3. `RunItemHandoff` (`RequiresRunChoice`) + `Combat::resume_run_item`
    built_pot = oracle.build_combat_test_fixture(0, 8, None, true);
    let mut handoff_combat =
        codec::decode_combat(&serde_json::to_string(&built_pot.combat).unwrap()).unwrap();
    let handoff = RunItemHandoff {
        owner: Target::Binding("self".to_owned()),
        effect: RunItemEffect {
            struct_tag: StructTag::default(),
            op: "courier".to_owned(),
            amount: None,
            filter: None,
            minimum: 0,
        },
        suspended_frames: 0,
    };
    let mut relic_power = empty_power("handoff_relic");
    let mut handoff_trig = simple_trigger(
        EventType::ActivateItem,
        RuntimeRule::Ast(Rule::RunItemHandoff(handoff)),
        Some(Target::Binding("self".to_owned())),
        None,
    );
    handoff_trig.max_per_combat = Some(1);
    relic_power.active = Some(handoff_trig);
    let relic = empty_relic("HandoffRelic", relic_power);
    handoff_combat.state =
        RelicOps::install(handoff_combat.state, "player", &relic, &m2b_host()).unwrap();
    let handoff_elix =
        validate_and_sync_with_elixir(&mut oracle, &handoff_combat, "run_item_handoff init");

    let use_handoff = handoff_combat
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| matches!(a, CombatAction::UseRelic(_)))
        .expect("UseRelic handoff action");

    let (mut suspended, _) = lockstep_step(
        &mut oracle,
        handoff_combat,
        &handoff_elix,
        &use_handoff,
        "run_item_handoff suspend",
    );
    assert!(suspended.state.run_item_request.is_some());
    assert!(suspended.legal_actions().unwrap().is_empty());

    suspended.state.run_item_request = None;
    let cleared_elix =
        validate_and_sync_with_elixir(&mut oracle, &suspended, "run_item_handoff cleared");
    let (resumed_rust, _) = suspended.resume_run_item().unwrap();
    let resumed_elix = oracle.resume_run_item(&cleared_elix);
    assert_combat_codec_eq(
        &resumed_rust,
        &resumed_elix.combat,
        "Combat::resume_run_item parity",
    );
    assert_legal_actions_match(
        &mut oracle,
        &resumed_rust,
        &resumed_elix.combat,
        "after resume_run_item",
    );
}

#[test]
fn combat_conformance_regrowth_darklings_and_recovery_awakened_one() {
    let mut oracle = ElixirOracle::shared();

    // 1. `"BoardGame:3 Darklings"` (`EnemyRegrowth`)
    let mut dark_spec = CharacterCombatSpec::new("ironclad", 0, "BoardGame:3 Darklings", 17);
    dark_spec.extra_cards = vec!["BGBludgeon+".to_owned(), "BGBludgeon+".to_owned()];
    let built_dark = oracle.build_character_combat(&dark_spec);
    let mut dark =
        codec::decode_combat(&serde_json::to_string(&built_dark.combat).unwrap()).unwrap();

    // Set first darkling to low HP and clear hand/draw with a lethal attack card so we defeat 1 darkling then end turn
    let first_darkling = dark.enemy_order[0].clone();
    dark.state.actor_mut(&first_darkling).unwrap().hp = 1;
    let bg = load_bg_catalog();
    let strike = bg.cards["BGStrike_R"].clone();
    let strike_copy = dark.catalog.instantiate(&mut dark.state, strike).unwrap();
    let mut z = dark.state.zones("player").unwrap().clone();
    z.hand = vec![strike_copy.clone()];
    z.discard.clear();
    dark.state.put_zones("player", z).unwrap();

    let dark_elix = validate_and_sync_with_elixir(&mut oracle, &dark, "3 Darklings regrowth init");
    let kill_one = CombatAction::Play(
        Action::play_card(strike_copy, Some(first_darkling.clone()), None).unwrap(),
    );
    let (after_kill, after_kill_elix) =
        lockstep_step(&mut oracle, dark, &dark_elix, &kill_one, "kill 1 darkling");
    assert_eq!(after_kill.state.actor(&first_darkling).unwrap().hp, 0);
    assert!(after_kill.state.regrowing.contains_key(&first_darkling));

    // End turn -> StartTurn restores defeated darkling via EnemyRegrowthOps::restore
    let (mut regrown, mut regrown_elix) = lockstep_step(
        &mut oracle,
        after_kill,
        &after_kill_elix,
        &CombatAction::EndTurn,
        "end turn -> darkling regrowth",
    );
    while regrown.decision_window() == DecisionWindow::Reaction {
        let rx = regrown.legal_actions().unwrap()[0].clone();
        let (r, e) = lockstep_step(&mut oracle, regrown, &regrown_elix, &rx, "darklings rx");
        regrown = r;
        regrown_elix = e;
    }
    assert_eq!(regrown.turn, 2);
    assert!(regrown.state.actor(&first_darkling).unwrap().hp > 0);
    assert!(regrown.state.regrowing.is_empty());

    // 2. `"BoardGame:Awakened One"` (`EnemyArrival` death_arrival -> summons phase 2 boss on StartTurn)
    let awk_spec = CharacterCombatSpec::new("ironclad", 0, "BoardGame:Awakened One", 23);
    let built_awk = oracle.build_character_combat(&awk_spec);
    let mut awk = codec::decode_combat(&serde_json::to_string(&built_awk.combat).unwrap()).unwrap();
    let boss_id = awk
        .state
        .enemy_layout
        .bosses
        .first()
        .expect("Awakened One boss ID")
        .clone();
    awk.state.actor_mut(&boss_id).unwrap().hp = 1;
    let strike2 = bg.cards["BGStrike_R"].clone();
    let strike2_copy = awk.catalog.instantiate(&mut awk.state, strike2).unwrap();
    let mut z_awk = awk.state.zones("player").unwrap().clone();
    z_awk.hand = vec![strike2_copy.clone()];
    z_awk.discard.clear();
    awk.state.put_zones("player", z_awk).unwrap();

    let mut awk_elix =
        validate_and_sync_with_elixir(&mut oracle, &awk, "Awakened One arrival init");
    while awk.decision_window() == DecisionWindow::Reaction {
        let rx = awk.legal_actions().unwrap()[0].clone();
        let (r, e) = lockstep_step(&mut oracle, awk, &awk_elix, &rx, "Awakened One initial rx");
        awk = r;
        awk_elix = e;
    }
    let trigger_arrival =
        CombatAction::Play(Action::play_card(strike2_copy, Some(boss_id.clone()), None).unwrap());
    let (after_kill_boss, after_kill_boss_elix) = lockstep_step(
        &mut oracle,
        awk,
        &awk_elix,
        &trigger_arrival,
        "Awakened One phase 1 defeated -> death_arrival reserved",
    );
    assert_eq!(after_kill_boss.state.actor(&boss_id).unwrap().hp, 0);
    assert!(after_kill_boss.state.death_arrivals.contains_key(&boss_id));
    assert_eq!(after_kill_boss.state.outcome(), Outcome::Ongoing);

    let (mut phase2, mut phase2_elix) = lockstep_step(
        &mut oracle,
        after_kill_boss,
        &after_kill_boss_elix,
        &CombatAction::EndTurn,
        "Awakened One end turn -> phase 2 arrival",
    );
    while phase2.decision_window() == DecisionWindow::Reaction {
        let rx = phase2.legal_actions().unwrap()[0].clone();
        let (r, e) = lockstep_step(&mut oracle, phase2, &phase2_elix, &rx, "Awakened One p2 rx");
        phase2 = r;
        phase2_elix = e;
    }
    assert!(phase2.state.death_arrivals.is_empty());
    assert!(phase2
        .state
        .enemy_layout
        .bosses
        .contains(&"@summon/1".to_owned()));

    // 3. `"BoardGame:Champ"` (`EnemyRecovery` with `next_index` / `enemy_jumps`)
    let champ_spec = CharacterCombatSpec::new("ironclad", 0, "BoardGame:Champ", 29);
    let built_champ = oracle.build_character_combat(&champ_spec);
    let mut champ =
        codec::decode_combat(&serde_json::to_string(&built_champ.combat).unwrap()).unwrap();
    let champ_id = champ.enemy_order[0].clone();
    champ.state.actor_mut(&champ_id).unwrap().hp = 1;
    let strike3 = bg.cards["BGStrike_R"].clone();
    let strike3_copy = champ
        .catalog
        .instantiate(&mut champ.state, strike3)
        .unwrap();
    let mut z_champ = champ.state.zones("player").unwrap().clone();
    z_champ.hand = vec![strike3_copy.clone()];
    champ.state.put_zones("player", z_champ).unwrap();

    let champ_elix = validate_and_sync_with_elixir(&mut oracle, &champ, "Champ recovery init");
    let trigger_recovery =
        CombatAction::Play(Action::play_card(strike3_copy, Some(champ_id.clone()), None).unwrap());
    let (after_champ, _) = lockstep_step(
        &mut oracle,
        champ,
        &champ_elix,
        &trigger_recovery,
        "Champ phase 1 -> EnemyRecovery jump",
    );
    assert!(after_champ.state.actor(&champ_id).unwrap().hp > 1);
    assert_eq!(after_champ.enemy_tracks[&champ_id].forced_index, Some(3));

    // 4. `"BoardGame:Time Eater"` (`EnemyRecovery` with `clear: [weak, vulnerable]` + `strength`)
    let te_spec = CharacterCombatSpec::new("ironclad", 0, "BoardGame:Time Eater", 31);
    let built_te = oracle.build_character_combat(&te_spec);
    let mut te = codec::decode_combat(&serde_json::to_string(&built_te.combat).unwrap()).unwrap();
    let te_id = te.enemy_order[0].clone();
    te.state.actor_mut(&te_id).unwrap().hp = 1;
    te.state.actor_mut(&te_id).unwrap().weak = 1;
    te.state.actor_mut(&te_id).unwrap().vulnerable = 1;
    let strike4 = bg.cards["BGStrike_R"].clone();
    let strike4_copy = te.catalog.instantiate(&mut te.state, strike4).unwrap();
    let mut z_te = te.state.zones("player").unwrap().clone();
    z_te.hand = vec![strike4_copy.clone()];
    te.state.put_zones("player", z_te).unwrap();

    let te_elix = validate_and_sync_with_elixir(&mut oracle, &te, "Time Eater recovery init");
    let trigger_te =
        CombatAction::Play(Action::play_card(strike4_copy, Some(te_id.clone()), None).unwrap());
    let (after_te, _) = lockstep_step(
        &mut oracle,
        te,
        &te_elix,
        &trigger_te,
        "Time Eater phase 1 -> EnemyRecovery clear+strength",
    );
    assert!(after_te.state.actor(&te_id).unwrap().hp > 1);
    assert_eq!(after_te.state.actor(&te_id).unwrap().weak, 0);
    assert_eq!(after_te.state.actor(&te_id).unwrap().vulnerable, 0);
    assert!(after_te.state.actor(&te_id).unwrap().strength > 0);
}

fn run_conformance_rollout(
    oracle: &mut ElixirOracle,
    spec: CharacterCombatSpec,
    policy: &str,
    rollout_seed: i64,
    max_steps: usize,
    label: &str,
) {
    let built = oracle.build_character_combat(&spec);
    let mut elixir_combat = built.combat.clone();
    let mut combat = codec::decode_combat(&serde_json::to_string(&elixir_combat).unwrap())
        .unwrap_or_else(|e| panic!("decode combat ({label}): {e}"));

    if !spec.started {
        assert_eq!(combat.phase, CombatPhase::Setup);
        let (started_rust, _) = combat
            .start()
            .unwrap_or_else(|e| panic!("Combat::start failed ({label}): {e}"));
        let started_elix = oracle.start(&elixir_combat);
        assert_combat_codec_eq(
            &started_rust,
            &started_elix.combat,
            &format!("{label} start"),
        );
        combat = started_rust;
        elixir_combat = started_elix.combat;
    }

    assert_combat_codec_eq(&combat, &elixir_combat, &format!("{label} initial"));

    let mut rng = Rng::new(rollout_seed);
    let mut steps_run = 0usize;

    while steps_run < max_steps {
        let ctx = format!("{label} step {steps_run}");
        let legal = assert_legal_actions_match(oracle, &combat, &elixir_combat, &ctx);
        if legal.is_empty() {
            break;
        }

        let action = if policy == "first" {
            legal[0].clone()
        } else {
            let v = rng.next53() as f64 / ((1u64 << 53) as f64);
            let idx = (v * (legal.len() as f64)) as usize;
            legal[idx.min(legal.len() - 1)].clone()
        };

        let (next_rust, next_elixir) = lockstep_step(oracle, combat, &elixir_combat, &action, &ctx);
        combat = next_rust;
        elixir_combat = next_elixir;
        steps_run += 1;
    }

    assert!(steps_run > 0, "expected at least 1 step for {label}");
}

#[test]
fn seeded_rollouts_all_characters_ascension_0_to_13_and_diverse_encounters() {
    let mut oracle = ElixirOracle::shared();

    // 1. Cover every single Ascension level 0..=13 across all 4 characters and both policies
    let characters = ["ironclad", "silent", "defect", "watcher"];
    let encounters = [
        "BGCultist",
        "BoardGame:Jaw Worm (Easy)",
        "BoardGame:Gremlin Nob",
        "BoardGame:SlimeBoss",
        "BoardGame:TheGuardian",
        "BoardGame:Hexaghost",
        "BoardGame:Awakened One",
        "BoardGame:Centurion A",
        "BoardGame:Centurion B",
        "BoardGame:Looter",
        "BoardGame:3 Darklings",
        "BoardGame:Shield and Spear",
    ];

    for asc in 0u8..=13 {
        let character = characters[(asc as usize) % characters.len()];
        let encounter = encounters[(asc as usize) % encounters.len()];
        let mut spec = CharacterCombatSpec::new(character, asc, encounter, 100 + asc as i64);
        spec.started = asc % 3 != 0; // exercise both started=false (Combat::start) and started=true
        spec.burning_elite = asc == 13;
        spec.extra_relics = match character {
            "ironclad" => vec!["BGTheAbacus".to_owned(), "BGToolbox".to_owned()],
            "silent" => vec!["BGNinjaScroll".to_owned(), "BGTheAbacus".to_owned()],
            "defect" => vec!["BGToolbox".to_owned()],
            _ => vec!["BGTheAbacus".to_owned()],
        };
        spec.potions = vec!["BGFire Potion".to_owned(), "BGBlock Potion".to_owned()];
        spec.extra_cards = match character {
            "ironclad" => vec!["BGWhirlwind".to_owned(), "BGCarnage".to_owned()],
            "silent" => vec![
                "BGBladeDance".to_owned(),
                "BGDeadlyPoison".to_owned(),
                "BGCripplingCloud".to_owned(),
            ],
            "defect" => vec!["BGGlacier".to_owned(), "BGZap".to_owned()],
            _ => vec!["BGThirdEye".to_owned(), "BGFlyingSleeves".to_owned()],
        };

        let policy = if asc % 2 == 0 {
            "seeded_random"
        } else {
            "first"
        };
        run_conformance_rollout(
            &mut oracle,
            spec,
            policy,
            500 + asc as i64,
            18,
            &format!("{character} A{asc} {encounter} ({policy})"),
        );
    }

    // 2. Ensure all 4 characters hit A13 (including burning elite) and cover remaining special encounters & potions
    for (idx, &(character, encounter, potion)) in [
        ("ironclad", "BoardGame:Gremlin Nob", "BGExplosive Potion"),
        ("silent", "BoardGame:3 Darklings", "BGGamblersBrew"),
        ("defect", "BoardGame:TheGuardian", "BGEnergy Potion"),
        ("watcher", "BoardGame:Shield and Spear", "BGFairyPotion"),
    ]
    .iter()
    .enumerate()
    {
        let mut spec = CharacterCombatSpec::new(character, 13, encounter, 900 + idx as i64);
        spec.burning_elite = true;
        spec.potions = vec![potion.to_owned(), "BGFire Potion".to_owned()];
        spec.extra_relics = vec!["BGTheAbacus".to_owned(), "BGToolbox".to_owned()];
        spec.extra_cards = match character {
            "ironclad" => vec!["BGWhirlwind".to_owned(), "BGCarnage".to_owned()],
            "silent" => vec![
                "BGBladeDance".to_owned(),
                "BGBladeDance".to_owned(),
                "BGDeadlyPoison".to_owned(),
                "BGCripplingCloud".to_owned(),
            ],
            "defect" => vec!["BGGlacier".to_owned(), "BGDualcast".to_owned()],
            _ => vec![
                "BGThirdEye".to_owned(),
                "BGFlyingSleeves".to_owned(),
                "BGEruption".to_owned(),
            ],
        };
        run_conformance_rollout(
            &mut oracle,
            spec,
            "seeded_random",
            700 + idx as i64,
            18,
            &format!("A13 burning {character} vs {encounter}"),
        );
    }

    // 3. Verify Elixir's `rollout` op (first & seeded_random) replays identically in Rust step-for-step
    for policy in ["first", "seeded_random"] {
        let mut spec = CharacterCombatSpec::new("watcher", 5, "BoardGame:Hexaghost", 33);
        spec.extra_cards = vec!["BGThirdEye".to_owned(), "BGFlyingSleeves".to_owned()];
        spec.potions = vec!["BGFire Potion".to_owned()];
        let built = oracle.build_character_combat(&spec);
        let rollout = oracle.rollout(&built.combat, 16, policy, 77, true);
        let mut rust_combat =
            codec::decode_combat(&serde_json::to_string(&built.combat).unwrap()).unwrap();

        for (step_idx, step) in rollout.steps.iter().enumerate() {
            let ctx = format!("oracle.rollout({policy}) step {step_idx}");
            let rust_legal: Vec<Value> = rust_combat
                .legal_actions()
                .unwrap()
                .iter()
                .map(encode_action_val)
                .collect();
            assert_eq!(
                canonicalize_json(&Value::Array(rust_legal)),
                canonicalize_json(&Value::Array(step.legal_actions_before.clone())),
                "legal_actions_before mismatch ({ctx})"
            );

            let action: CombatAction =
                codec::decode_combat_action(&serde_json::to_string(&step.action).unwrap()).unwrap();
            let rust_cons = rust_consequence_json(&rust_combat, &action);
            let elix_cons = step.consequence.as_ref().expect("consequence included");
            assert_consequence_eq(&rust_cons, elix_cons, &ctx);

            let (next_rust, _) = rust_combat.step(&action).unwrap();
            assert_combat_codec_eq(&next_rust, &step.after.combat, &ctx);
            rust_combat = next_rust;
        }
        assert_combat_codec_eq(
            &rust_combat,
            &rollout.final_state.combat,
            &format!("oracle.rollout({policy}) final"),
        );
    }
}
