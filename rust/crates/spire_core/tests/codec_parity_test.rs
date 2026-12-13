mod common;

use serde_json::{json, Value};

use common::diff_helpers::canonicalize_json;
use common::fixtures::load_fixture_value;
use common::oracle::{CharacterCombatSpec, ElixirOracle};
use common::run_oracle::{build_board_game_run, RunSpec};
use spire_core::codec;
use spire_core::merchant::ShopAction;
use spire_core::run::{RunAction, RunPhase};
use spire_core::run_event::{EventAction, EventPayment};
use spire_core::run_items::{EncounterRewardKind, PurchaseDeckKind, RunItemAction};
use spire_core::run_rewards::{RewardAction, RewardClaim, RewardKind};
use spire_core::types::{Action, CombatAction};

const ALL_CODEC_KINDS: [&str; 16] = [
    "rule",
    "trigger",
    "enemy_pattern",
    "die_control",
    "card",
    "catalog",
    "action",
    "combat",
    "combat_action",
    "state",
    "potion",
    "relic",
    "run_item_action",
    "run_action",
    "run_items",
    "run",
];

fn encode_decode_roundtrip(kind: &str, json_str: &str) -> String {
    match kind {
        "rule" => codec::encode_rule(&codec::decode_rule(json_str).unwrap()).unwrap(),
        "trigger" => codec::encode_trigger(&codec::decode_trigger(json_str).unwrap()).unwrap(),
        "enemy_pattern" => {
            codec::encode_enemy_pattern(&codec::decode_enemy_pattern(json_str).unwrap()).unwrap()
        }
        "die_control" => {
            codec::encode_die_control(&codec::decode_die_control(json_str).unwrap()).unwrap()
        }
        "card" => codec::encode_card(&codec::decode_card(json_str).unwrap()).unwrap(),
        "catalog" => codec::encode_catalog(&codec::decode_catalog(json_str).unwrap()).unwrap(),
        "action" => codec::encode_action(&codec::decode_action(json_str).unwrap()).unwrap(),
        "combat" => codec::encode_combat(&codec::decode_combat(json_str).unwrap()).unwrap(),
        "combat_action" => {
            codec::encode_combat_action(&codec::decode_combat_action(json_str).unwrap()).unwrap()
        }
        "state" => codec::encode_state(&codec::decode_state(json_str).unwrap()).unwrap(),
        "potion" => codec::encode_potion(&codec::decode_potion(json_str).unwrap()).unwrap(),
        "relic" => codec::encode_relic(&codec::decode_relic(json_str).unwrap()).unwrap(),
        "run_item_action" => {
            codec::encode_run_item_action(&codec::decode_run_item_action(json_str).unwrap())
                .unwrap()
        }
        "run_action" => {
            codec::encode_run_action(&codec::decode_run_action(json_str).unwrap()).unwrap()
        }
        "run_items" => {
            codec::encode_run_items(&codec::decode_run_items(json_str).unwrap()).unwrap()
        }
        "run" => codec::encode_run(&codec::decode_run(json_str).unwrap()).unwrap(),
        other => panic!("unsupported codec kind: {other}"),
    }
}

fn decode_expect_err(kind: &str, json_str: &str) -> Result<(), String> {
    match kind {
        "rule" => codec::decode_rule(json_str).map(|_| ()),
        "trigger" => codec::decode_trigger(json_str).map(|_| ()),
        "enemy_pattern" => codec::decode_enemy_pattern(json_str).map(|_| ()),
        "die_control" => codec::decode_die_control(json_str).map(|_| ()),
        "card" => codec::decode_card(json_str).map(|_| ()),
        "catalog" => codec::decode_catalog(json_str).map(|_| ()),
        "action" => codec::decode_action(json_str).map(|_| ()),
        "combat" => codec::decode_combat(json_str).map(|_| ()),
        "combat_action" => codec::decode_combat_action(json_str).map(|_| ()),
        "state" => codec::decode_state(json_str).map(|_| ()),
        "potion" => codec::decode_potion(json_str).map(|_| ()),
        "relic" => codec::decode_relic(json_str).map(|_| ()),
        "run_item_action" => codec::decode_run_item_action(json_str).map(|_| ()),
        "run_action" => codec::decode_run_action(json_str).map(|_| ()),
        "run_items" => codec::decode_run_items(json_str).map(|_| ()),
        "run" => codec::decode_run(json_str).map(|_| ()),
        other => panic!("unsupported codec kind: {other}"),
    }
}

