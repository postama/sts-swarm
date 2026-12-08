mod common;

use serde_json::{json, Value};

use common::diff_helpers::canonicalize_json;
use common::fixtures::load_fixture_value;
use common::oracle::{CharacterCombatSpec, ElixirOracle};
use spire_core::codec;

const COMBAT_CODEC_KINDS: [&str; 12] = [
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
        other => panic!("unsupported codec kind: {other}"),
    }
}

#[test]
fn codec_v1_golden_documents_round_trip_identically_across_rust_and_elixir() {
    let golden = load_fixture_value("codec_v1.json");
    let mut oracle = ElixirOracle::shared();

    for kind in COMBAT_CODEC_KINDS {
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
