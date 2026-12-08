use serde_json::Value;

use spire_core::codec;
use spire_core::types::{Combat, CombatPhase, Outcome};

use super::consequence_schema::ConsequenceJson;
use super::fixtures::{CombatFixtureAction, CombatSnapshotSummary};

/// Recursively sorts JSON object keys so structural equality diagnostics are deterministic.
pub fn canonicalize_json(value: &Value) -> Value {
    match value {
        Value::Object(map) => {
            let mut pairs: Vec<(&String, Value)> =
                map.iter().map(|(k, v)| (k, canonicalize_json(v))).collect();
            pairs.sort_by(|(a, _), (b, _)| a.cmp(b));
            let mut out = serde_json::Map::new();
            for (k, v) in pairs {
                out.insert(k.clone(), v);
            }
            Value::Object(out)
        }
        Value::Array(arr) => Value::Array(arr.iter().map(canonicalize_json).collect()),
        other => other.clone(),
    }
}

/// Projects a Rust `Combat` + legal actions into the custom `sim/test/fixtures/combat.json` summary format.
pub fn extract_combat_snapshot_summary(
    combat: &Combat,
    legal: Vec<CombatFixtureAction>,
) -> CombatSnapshotSummary {
    let player = combat
        .state
        .actor(&combat.player)
        .expect("combat player actor");
    let enemy = combat.state.actor("enemy").expect("combat enemy actor");
    let zones = combat
        .state
        .zones(&combat.player)
        .expect("combat player zones");

    let winner = match combat.state.outcome() {
        Outcome::Ongoing => None,
        Outcome::Won => Some("player".to_owned()),
        Outcome::Lost => Some("enemy".to_owned()),
    };

    CombatSnapshotSummary {
        turn: combat.turn as u64,
        hp: player.hp,
        block: player.block,
        energy: player.energy,
        enemy_hp: enemy.hp,
        enemy_block: enemy.block,
        hand: zones.hand.clone(),
        draw: zones.draw.clone(),
        discard: zones.discard.clone(),
        exhaust: zones.exhaust.clone(),
        powers: zones.powers.clone(),
        rng_state: combat.state.rng.state(),
        die_face: combat.state.die.face,
        die_locked: combat.state.die.locked,
        winner,
        legal,
    }
}

/// Asserts two `ConsequenceJson` payloads match bit-for-bit, printing a clean canonical diff on failure.
pub fn assert_consequence_eq(actual: &ConsequenceJson, expected: &ConsequenceJson, ctx: &str) {
    if actual != expected {
        let actual_v = canonicalize_json(&serde_json::to_value(actual).unwrap());
        let expected_v = canonicalize_json(&serde_json::to_value(expected).unwrap());
        panic!(
            "Consequence mismatch ({ctx}):\n--- ACTUAL ---\n{}\n--- EXPECTED ---\n{}",
            serde_json::to_string_pretty(&actual_v).unwrap(),
            serde_json::to_string_pretty(&expected_v).unwrap()
        );
    }
}

/// Asserts a Rust `Combat` matches an Elixir `Spire.Codec` `"combat"` JSON payload bit-for-bit.
pub fn assert_combat_codec_eq(actual: &Combat, expected_combat_json: &Value, ctx: &str) {
    let encoded = codec::encode_combat(actual).expect("encode Rust combat");
    let actual_json: Value = serde_json::from_str(&encoded).expect("parse encoded Rust combat");
    let actual_canon = canonicalize_json(&actual_json);
    let expected_canon = canonicalize_json(expected_combat_json);
    if actual_canon != expected_canon {
        panic!(
            "Combat codec mismatch ({ctx}):\n--- ACTUAL ---\n{}\n--- EXPECTED ---\n{}",
            serde_json::to_string_pretty(&actual_canon).unwrap(),
            serde_json::to_string_pretty(&expected_canon).unwrap()
        );
    }
}

pub fn phase_to_str(phase: CombatPhase) -> &'static str {
    match phase {
        CombatPhase::Setup => "setup",
        CombatPhase::StartTurn => "start_turn",
        CombatPhase::Draw => "draw",
        CombatPhase::Roll => "roll",
        CombatPhase::DieModify => "die_modify",
        CombatPhase::DieLock => "die_lock",
        CombatPhase::IntentEffects => "intent_effects",
        CombatPhase::StartWindow => "start_window",
        CombatPhase::Facing => "facing",
        CombatPhase::ChooseFacing => "choose_facing",
        CombatPhase::Play => "play",
        CombatPhase::Discard => "discard",
        CombatPhase::EnemyReset => "enemy_reset",
        CombatPhase::EnemyNext => "enemy_next",
        CombatPhase::EnemyBody => "enemy_body",
        CombatPhase::EnemyAfter => "enemy_after",
        CombatPhase::EnemyExpiry => "enemy_expiry",
        CombatPhase::CombatEnd => "combat_end",
        CombatPhase::Won => "won",
        CombatPhase::Lost => "lost",
    }
}