#[test]
fn codec_v1_golden_documents_round_trip_identically_across_rust_and_elixir() {
    let golden = load_fixture_value("codec_v1.json");
    let mut oracle = ElixirOracle::shared();

    for kind in ALL_CODEC_KINDS {
        let doc = golden
            .get(kind)
            .unwrap_or_else(|| panic!("missing {kind} in codec_v1.json"));
        let doc_str = serde_json::to_string(doc).unwrap();

        let reencoded = encode_decode_roundtrip(kind, &doc_str);
        let reencoded_val: Value = serde_json::from_str(&reencoded).unwrap();
        assert_eq!(
            canonicalize_json(&reencoded_val),
            canonicalize_json(doc),
            "Rust round-trip mismatch on codec_v1 kind `{kind}`"
        );

        let elixir_doc = oracle.validate_codec(kind, &reencoded_val);
        assert_eq!(
            canonicalize_json(&elixir_doc),
            canonicalize_json(doc),
            "Elixir oracle rejected Rust-encoded `{kind}`"
        );

        for bad_version in [
            json!(0),
            json!(-1),
            json!(2),
            json!(1.0),
            json!("1"),
            json!(true),
            json!(null),
        ] {
            let mut bad_doc = doc.clone();
            bad_doc["schema_version"] = bad_version.clone();
            let bad_str = serde_json::to_string(&bad_doc).unwrap();
            assert!(
                decode_expect_err(kind, &bad_str).is_err(),
                "{kind} should reject schema_version={bad_version}"
            );
        }
    }
}

#[test]
fn codec_rejects_unknown_ops_fields_unit_mismatches_and_nested_versions() {
    let golden = load_fixture_value("codec_v1.json");

    // Wrong document kind
    let state_str = serde_json::to_string(&golden["state"]).unwrap();
    assert!(codec::decode_rule(&state_str).is_err());

    // Unknown rule op
    let mut bad_rule = golden["rule"].clone();
    bad_rule["payload"]["op"] = json!("execute_arbitrary_code");
    assert!(codec::decode_rule(&serde_json::to_string(&bad_rule).unwrap()).is_err());

    // Unexpected extra field on rule payload
    let mut extra_field_rule = golden["rule"].clone();
    extra_field_rule["payload"]["silently_ignored_condition"] = json!(true);
    assert!(codec::decode_rule(&serde_json::to_string(&extra_field_rule).unwrap()).is_err());

    // Nested state / catalog schema_version in combat
    for nested in ["state", "catalog"] {
        let mut bad_combat = golden["combat"].clone();
        bad_combat["payload"][nested]["schema_version"] = json!(50);
        assert!(codec::decode_combat(&serde_json::to_string(&bad_combat).unwrap()).is_err());
    }

    // Nested action schema_version in combat_action
    let play_action = codec::encode_combat_action(&spire_core::types::CombatAction::Play(
        spire_core::types::Action::play_card("copy", None, None).unwrap(),
    ))
    .unwrap();
    let mut play_doc: Value = serde_json::from_str(&play_action).unwrap();
    assert_eq!(play_doc["payload"]["action"]["schema_version"], 1);
    play_doc["payload"]["action"]["schema_version"] = json!(2);
    assert!(codec::decode_combat_action(&serde_json::to_string(&play_doc).unwrap()).is_err());
}

