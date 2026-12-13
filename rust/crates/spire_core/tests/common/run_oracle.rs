#![allow(dead_code)]

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use spire_core::codec;
use spire_core::consequence::{Consequence, RunOrCombatConsequence};
use spire_core::run::{Run, RunAction};

use super::consequence_schema::ConsequenceJson;
use super::diff_helpers::{assert_consequence_eq, canonicalize_json};
use super::oracle::ElixirOracle;

#[derive(Debug, Clone, Serialize, Default)]
pub struct RunSpec {
    pub character: String,
    pub seed: i64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub map_seed: Option<i64>,
    pub ascension: u8,
    pub act_four_unlocked: bool,
    pub act_keys: Vec<String>,
    pub colorless_unlocked: bool,
    pub claw_pack_count: usize,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub neow: Option<bool>,
    pub extra_cards: Vec<String>,
    pub extra_relics: Vec<String>,
    pub potions: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub hp: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub event_seed: Option<i64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub region: Option<String>,
}

impl RunSpec {
    pub fn new(character: impl Into<String>, seed: i64, ascension: u8) -> Self {
        Self {
            character: character.into(),
            seed,
            map_seed: None,
            ascension,
            act_four_unlocked: false,
            act_keys: Vec::new(),
            colorless_unlocked: false,
            claw_pack_count: 0,
            neow: None,
            extra_cards: Vec::new(),
            extra_relics: Vec::new(),
            potions: Vec::new(),
            hp: None,
            event_seed: None,
            region: None,
        }
    }
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct RunSummary {
    pub run: Option<Value>,
    pub observe: Value,
    pub legal_actions: Vec<Value>,
    pub phase: String,
    pub region: String,
    pub floor: i64,
    pub rng_state: u64,
    pub state_rng_state: u64,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RunStepTraceEntry {
    pub action: Value,
    pub observe: Value,
    pub legal_actions: Vec<Value>,
    pub encoded_run: Option<Value>,
    pub phase: String,
    pub region: String,
    pub floor: i64,
    pub rng_state: u64,
    pub state_rng_state: u64,
    pub consequence: Option<Value>,
    pub preview: Option<Value>,
    pub preview_transition: Option<Value>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RunStepTraceResult {
    pub initial: RunSummary,
    pub steps: Vec<RunStepTraceEntry>,
    #[serde(rename = "final")]
    pub final_state: RunSummary,
}

#[derive(Debug, Clone, Deserialize)]
pub struct RunConsequencePreviewResult {
    pub consequence: Value,
    pub preview: Value,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct RunTraceOptions {
    pub include_consequence: bool,
    pub include_preview: bool,
    pub include_preview_transition: bool,
    pub include_encoded_run: bool,
}

pub fn build_board_game_run(oracle: &mut ElixirOracle, spec: &RunSpec) -> RunSummary {
    let mut req = serde_json::to_value(spec).expect("serialize RunSpec");
    req["op"] = Value::String("build_board_game_run".to_owned());
    oracle.call(&req)
}

pub fn run_observe(oracle: &mut ElixirOracle, run_doc: &Value) -> Value {
    let mut resp: Value = oracle.call(&json!({
        "op": "run_observe",
        "run": run_doc,
    }));
    resp["observe"].take()
}

pub fn run_step(oracle: &mut ElixirOracle, run_doc: &Value, action_doc: &Value) -> RunSummary {
    oracle.call(&json!({
        "op": "run_step",
        "run": run_doc,
        "action": action_doc,
    }))
}

pub fn run_consequence_preview(
    oracle: &mut ElixirOracle,
    run_doc: &Value,
    action_doc: &Value,
) -> RunConsequencePreviewResult {
    oracle.call(&json!({
        "op": "run_consequence_preview",
        "run": run_doc,
        "action": action_doc,
    }))
}

pub fn run_step_trace_actions(
    oracle: &mut ElixirOracle,
    run_doc: &Value,
    actions: &[Value],
    opts: RunTraceOptions,
) -> RunStepTraceResult {
    oracle.call(&json!({
        "op": "run_step_trace",
        "run": run_doc,
        "actions": actions,
        "include_consequence": opts.include_consequence,
        "include_preview": opts.include_preview,
        "include_preview_transition": opts.include_preview_transition,
        "include_encoded_run": opts.include_encoded_run,
    }))
}

pub fn run_step_trace_policy(
    oracle: &mut ElixirOracle,
    spec: &RunSpec,
    max_steps: usize,
    policy: &str,
    seed: i64,
    opts: RunTraceOptions,
) -> RunStepTraceResult {
    oracle.call(&json!({
        "op": "run_step_trace",
        "spec": spec,
        "max_steps": max_steps,
        "policy": policy,
        "seed": seed,
        "include_consequence": opts.include_consequence,
        "include_preview": opts.include_preview,
        "include_preview_transition": opts.include_preview_transition,
        "include_encoded_run": opts.include_encoded_run,
    }))
}

pub fn encode_run_val(run: &Run) -> Value {
    let s = codec::encode_run(run).expect("encode Rust run");
    serde_json::from_str(&s).expect("parse encoded Rust run")
}

pub fn encode_run_action_val(action: &RunAction) -> Value {
    let s = codec::encode_run_action(action).expect("encode Rust run action");
    serde_json::from_str(&s).expect("parse encoded Rust run action")
}

pub fn assert_run_codec_eq(actual: &Run, expected_run_json: &Value, ctx: &str) {
    let actual_val = encode_run_val(actual);
    let actual_canon = canonicalize_json(&actual_val);
    let expected_canon = canonicalize_json(expected_run_json);
    if actual_canon != expected_canon {
        panic!(
            "Run codec mismatch ({ctx}):\n--- ACTUAL ---\n{}\n--- EXPECTED ---\n{}",
            serde_json::to_string_pretty(&actual_canon).unwrap(),
            serde_json::to_string_pretty(&expected_canon).unwrap()
        );
    }
}

pub fn assert_run_legal_actions_match(
    rust_run: &Run,
    elixir_legal: &[Value],
    ctx: &str,
) -> Vec<RunAction> {
    let rust_actions = rust_run
        .legal_actions()
        .unwrap_or_else(|e| panic!("Rust Run::legal_actions failed ({ctx}): {e}"));
    let rust_encoded: Vec<Value> = rust_actions.iter().map(encode_run_action_val).collect();
    assert_eq!(
        canonicalize_json(&Value::Array(rust_encoded)),
        canonicalize_json(&Value::Array(elixir_legal.to_vec())),
        "Run legal_actions mismatch ({ctx})"
    );
    for action in &rust_actions {
        assert!(
            rust_run
                .is_legal_action(action)
                .expect("is_legal_action should succeed"),
            "legal RunAction reported illegal ({ctx}): {action:?}"
        );
    }
    rust_actions
}

fn normalize_card_for_observe(card: &Value) -> Value {
    let mut c = card.clone();
    if let Some(obj) = c.as_object_mut() {
        obj.remove("key");
    }
    canonicalize_json(&c)
}

fn normalize_relic_for_observe(relic: &Value) -> Value {
    let mut r = relic.clone();
    if let Some(obj) = r.as_object_mut() {
        obj.remove("key");
    }
    canonicalize_json(&r)
}

fn normalize_potion_for_observe(potion: &Value) -> Value {
    let mut p = potion.clone();
    if let Some(obj) = p.as_object_mut() {
        obj.remove("key");
    }
    canonicalize_json(&p)
}

fn normalize_item_for_observe(item: &Value) -> Value {
    let mut v = item.clone();
    if let Some(obj) = v.as_object_mut() {
        obj.remove("key");
    }
    canonicalize_json(&v)
}

fn normalize_offer_for_observe(offer: &Value) -> Value {
    if offer.is_null() {
        return Value::Null;
    }
    let mut o = offer.clone();
    if let Some(obj) = o.as_object_mut() {
        if let Some(Value::Array(cards)) = obj.get_mut("cards") {
            for card in cards.iter_mut() {
                *card = normalize_item_for_observe(card);
            }
        }
        if let Some(item) = obj.get_mut("item") {
            *item = normalize_item_for_observe(item);
        }
    }
    canonicalize_json(&o)
}

fn normalize_rewards_for_observe(rewards: &Value) -> Value {
    let mut r = rewards.clone();
    if let Some(obj) = r.as_object_mut() {
        if let Some(Value::Array(bps)) = obj.get_mut("bonus_potions") {
            for bp in bps.iter_mut() {
                *bp = normalize_potion_for_observe(bp);
            }
        }
        if let Some(Value::Object(rev)) = obj.get_mut("revealed") {
            for (kind, entry) in rev.iter_mut() {
                if kind == "potion" {
                    *entry = normalize_potion_for_observe(entry);
                } else {
                    *entry = normalize_offer_for_observe(entry);
                }
            }
        }
    }
    canonicalize_json(&r)
}

fn normalize_shop_for_observe(shop: &Value) -> Value {
    if shop.is_null() {
        return Value::Null;
    }
    let mut s = shop.clone();
    if let Some(obj) = s.as_object_mut() {
        if let Some(Value::Array(stock)) = obj.get_mut("stock") {
            for offer in stock.iter_mut() {
                if let Some(o_obj) = offer.as_object_mut() {
                    if let Some(item) = o_obj.get_mut("item") {
                        *item = normalize_item_for_observe(item);
                    }
                }
            }
        }
    }
    canonicalize_json(&s)
}

fn normalize_event_for_observe(ev: &Value) -> Value {
    if ev.is_null() {
        return Value::Null;
    }
    canonicalize_json(ev)
}

pub fn assert_run_observe_parity(rust_obs: &Value, elixir_obs: &Value, ctx: &str) {
    for key in [
        "region",
        "character",
        "floor",
        "ascension",
        "bosses_defeated",
        "act_keys",
        "act_four_unlocked",
        "position",
        "room",
        "phase",
    ] {
        assert_eq!(
            canonicalize_json(&rust_obs[key]),
            canonicalize_json(&elixir_obs[key]),
            "Run::observe field `{key}` mismatch ({ctx})"
        );
    }

    assert_eq!(
        canonicalize_json(&rust_obs["map"]),
        canonicalize_json(&elixir_obs["map"]),
        "Run::observe `map` mismatch ({ctx})"
    );

    assert_eq!(
        canonicalize_json(&rust_obs["boss"]),
        canonicalize_json(&elixir_obs["boss"]),
        "Run::observe `boss` mismatch ({ctx})"
    );

    assert_eq!(
        normalize_rewards_for_observe(&rust_obs["rewards"]),
        normalize_rewards_for_observe(&elixir_obs["rewards"]),
        "Run::observe `rewards` mismatch ({ctx})"
    );

    assert_eq!(
        normalize_shop_for_observe(&rust_obs["shop"]),
        normalize_shop_for_observe(&elixir_obs["shop"]),
        "Run::observe `shop` mismatch ({ctx})"
    );

    assert_eq!(
        normalize_event_for_observe(&rust_obs["event"]),
        normalize_event_for_observe(&elixir_obs["event"]),
        "Run::observe `event` mismatch ({ctx})"
    );

    assert_eq!(
        normalize_event_for_observe(&rust_obs["opening"]),
        normalize_event_for_observe(&elixir_obs["opening"]),
        "Run::observe `opening` mismatch ({ctx})"
    );

    // `items` shared projection
    let r_items = &rust_obs["items"];
    let e_items = &elixir_obs["items"];
    assert_eq!(
        canonicalize_json(&r_items["bottled"]),
        canonicalize_json(&e_items["bottled"]),
        "RunItems::observe `bottled` mismatch ({ctx})"
    );
    assert_eq!(
        canonicalize_json(&r_items["deck_counts"]),
        canonicalize_json(&e_items["deck_counts"]),
        "RunItems::observe `deck_counts` mismatch ({ctx})"
    );
    assert_eq!(
        canonicalize_json(&r_items["encounter_rewards"]),
        canonicalize_json(&e_items["encounter_rewards"]),
        "RunItems::observe `encounter_rewards` mismatch ({ctx})"
    );
    assert_eq!(
        normalize_offer_for_observe(&r_items["pending"]),
        normalize_offer_for_observe(&e_items["pending"]),
        "RunItems::observe `pending` mismatch ({ctx})"
    );

    let r_deck: Vec<Value> = r_items["deck"]
        .as_array()
        .expect("rust items.deck array")
        .iter()
        .map(|pair| {
            let arr = pair.as_array().expect("deck pair");
            json!([arr[0], normalize_card_for_observe(&arr[1])])
        })
        .collect();
    let e_deck: Vec<Value> = e_items["deck"]
        .as_array()
        .expect("elixir items.deck array")
        .iter()
        .map(|pair| {
            let arr = pair.as_array().expect("deck pair");
            json!([arr[0], normalize_card_for_observe(&arr[1])])
        })
        .collect();
    assert_eq!(r_deck, e_deck, "RunItems::observe `deck` mismatch ({ctx})");

    let r_relics: Vec<Value> = r_items["relics"]
        .as_array()
        .expect("rust items.relics array")
        .iter()
        .map(|entry| {
            let mut e = entry.clone();
            if let Some(obj) = e.as_object_mut() {
                if let Some(def) = obj.get_mut("definition") {
                    *def = normalize_relic_for_observe(def);
                }
            }
            canonicalize_json(&e)
        })
        .collect();
    let e_relics: Vec<Value> = e_items["relics"]
        .as_array()
        .expect("elixir items.relics array")
        .iter()
        .map(|entry| {
            let mut e = entry.clone();
            if let Some(obj) = e.as_object_mut() {
                if let Some(def) = obj.get_mut("definition") {
                    *def = normalize_relic_for_observe(def);
                }
            }
            canonicalize_json(&e)
        })
        .collect();
    assert_eq!(
        r_relics, e_relics,
        "RunItems::observe `relics` mismatch ({ctx})"
    );

    for state_key in [
        "actors",
        "die",
        "poison",
        "shivs",
        "potion_deck_count",
        "potion_offers",
    ] {
        assert_eq!(
            canonicalize_json(&r_items["state"][state_key]),
            canonicalize_json(&e_items["state"][state_key]),
            "RunItems::observe `state.{state_key}` mismatch ({ctx})"
        );
    }

    assert_eq!(
        rust_obs["legal_actions"].as_array().map(Vec::len),
        elixir_obs["legal_actions"].as_array().map(Vec::len),
        "Run::observe `legal_actions` length mismatch ({ctx})"
    );

    assert_eq!(
        rust_obs["combat"].is_null(),
        elixir_obs["combat"].is_null(),
        "Run::observe `combat` presence mismatch ({ctx})"
    );
    if !rust_obs["combat"].is_null() {
        for c_key in [
            "phase",
            "turn",
            "player",
            "enemy_order",
            "pending_intents",
            "end_protected",
            "ethereal_reactions",
            "wrath_end_pending",
            "remaining_enemies",
            "acting_enemy",
            "encounter_reward",
        ] {
            assert_eq!(
                canonicalize_json(&rust_obs["combat"][c_key]),
                canonicalize_json(&elixir_obs["combat"][c_key]),
                "Run::observe `combat.{c_key}` mismatch ({ctx})"
            );
        }
    }
}

pub fn assert_run_consequence_and_preview_parity(
    oracle: &mut ElixirOracle,
    rust_run: &Run,
    elixir_run_doc: &Value,
    action: &RunAction,
    ctx: &str,
) {
    let action_doc = encode_run_action_val(action);
    let elix = run_consequence_preview(oracle, elixir_run_doc, &action_doc);

    // 1. Consequence::preview_run parity
    let rust_cons = Consequence::preview_run(rust_run, action)
        .unwrap_or_else(|e| panic!("Rust Consequence::preview_run failed ({ctx}): {e}"));
    match rust_cons {
        RunOrCombatConsequence::Combat(c) => {
            let rust_c: ConsequenceJson =
                serde_json::from_value(serde_json::to_value(*c).unwrap()).unwrap();
            let elix_c: ConsequenceJson = serde_json::from_value(elix.consequence).unwrap();
            assert_consequence_eq(&rust_c, &elix_c, &format!("{ctx} [combat consequence]"));
        }
        RunOrCombatConsequence::Run(r) => {
            let rust_val = canonicalize_json(&serde_json::to_value(r).unwrap());
            let elix_val = canonicalize_json(&elix.consequence);
            assert_eq!(
                rust_val,
                elix_val,
                "RunConsequence mismatch ({ctx}):\n--- RUST ---\n{}\n--- ELIXIR ---\n{}",
                serde_json::to_string_pretty(&rust_val).unwrap(),
                serde_json::to_string_pretty(&elix_val).unwrap()
            );
        }
    }

    // 2. Run::preview parity
    let rust_prev = rust_run
        .preview(action)
        .unwrap_or_else(|e| panic!("Rust Run::preview failed ({ctx}): {e}"));
    let elix_prev = &elix.preview;
    assert_eq!(
        rust_prev["scope"], elix_prev["scope"],
        "Run::preview scope mismatch ({ctx})"
    );
    assert_eq!(
        rust_prev.get("status").cloned().unwrap_or(Value::Null),
        elix_prev.get("status").cloned().unwrap_or(Value::Null),
        "Run::preview status mismatch ({ctx})"
    );
    assert_eq!(
        canonicalize_json(
            rust_prev
                .get("blocked_effect")
                .and_then(|v| v.get("op"))
                .unwrap_or(&Value::Null)
        ),
        canonicalize_json(
            elix_prev
                .get("blocked_effect")
                .and_then(|v| v.get("op"))
                .unwrap_or(&Value::Null)
        ),
        "Run::preview blocked_effect.op mismatch ({ctx})"
    );
    if rust_prev["scope"] == "run" {
        assert_eq!(
            canonicalize_json(&rust_prev["trace"]),
            canonicalize_json(&elix_prev["trace"]),
            "Run::preview trace mismatch ({ctx})"
        );
        assert_run_observe_parity(
            &rust_prev["observation"],
            &elix_prev["observation"],
            &format!("{ctx} [preview.observation]"),
        );
    }
}

pub fn lockstep_run_step(
    oracle: &mut ElixirOracle,
    rust_run: Run,
    elixir_run_doc: &Value,
    action: &RunAction,
    check_preview: bool,
    ctx: &str,
) -> (Run, Value, RunSummary) {
    if check_preview {
        assert_run_consequence_and_preview_parity(oracle, &rust_run, elixir_run_doc, action, ctx);
    }

    let action_doc = encode_run_action_val(action);
    let next_rust = rust_run
        .step(action)
        .unwrap_or_else(|e| panic!("Rust Run::step failed ({ctx}): {e}"));
    let next_elix = run_step(oracle, elixir_run_doc, &action_doc);
    let next_elix_doc = next_elix
        .run
        .as_ref()
        .expect("run_step must return encoded run")
        .clone();

    assert_run_codec_eq(&next_rust, &next_elix_doc, &format!("{ctx} [step.run]"));
    assert_eq!(
        next_rust.phase.as_str(),
        next_elix.phase,
        "Run phase mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.region.as_str(),
        next_elix.region,
        "Run region mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.floor, next_elix.floor,
        "Run floor mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.rng.state(),
        next_elix.rng_state,
        "Run rng.state mismatch ({ctx})"
    );
    assert_eq!(
        next_rust.items.state.rng.state(),
        next_elix.state_rng_state,
        "Run items.state.rng.state mismatch ({ctx})"
    );
    assert_run_legal_actions_match(&next_rust, &next_elix.legal_actions, ctx);

    let rust_obs = next_rust
        .observe()
        .unwrap_or_else(|e| panic!("Rust Run::observe failed ({ctx}): {e}"));
    assert_run_observe_parity(&rust_obs, &next_elix.observe, ctx);

    (next_rust, next_elix_doc, next_elix)
}