#[test]
fn live_elixir_character_combats_across_ascension_0_to_13_round_trip_through_rust_codec() {
    let mut oracle = ElixirOracle::shared();

    let characters = [
        ("ironclad", "BGCultist", false),
        ("silent", "BoardGame:Gremlin Nob", false),
        ("defect", "BoardGame:SlimeBoss", false),
        ("watcher", "BoardGame:Gremlin Nob", true),
    ];

    for (character, encounter, burning) in characters {
        for ascension in [0u8, 1, 2, 4, 5, 7, 9, 10, 11, 12, 13] {
            let mut spec =
                CharacterCombatSpec::new(character, ascension, encounter, 42 + ascension as i64);
            spec.burning_elite = burning && ascension == 13;
            spec.potions = vec!["BGFire Potion".to_owned()];

            let built = oracle.build_character_combat(&spec);
            let combat_str = serde_json::to_string(&built.combat).unwrap();

            let rust_combat = codec::decode_combat(&combat_str).unwrap_or_else(|e| {
                panic!("Rust decode_combat failed for {character} A{ascension}: {e}")
            });
            let rust_encoded = codec::encode_combat(&rust_combat).unwrap_or_else(|e| {
                panic!("Rust encode_combat failed for {character} A{ascension}: {e}")
            });

            let rust_val: Value = serde_json::from_str(&rust_encoded).unwrap();
            assert_eq!(
                canonicalize_json(&rust_val),
                canonicalize_json(&built.combat),
                "Combat round-trip mismatch for {character} A{ascension}"
            );

            // Confirm Elixir accepts Rust's re-encoded combat verbatim.
            let elixir_checked = oracle.validate_codec("combat", &rust_val);
            assert_eq!(
                canonicalize_json(&elixir_checked),
                canonicalize_json(&built.combat)
            );
        }
    }
}

#[test]
fn combat_test_fixture_combats_and_actions_round_trip_through_rust_codec() {
    let mut oracle = ElixirOracle::shared();
    let built = oracle.build_combat_test_fixture(0, 10, Some(2), true);
    let combat_str = serde_json::to_string(&built.combat).unwrap();
    let combat = codec::decode_combat(&combat_str).unwrap();
    let reencoded: Value = serde_json::from_str(&codec::encode_combat(&combat).unwrap()).unwrap();
    assert_eq!(
        canonicalize_json(&reencoded),
        canonicalize_json(&built.combat)
    );

    for action_val in &built.legal_actions {
        let action_str = serde_json::to_string(action_val).unwrap();
        let action = codec::decode_combat_action(&action_str).unwrap();
        let action_reencoded: Value =
            serde_json::from_str(&codec::encode_combat_action(&action).unwrap()).unwrap();
        assert_eq!(
            canonicalize_json(&action_reencoded),
            canonicalize_json(action_val)
        );
    }
}

#[test]
fn run_and_run_item_actions_round_trip_identically_across_rust_and_elixir() {
    let mut oracle = ElixirOracle::shared();

    let item_actions = vec![
        RunItemAction::SkipRunReward,
        RunItemAction::ClaimGold,
        RunItemAction::SkipEncounterGold,
        RunItemAction::BuyItem,
        RunItemAction::SkipItemPurchase,
        RunItemAction::LockEventDie,
        RunItemAction::JumpRoom("r3_1".to_owned()),
        RunItemAction::ClaimRunReward(2),
        RunItemAction::ChooseRunCards(vec!["c1".to_owned(), "c2".to_owned()]),
        RunItemAction::SelectItemDeck(PurchaseDeckKind::Potion),
        RunItemAction::SelectItemDeck(PurchaseDeckKind::Relic),
        RunItemAction::RevealEncounterReward(EncounterRewardKind::Relic),
        RunItemAction::SkipEncounterReward(EncounterRewardKind::Upgrade),
        RunItemAction::Shared(CombatAction::UsePotion(0)),
        RunItemAction::Shared(CombatAction::DieControl {
            id: "relic:BoardGame:BGTheDieRelic".to_owned(),
            choice: Some(1),
        }),
    ];

    for action in &item_actions {
        let encoded = codec::encode_run_item_action(action).unwrap();
        let decoded = codec::decode_run_item_action(&encoded).unwrap();
        assert_eq!(&decoded, action);
        let val: Value = serde_json::from_str(&encoded).unwrap();
        let elix = oracle.validate_codec("run_item_action", &val);
        assert_eq!(canonicalize_json(&elix), canonicalize_json(&val));
    }

    let run_actions = vec![
        RunAction::AdvanceRegion,
        RunAction::BeginCombat,
        RunAction::ClaimSapphire,
        RunAction::EndRun,
        RunAction::FinishCombat,
        RunAction::FinishRoom,
        RunAction::OpenCombatItem,
        RunAction::Recall,
        RunAction::Rest,
        RunAction::ResumeCombatItem,
        RunAction::ActivateRelic("BGWingBoots".to_owned()),
        RunAction::EnterRoom("r1_2".to_owned()),
        RunAction::Neow("2".to_owned()),
        RunAction::Smith("c1".to_owned()),
        RunAction::IgnorePath("BGWingBoots".to_owned(), "r2_3".to_owned()),
        RunAction::Event(EventAction {
            key: "accept".to_owned(),
            payment: None,
        }),
        RunAction::Event(EventAction {
            key: "trade".to_owned(),
            payment: Some(EventPayment::Relic("BGAnchor".to_owned())),
        }),
        RunAction::Event(EventAction {
            key: "brew".to_owned(),
            payment: Some(EventPayment::Potion(1)),
        }),
        RunAction::Event(EventAction {
            key: "remove".to_owned(),
            payment: Some(EventPayment::Card("c3".to_owned())),
        }),
        RunAction::Reward(RewardAction::ClaimGoldReward),
        RunAction::Reward(RewardAction::RevealReward(RewardKind::Relic)),
        RunAction::Reward(RewardAction::SkipReward(RewardKind::Normal)),
        RunAction::Reward(RewardAction::ClaimReward(
            RewardKind::Potion,
            RewardClaim::Take,
        )),
        RunAction::Reward(RewardAction::ClaimReward(
            RewardKind::Normal,
            RewardClaim::Item(RunItemAction::ClaimRunReward(1)),
        )),
        RunAction::Reward(RewardAction::DiscardForReward(0)),
        RunAction::Reward(RewardAction::ClaimBonusPotion(0)),
        RunAction::Reward(RewardAction::SkipBonusPotion(1)),
        RunAction::Shop(ShopAction::CloseShop),
        RunAction::Shop(ShopAction::ReturnShopStock),
        RunAction::Shop(ShopAction::ReturnShopItem(2)),
        RunAction::Shop(ShopAction::BuyShopItem(0)),
        RunAction::Shop(ShopAction::DiscardShopPotion(1)),
        RunAction::Shop(ShopAction::ShopRemove("c4".to_owned())),
        RunAction::Item(RunItemAction::SkipRunReward),
        RunAction::CombatItem(RunItemAction::SelectItemDeck(PurchaseDeckKind::Relic)),
        RunAction::Combat(CombatAction::Play(
            Action::play_card("c1", Some("@enemy/0".to_owned()), None).unwrap(),
        )),
    ];

    for action in &run_actions {
        let encoded = codec::encode_run_action(action).unwrap();
        let decoded = codec::decode_run_action(&encoded).unwrap();
        assert_eq!(&decoded, action);
        let val: Value = serde_json::from_str(&encoded).unwrap();
        let elix = oracle.validate_codec("run_action", &val);
        assert_eq!(canonicalize_json(&elix), canonicalize_json(&val));
    }

    // Reject nested schema_version mismatch inside RunAction::Item / Combat
    let mut bad_nested: Value = serde_json::from_str(
        &codec::encode_run_action(&RunAction::Item(RunItemAction::LockEventDie)).unwrap(),
    )
    .unwrap();
    bad_nested["payload"]["action"]["schema_version"] = json!(2);
    assert!(codec::decode_run_action(&serde_json::to_string(&bad_nested).unwrap()).is_err());
}

#[test]
fn run_codec_backward_compat_defaults_and_retired_field_rejection() {
    let golden = load_fixture_value("codec_v1.json");

    // 1. Omitted optional fields on `run_items` default cleanly
    let mut min_items = golden["run_items"].clone();
    let p = min_items["payload"].as_object_mut().unwrap();
    for opt_field in [
        "relic_history",
        "active_encounter",
        "encounter_sequence",
        "encounter_gold",
        "encounter_items",
    ] {
        p.remove(opt_field);
    }
    let decoded_items = codec::decode_run_items(&serde_json::to_string(&min_items).unwrap())
        .expect("run_items should default omitted optional fields");
    assert_eq!(decoded_items.encounter_sequence, 0);
    assert_eq!(decoded_items.encounter_gold, 0);
    assert!(decoded_items.active_encounter.is_none());
    assert!(decoded_items.encounter_items.is_empty());

    // Default retired fields at default values are dropped, non-default rejected
    let mut ok_retired_items = golden["run_items"].clone();
    ok_retired_items["payload"]["reward_modifiers"] = json!([]);
    ok_retired_items["payload"]["reward_character"] = Value::Null;
    assert!(codec::decode_run_items(&serde_json::to_string(&ok_retired_items).unwrap()).is_ok());

    for (k, bad_val) in [
        ("reward_modifiers", json!(["busted"])),
        ("reward_character", json!("silent")),
    ] {
        let mut bad = golden["run_items"].clone();
        bad["payload"][k] = bad_val;
        assert!(
            codec::decode_run_items(&serde_json::to_string(&bad).unwrap()).is_err(),
            "run_items should reject non-default retired field {k}"
        );
    }

    // 2. Omitted optional fields & ignored no-op keys on `run`
    let mut min_run = golden["run"].clone();
    let rp = min_run["payload"].as_object_mut().unwrap();
    rp.insert("neow_complete".to_owned(), json!(true));
    rp["rewards"]
        .as_object_mut()
        .unwrap()
        .remove("bonus_potions");
    let rooms = rp["maps"]["exordium"]["rooms"].as_array_mut().unwrap();
    rooms[0].as_object_mut().unwrap().remove("token_back");
    let decoded_run = codec::decode_run(&serde_json::to_string(&min_run).unwrap())
        .expect("run should default omitted optional fields and ignore neow_complete");
    assert_eq!(decoded_run.phase, RunPhase::Entry);

    // Retired run fields at default values succeed, non-default fail
    let mut ok_retired_run = golden["run"].clone();
    for (k, default_v) in [
        ("daily", json!([])),
        ("daily_event", json!(false)),
        ("daily_transform", json!(false)),
        (
            "daily_outcomes",
            json!({"specialized_card": null, "sealed_rarities": null}),
        ),
        ("quick_start", Value::Null),
        ("draft", Value::Null),
        ("specialized", json!([])),
        ("uncertain_future", json!(false)),
    ] {
        ok_retired_run["payload"][k] = default_v;
    }
    assert!(codec::decode_run(&serde_json::to_string(&ok_retired_run).unwrap()).is_ok());

    for (k, bad_v) in [
        ("daily", json!(["hoarder"])),
        ("daily_event", json!(true)),
        ("daily_transform", json!(true)),
        (
            "daily_outcomes",
            json!({"specialized_card": "BGBash", "sealed_rarities": null}),
        ),
        ("quick_start", json!(true)),
        ("draft", json!([])),
        ("specialized", json!(["BGBash"])),
        ("uncertain_future", json!(true)),
    ] {
        let mut bad = golden["run"].clone();
        bad["payload"][k] = bad_v;
        assert!(
            codec::decode_run(&serde_json::to_string(&bad).unwrap()).is_err(),
            "run should reject non-default retired field {k}"
        );
    }
}

#[test]
fn live_elixir_board_game_runs_across_characters_and_ascensions_round_trip_through_rust_codec() {
    let mut oracle = ElixirOracle::shared();

    let cases = [
        ("ironclad", 0u8, 17i64, false, 0usize),
        ("silent", 5, 23, true, 0),
        ("defect", 9, 31, false, 4),
        ("watcher", 13, 41, true, 0),
    ];

    for (character, ascension, seed, act_four, claw) in cases {
        let mut spec = RunSpec::new(character, seed, ascension);
        spec.act_four_unlocked = act_four;
        spec.colorless_unlocked = act_four;
        spec.claw_pack_count = claw;
        spec.potions = vec!["BGFire Potion".to_owned()];

        let built = build_board_game_run(&mut oracle, &spec);
        let run_doc = built.run.as_ref().expect("encoded run");
        let run_str = serde_json::to_string(run_doc).unwrap();

        let rust_run = codec::decode_run(&run_str)
            .unwrap_or_else(|e| panic!("Rust decode_run failed for {character} A{ascension}: {e}"));
        let rust_encoded = codec::encode_run(&rust_run)
            .unwrap_or_else(|e| panic!("Rust encode_run failed for {character} A{ascension}: {e}"));
        let rust_val: Value = serde_json::from_str(&rust_encoded).unwrap();
        assert_eq!(
            canonicalize_json(&rust_val),
            canonicalize_json(run_doc),
            "Run round-trip mismatch for {character} A{ascension}"
        );

        let elixir_checked = oracle.validate_codec("run", &rust_val);
        assert_eq!(
            canonicalize_json(&elixir_checked),
            canonicalize_json(run_doc)
        );
    }
}
