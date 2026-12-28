use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Stdio};

use crate::nn::{CampaignModel, Prediction, Stw2Model};
use crate::tensor::{
    pack_sti2, prepare_batch, strategic_vocab, tactical_vocab, unpack_sti2, ActionJoin,
    PreparedAction, PreparedEntity, PreparedFrame, TokenSpec, ACTION_SCALAR_WIDTH,
    ACTOR_DELTA_WIDTH, ENTITY_FIELD_WIDTH, TOKEN_NUMBER_WIDTH, UNKNOWN_TOKEN_ID,
};
use serde::Deserialize;

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .to_path_buf()
}

fn base64_encode(bytes: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b0 = chunk[0] as u32;
        let b1 = if chunk.len() > 1 { chunk[1] as u32 } else { 0 };
        let b2 = if chunk.len() > 2 { chunk[2] as u32 } else { 0 };
        let n = (b0 << 16) | (b1 << 8) | b2;
        out.push(TABLE[((n >> 18) & 63) as usize] as char);
        out.push(TABLE[((n >> 12) & 63) as usize] as char);
        if chunk.len() > 1 {
            out.push(TABLE[((n >> 6) & 63) as usize] as char);
        } else {
            out.push('=');
        }
        if chunk.len() > 2 {
            out.push(TABLE[(n & 63) as usize] as char);
        } else {
            out.push('=');
        }
    }
    out
}

fn base64_decode(s: &str) -> Vec<u8> {
    let val = |b: u8| -> u8 {
        match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            _ => panic!("invalid base64 byte: {b}"),
        }
    };
    let bytes = s.as_bytes();
    assert_eq!(bytes.len() % 4, 0);
    let mut out = Vec::with_capacity(bytes.len() / 4 * 3);
    for chunk in bytes.chunks_exact(4) {
        let a = val(chunk[0]) as u32;
        let b = val(chunk[1]) as u32;
        let c = if chunk[2] == b'=' {
            0
        } else {
            val(chunk[2]) as u32
        };
        let d = if chunk[3] == b'=' {
            0
        } else {
            val(chunk[3]) as u32
        };
        let n = (a << 18) | (b << 12) | (c << 6) | d;
        out.push(((n >> 16) & 0xff) as u8);
        if chunk[2] != b'=' {
            out.push(((n >> 8) & 0xff) as u8);
        }
        if chunk[3] != b'=' {
            out.push((n & 0xff) as u8);
        }
    }
    out
}

fn run_node_script(script: &str, stdin_json: &str) -> String {
    let mut child = Command::new("node")
        .arg("--input-type=module")
        .arg("-e")
        .arg(script)
        .current_dir(repo_root())
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("failed to spawn node");
    child
        .stdin
        .as_mut()
        .unwrap()
        .write_all(stdin_json.as_bytes())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    if !output.status.success() {
        panic!(
            "node script failed:\nstdout: {}\nstderr: {}",
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        );
    }
    String::from_utf8(output.stdout).unwrap()
}

fn make_token(field: &str, tag: &str, scope: &str, path_len: usize, seed: f32) -> TokenSpec {
    let mut numbers = [0.0f32; TOKEN_NUMBER_WIDTH];
    numbers[0] = seed * 0.25;
    numbers[1] = -seed * 0.125;
    numbers[2] = path_len as f32 / 16.0;
    numbers[3] = 0.5 + seed * 0.05;
    numbers[4] = 1.0 - seed * 0.03;
    for i in 0..path_len {
        numbers[5 + i] = ((i as f32 + 1.0) * 0.17 + seed * 0.07).sin();
    }
    TokenSpec {
        field: field.to_string(),
        tag: tag.to_string(),
        scope: scope.to_string(),
        numbers,
    }
}

fn make_entity(seed: f32, tokens: Vec<TokenSpec>) -> PreparedEntity {
    let mut fields = [0.0f32; ENTITY_FIELD_WIDTH];
    for (i, slot) in fields.iter_mut().enumerate() {
        *slot = ((i as f32 * 0.31 + seed).cos()) * 0.75;
    }
    PreparedEntity { fields, tokens }
}

fn make_action(
    seed: f32,
    tokens: Vec<TokenSpec>,
    joins: Vec<ActionJoin>,
    actor_count: usize,
    affected_mask: &[f32],
) -> PreparedAction {
    let mut scalars = [0.0f32; ACTION_SCALAR_WIDTH];
    for (i, slot) in scalars.iter_mut().enumerate() {
        *slot = ((i as f32 * 0.23 - seed).sin()) * 0.6;
    }
    let mut deltas = Vec::with_capacity(actor_count);
    for a in 0..actor_count {
        let mut d = [0.0f32; ACTOR_DELTA_WIDTH];
        for (i, slot) in d.iter_mut().enumerate() {
            *slot = ((i as f32 * 0.19 + a as f32 + seed).sin()) * 0.4;
        }
        deltas.push(d);
    }
    PreparedAction {
        tokens,
        scalars,
        joins,
        deltas,
        affected: affected_mask.to_vec(),
    }
}

fn sample_tactical_batch() -> Vec<PreparedFrame> {
    // Shared token group reused across entity and action to verify owner deduplication.
    let shared_tokens = vec![
        make_token("field/damage", "node/damage", "scope/target", 3, 1.0),
        make_token("field/block", "node/gain_block", "scope/actor", 0, 2.0),
    ];
    let unknown_tokens = vec![make_token(
        "field/not_in_vocab",
        "node/custom_unknown",
        "scope/unknown_scope",
        5,
        3.0,
    )];
    let deep_path_tokens = vec![make_token(
        "field/effects",
        "node/sequence",
        "scope/card",
        16,
        4.0,
    )];

    let frame0 = PreparedFrame {
        entities: vec![
            make_entity(0.5, shared_tokens.clone()),
            make_entity(1.5, vec![]),
            make_entity(2.5, unknown_tokens.clone()),
            make_entity(3.5, deep_path_tokens.clone()),
        ],
        actors: vec![0, 2, 3],
        actions: vec![
            make_action(
                0.2,
                shared_tokens.clone(),
                vec![
                    ActionJoin {
                        slot: 1,
                        channel: 0,
                        weight: 1.0,
                    },
                    ActionJoin {
                        slot: 2,
                        channel: 1,
                        weight: 0.5,
                    },
                    ActionJoin {
                        slot: 3,
                        channel: 1,
                        weight: 0.5,
                    },
                    ActionJoin {
                        slot: 0,
                        channel: 2,
                        weight: 0.75,
                    },
                ],
                3,
                &[1.0, 0.0, 1.0],
            ),
            make_action(
                1.2,
                vec![],
                vec![ActionJoin {
                    slot: 0,
                    channel: 0,
                    weight: 1.0,
                }],
                3,
                &[0.0, 1.0, 0.0],
            ),
            make_action(
                2.2,
                deep_path_tokens,
                vec![ActionJoin {
                    slot: 2,
                    channel: 2,
                    weight: 0.25,
                }],
                3,
                &[0.0, 0.0, 0.0],
            ),
        ],
    };

    // Frame 1 has fewer entities, actors, and actions to exercise batch padding.
    let frame1 = PreparedFrame {
        entities: vec![
            make_entity(4.5, vec![]),
            make_entity(5.5, shared_tokens),
            make_entity(6.5, unknown_tokens),
        ],
        actors: vec![0, 1],
        actions: vec![
            make_action(
                3.2,
                vec![make_token(
                    "field/cost",
                    "enum/attack",
                    "scope/action",
                    2,
                    5.0,
                )],
                vec![
                    ActionJoin {
                        slot: 1,
                        channel: 0,
                        weight: 1.0,
                    },
                    ActionJoin {
                        slot: 2,
                        channel: 2,
                        weight: 1.0,
                    },
                ],
                2,
                &[1.0, 1.0],
            ),
            make_action(4.2, vec![], vec![], 2, &[0.0, 0.0]),
        ],
    };

    vec![frame0, frame1]
}

fn sample_strategic_batch() -> Vec<PreparedFrame> {
    let room_tokens = vec![
        make_token("field/room", "enum/campfire", "scope/map_room", 2, 1.5),
        make_token("field/gold", "quantity/gold", "scope/shop", 4, 2.5),
    ];
    let reward_tokens = vec![make_token(
        "field/reward",
        "enum/claim_run_reward",
        "scope/reward",
        1,
        3.5,
    )];

    let frame0 = PreparedFrame {
        entities: vec![
            make_entity(1.0, room_tokens.clone()),
            make_entity(2.0, reward_tokens.clone()),
            make_entity(3.0, vec![]),
        ],
        actors: vec![0],
        actions: vec![
            make_action(
                0.7,
                room_tokens,
                vec![ActionJoin {
                    slot: 0,
                    channel: 0,
                    weight: 1.0,
                }],
                1,
                &[1.0],
            ),
            make_action(
                1.7,
                reward_tokens,
                vec![
                    ActionJoin {
                        slot: 1,
                        channel: 1,
                        weight: 0.8,
                    },
                    ActionJoin {
                        slot: 2,
                        channel: 2,
                        weight: 0.4,
                    },
                ],
                1,
                &[0.0],
            ),
        ],
    };

    let frame1 = PreparedFrame {
        entities: vec![
            make_entity(4.0, vec![]),
            make_entity(
                5.0,
                vec![make_token(
                    "field/unseen_strategic",
                    "enum/shop",
                    "scope/shop_stock",
                    6,
                    4.5,
                )],
            ),
        ],
        actors: vec![0, 1],
        actions: vec![make_action(
            2.7,
            vec![],
            vec![ActionJoin {
                slot: 1,
                channel: 0,
                weight: 1.0,
            }],
            2,
            &[0.0, 1.0],
        )],
    };

    vec![frame0, frame1]
}

#[derive(Deserialize)]
struct VocabDump {
    tactical_vocab_size: usize,
    strategic_vocab_size: usize,
    tactical: std::collections::HashMap<String, i32>,
    strategic: std::collections::HashMap<String, i32>,
}

#[test]
fn vocabularies_match_js_schemas_exactly() {
    let script = r#"
import { tacticalSchema } from "./swarm/web/tactical_schema.mjs";
import { strategicSchema } from "./swarm/web/strategic_schema.mjs";
console.log(JSON.stringify({
  tactical_vocab_size: tacticalSchema.vocab_size,
  strategic_vocab_size: strategicSchema.vocab_size,
  tactical: tacticalSchema.vocabulary,
  strategic: strategicSchema.vocabulary,
}));
"#;
    let out = run_node_script(script, "");
    let dump: VocabDump = serde_json::from_str(&out).unwrap();

    let tv = tactical_vocab();
    let sv = strategic_vocab();

    assert_eq!(tv.vocab_size(), dump.tactical_vocab_size);
    assert_eq!(sv.vocab_size(), dump.strategic_vocab_size);
    assert_eq!(tv.len(), dump.tactical.len());
    assert_eq!(sv.len(), dump.strategic.len());

    for (key, expected_id) in &dump.tactical {
        assert_eq!(
            tv.lookup(key),
            *expected_id,
            "tactical vocab mismatch for {key}"
        );
    }
    for (key, expected_id) in &dump.strategic {
        assert_eq!(
            sv.lookup(key),
            *expected_id,
            "strategic vocab mismatch for {key}"
        );
    }
    assert_eq!(tv.lookup("field/does_not_exist"), UNKNOWN_TOKEN_ID);
    assert_eq!(sv.lookup("field/does_not_exist"), UNKNOWN_TOKEN_ID);
}

#[derive(Deserialize)]
struct JsPrediction {
    policy: Vec<f32>,
    value: [f32; 2],
}

#[derive(Deserialize)]
struct JsDecodedSti2 {
    batch: usize,
    entities: usize,
    actions: usize,
    actors: usize,
    tokens: Vec<i32>,
    token_owners: Vec<i32>,
    token_numbers: Vec<f32>,
    entity_owners: Vec<i32>,
    action_owners: Vec<i32>,
    join_offsets: Vec<usize>,
}

#[derive(Deserialize)]
struct JsParityResponse {
    fresh_swc2_b64: String,
    fresh_tactical: Vec<JsPrediction>,
    fresh_strategic: Vec<JsPrediction>,
    perturbed_swc2_b64: String,
    perturbed_tactical: Vec<JsPrediction>,
    perturbed_strategic: Vec<JsPrediction>,
    decoded_tactical: JsDecodedSti2,
    decoded_strategic: JsDecodedSti2,
}

fn max_prediction_diff(rust: &[Prediction], js: &[JsPrediction]) -> f32 {
    assert_eq!(rust.len(), js.len());
    let mut max_diff = 0.0f32;
    for (r, j) in rust.iter().zip(js.iter()) {
        assert_eq!(r.policy.len(), j.policy.len());
        for (&rp, &jp) in r.policy.iter().zip(j.policy.iter()) {
            max_diff = max_diff.max((rp - jp).abs());
        }
        for i in 0..2 {
            max_diff = max_diff.max((r.value[i] - j.value[i]).abs());
        }
    }
    max_diff
}

#[test]
fn sti2_swc2_and_float32_inference_parity_with_js() {
    let tactical_frames = sample_tactical_batch();
    let strategic_frames = sample_strategic_batch();

    let tactical_sti2 = pack_sti2(&tactical_frames, tactical_vocab()).unwrap();
    let strategic_sti2 = pack_sti2(&strategic_frames, strategic_vocab()).unwrap();

    // Verify Rust pack -> unpack roundtrip matches prepare_batch exactly.
    let unpacked_t = unpack_sti2(&tactical_sti2).unwrap();
    let prepared_t = prepare_batch(&tactical_frames, tactical_vocab()).unwrap();
    assert_eq!(unpacked_t, prepared_t);

    let unpacked_s = unpack_sti2(&strategic_sti2).unwrap();
    let prepared_s = prepare_batch(&strategic_frames, strategic_vocab()).unwrap();
    assert_eq!(unpacked_s, prepared_s);

    let payload = serde_json::json!({
        "tactical_b64": base64_encode(&tactical_sti2),
        "strategic_b64": base64_encode(&strategic_sti2),
    })
    .to_string();

    let script = r#"
import fs from "node:fs";
import { encodeBrowserModel } from "./swarm/web/browser_model.mjs";
import {
  campaignSchemaFor,
  decodeCampaignModel,
  encodeCampaignModel,
  freshCampaignModel,
} from "./swarm/web/campaign_model.mjs";
import {
  TacticalTrainer,
  freshWeights,
  sparseInputs,
} from "./swarm/web/tactical_trainer.mjs";

if (!Uint8Array.fromBase64) {
  Uint8Array.fromBase64 = (s) => new Uint8Array(Buffer.from(s, "base64"));
}

const input = JSON.parse(fs.readFileSync(0, "utf8"));
const STI2_MAGIC = 0x32495453;

function decodeSti2(base64) {
  const bytes = Uint8Array.fromBase64(base64).buffer;
  if (bytes.byteLength < 28) throw new Error("Invalid board-once inputs");
  const [magic, batch, entities, actions, actors, tokens, joins] = new Uint32Array(bytes, 0, 7);
  if (magic !== STI2_MAGIC || !batch || !entities || !actions || actors > 8) {
    throw new Error("Invalid board-once input header");
  }
  let offset = 28;
  const take = (Type, count) => {
    const values = new Type(bytes, offset, count);
    offset += count * 4;
    return values;
  };
  const board = batch * entities;
  const choices = batch * actions;
  const actorCount = batch * actors;
  const deltas = choices * actors;
  const inputs = {
    batch, entities, actions, actors,
    tokens: take(Int32Array, tokens * 3),
    token_owners: take(Int32Array, tokens),
    entity_owners: take(Int32Array, board),
    entity_fields: take(Float32Array, board * 28),
    entity_mask: take(Float32Array, board),
    actor_entity_idx: take(Int32Array, actorCount),
    actor_mask: take(Float32Array, actorCount),
    action_owners: take(Int32Array, choices),
    action_scalars: take(Float32Array, choices * 24),
    actor_deltas: take(Float32Array, deltas * 22),
    actor_affected: take(Float32Array, deltas),
    legal_mask: take(Float32Array, choices),
  };
  const start = offset;
  const words = take(Int32Array, joins * 4);
  const numbers = new Float32Array(tokens * 21);
  const source = new Float32Array(bytes, offset);
  let cursor = 0;
  for (let token = 0; token < tokens; token++) {
    const tail = Math.round(source[cursor + 2] * 16);
    if (!(tail >= 0 && tail <= 16) || cursor + 5 + tail > source.length) {
      throw new Error("Invalid mechanics token path");
    }
    numbers.set(source.subarray(cursor, cursor + 5 + tail), token * 21);
    cursor += 5 + tail;
  }
  if (cursor !== source.length) throw new Error("Invalid board-once input length");
  inputs.token_numbers = numbers;
  return sparseInputs(inputs, words, new Float32Array(bytes, start, words.length));
}

function nextRandom(seed) {
  let state = seed >>> 0;
  return () => {
    state = (state + 0x6D2B79F5) | 0;
    let bits = Math.imul(state ^ (state >>> 15), state | 1);
    bits ^= bits + Math.imul(bits ^ (bits >>> 7), bits | 61);
    return ((bits ^ (bits >>> 14)) >>> 0) / 4294967296;
  };
}

function decodeSummary(raw) {
  return {
    batch: raw.batch,
    entities: raw.entities,
    actions: raw.actions,
    actors: raw.actors,
    tokens: Array.from(raw.tokens),
    token_owners: Array.from(raw.token_owners),
    token_numbers: Array.from(raw.token_numbers),
    entity_owners: Array.from(raw.entity_owners),
    action_owners: Array.from(raw.action_owners),
    join_offsets: Array.from(raw.joinOffsets, (o) => o / 4),
  };
}

// 1. Fresh default campaign model (width=16, heads=2, layers=1)
const freshBuf = freshCampaignModel(1337);
const freshDecoded = decodeCampaignModel(freshBuf);
const defaultSchema = campaignSchemaFor({ width: 16, heads: 2, layers: 1 });
const decodedTactical = decodeSti2(input.tactical_b64);
const decodedStrategic = decodeSti2(input.strategic_b64);

const freshTactical = new TacticalTrainer(defaultSchema, freshDecoded.tactical.weights)
  .forward(decodedTactical).predictions;
const freshStrategic = new TacticalTrainer(defaultSchema.strategic, freshDecoded.strategic.weights)
  .forward(decodedStrategic).predictions;

// 2. Non-zero / perturbed multi-layer campaign model (width=16, heads=4, layers=2)
const deepSchema = campaignSchemaFor({ width: 16, heads: 4, layers: 2 });
function perturbedWeights(schema, seed) {
  const w = freshWeights(schema, seed);
  const next = nextRandom(seed ^ 0x55aa33cc);
  for (let i = 0; i < w.length; i++) {
    w[i] = Math.fround(w[i] + (2 * next() - 1) * 0.35);
  }
  return w;
}
const pStratW = perturbedWeights(deepSchema.strategic, 4242);
const pTactW = perturbedWeights(deepSchema, 9001);
const pOpt = (len, step) => ({
  step,
  first: new Float32Array(len).fill(0.01),
  second: new Float32Array(len).fill(0.02),
});
const perturbedBuf = encodeCampaignModel(
  encodeBrowserModel(pStratW, pOpt(pStratW.length, 7), deepSchema.strategic),
  encodeBrowserModel(pTactW, pOpt(pTactW.length, 11), deepSchema),
);
const perturbedTactical = new TacticalTrainer(deepSchema, pTactW)
  .forward(decodedTactical).predictions;
const perturbedStrategic = new TacticalTrainer(deepSchema.strategic, pStratW)
  .forward(decodedStrategic).predictions;

console.log(JSON.stringify({
  fresh_swc2_b64: Buffer.from(freshBuf).toString("base64"),
  fresh_tactical: freshTactical,
  fresh_strategic: freshStrategic,
  perturbed_swc2_b64: Buffer.from(perturbedBuf).toString("base64"),
  perturbed_tactical: perturbedTactical,
  perturbed_strategic: perturbedStrategic,
  decoded_tactical: decodeSummary(decodedTactical),
  decoded_strategic: decodeSummary(decodedStrategic),
}));
"#;

    let stdout = run_node_script(script, &payload);
    let resp: JsParityResponse = serde_json::from_str(&stdout).unwrap();

    // 1. Assert JS binaryInputs() decoded STI2 matches Rust unpack_sti2 exactly.
    assert_eq!(resp.decoded_tactical.batch, unpacked_t.batch);
    assert_eq!(resp.decoded_tactical.entities, unpacked_t.entities);
    assert_eq!(resp.decoded_tactical.actions, unpacked_t.actions);
    assert_eq!(resp.decoded_tactical.actors, unpacked_t.actors);
    assert_eq!(resp.decoded_tactical.tokens, unpacked_t.tokens);
    assert_eq!(resp.decoded_tactical.token_owners, unpacked_t.token_owners);
    assert_eq!(
        resp.decoded_tactical.token_numbers,
        unpacked_t.token_numbers
    );
    assert_eq!(
        resp.decoded_tactical.entity_owners,
        unpacked_t.entity_owners
    );
    assert_eq!(
        resp.decoded_tactical.action_owners,
        unpacked_t.action_owners
    );
    assert_eq!(resp.decoded_tactical.join_offsets, unpacked_t.join_offsets);

    assert_eq!(resp.decoded_strategic.batch, unpacked_s.batch);
    assert_eq!(resp.decoded_strategic.tokens, unpacked_s.tokens);
    assert_eq!(
        resp.decoded_strategic.token_numbers,
        unpacked_s.token_numbers
    );
    assert_eq!(resp.decoded_strategic.join_offsets, unpacked_s.join_offsets);

    // 2. Fresh SWC2 campaign model parity.
    let fresh_bytes = base64_decode(&resp.fresh_swc2_b64);
    let fresh_model = CampaignModel::from_swc2_bytes(&fresh_bytes).unwrap();
    assert_eq!(fresh_model.tactical.config().width, 16);
    assert_eq!(fresh_model.tactical.config().heads, 2);
    assert_eq!(fresh_model.tactical.config().layers, 1);
    assert_eq!(fresh_model.tactical.config().adam_step, 0);

    let rust_fresh_t = fresh_model.predict_tactical_sti2(&tactical_sti2).unwrap();
    let rust_fresh_s = fresh_model.predict_strategic_sti2(&strategic_sti2).unwrap();

    let diff_fresh_t = max_prediction_diff(&rust_fresh_t, &resp.fresh_tactical);
    let diff_fresh_s = max_prediction_diff(&rust_fresh_s, &resp.fresh_strategic);

    // Also verify predict_frame matches predict_sti2 per frame.
    let rust_fresh_t_frames: Vec<Prediction> = tactical_frames
        .iter()
        .map(|f| fresh_model.predict_tactical_frame(f))
        .collect();
    let rust_fresh_s_frames: Vec<Prediction> = strategic_frames
        .iter()
        .map(|f| fresh_model.predict_strategic_frame(f))
        .collect();
    let diff_fresh_t_frame = max_prediction_diff(&rust_fresh_t_frames, &resp.fresh_tactical);
    let diff_fresh_s_frame = max_prediction_diff(&rust_fresh_s_frames, &resp.fresh_strategic);

    // 3. Perturbed multi-layer SWC2 campaign model parity (non-zero policy_logits & biases).
    let perturbed_bytes = base64_decode(&resp.perturbed_swc2_b64);
    let perturbed_model = CampaignModel::from_swc2_bytes(&perturbed_bytes).unwrap();
    assert_eq!(perturbed_model.tactical.config().width, 16);
    assert_eq!(perturbed_model.tactical.config().heads, 4);
    assert_eq!(perturbed_model.tactical.config().layers, 2);
    assert_eq!(perturbed_model.strategic.config().adam_step, 7);
    assert_eq!(perturbed_model.tactical.config().adam_step, 11);

    let rust_pert_t = perturbed_model
        .predict_tactical_sti2(&tactical_sti2)
        .unwrap();
    let rust_pert_s = perturbed_model
        .predict_strategic_sti2(&strategic_sti2)
        .unwrap();

    // Ensure perturbed model actually produces non-uniform policies!
    let p0 = &rust_pert_t[0].policy;
    assert!(
        (p0[0] - p0[1]).abs() > 1e-3 || (p0[1] - p0[2]).abs() > 1e-3,
        "expected non-uniform policy from perturbed model: {p0:?}"
    );

    let diff_pert_t = max_prediction_diff(&rust_pert_t, &resp.perturbed_tactical);
    let diff_pert_s = max_prediction_diff(&rust_pert_s, &resp.perturbed_strategic);

    let rust_pert_t_frames: Vec<Prediction> = tactical_frames
        .iter()
        .map(|f| perturbed_model.predict_tactical_frame(f))
        .collect();
    let rust_pert_s_frames: Vec<Prediction> = strategic_frames
        .iter()
        .map(|f| perturbed_model.predict_strategic_frame(f))
        .collect();
    let diff_pert_t_frame = max_prediction_diff(&rust_pert_t_frames, &resp.perturbed_tactical);
    let diff_pert_s_frame = max_prediction_diff(&rust_pert_s_frames, &resp.perturbed_strategic);

    let worst = [
        diff_fresh_t,
        diff_fresh_s,
        diff_fresh_t_frame,
        diff_fresh_s_frame,
        diff_pert_t,
        diff_pert_s,
        diff_pert_t_frame,
        diff_pert_s_frame,
    ]
    .into_iter()
    .fold(0.0f32, f32::max);

    eprintln!(
        "JS parity max abs diffs: fresh_t={diff_fresh_t:.3e}, fresh_s={diff_fresh_s:.3e}, \
         pert_t={diff_pert_t:.3e}, pert_s={diff_pert_s:.3e}, worst={worst:.3e}"
    );
    assert!(worst < 1e-5, "max abs float diff {worst} exceeded 1e-5");
}

#[test]
fn codecs_reject_invalid_inputs() {
    assert!(unpack_sti2(&[]).is_err());
    assert!(unpack_sti2(&[0u8; 28]).is_err());
    assert!(Stw2Model::from_stw2_bytes(&[]).is_err());
    assert!(Stw2Model::from_stw2_bytes(&[0u8; 28]).is_err());
    assert!(CampaignModel::from_swc2_bytes(&[]).is_err());
    assert!(CampaignModel::from_swc2_bytes(&[0u8; 16]).is_err());
}

#[test]
fn fast_inference_matches_canonical_bit_for_bit_with_nonuniform_weights() {
    use crate::catalog::BoardGameCatalog;
    use crate::run::{BoardGameOptions, Run, RunAction, RunPhase};
    use crate::run_decks::Character;
    use std::sync::Arc;

    let path = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .unwrap()
        .parent()
        .unwrap()
        .join("data")
        .join("board_game_catalog.json");
    let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
    let cat = Arc::new(BoardGameCatalog::from_json(&raw).expect("parse catalog"));
    let cache = crate::model_observation::StaticObservationCache::get_or_init_global(&cat).unwrap();
    let vocab = tactical_vocab();
    let count = crate::nn::expected_weight_count(16, 1, vocab.vocab_size());
    let weights: Vec<f32> = (0..count)
        .map(|i| (((i as f32) * 0.037).sin()) * 0.2)
        .collect();
    let model = Stw2Model::from_weights(
        crate::nn::ModelConfig {
            width: 16,
            heads: 2,
            layers: 1,
            vocab_size: vocab.vocab_size(),
            adam_step: 5,
        },
        &weights,
    )
    .expect("nonuniform model");

    let mut ctx = crate::nn::FastInferenceContext::new();
    for &character in &[
        Character::Ironclad,
        Character::Silent,
        Character::Defect,
        Character::Watcher,
    ] {
        let mut run = Run::board_game_seeded(
            Arc::clone(&cat),
            character,
            BoardGameOptions {
                seed: 77,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        for _ in 0..10 {
            if run.phase == RunPhase::Combat {
                break;
            }
            let actions = run.legal_actions().expect("legal_actions");
            let chosen = actions
                .iter()
                .find(|a| matches!(a, RunAction::EnterRoom(_)))
                .unwrap_or(&actions[0])
                .clone();
            run = run.step(&chosen).expect("step");
        }
        let combat = run.combat.expect("combat");
        let pos = crate::position::frame_with_cache(
            &combat,
            cache,
            crate::position::FrameOptions::default(),
        )
        .expect("position frame");
        let canonical = crate::features::prepare_position_frame(&pos).expect("canonical");
        let fast =
            crate::features::prepare_combat_fast_frame(&combat, &pos.actions, &pos.previews, cache)
                .expect("fast frame");

        let p_canonical = model
            .try_predict_frame(&canonical, vocab)
            .expect("canonical");
        let p_fast_cold = model
            .predict_fast_frame(&fast, &mut ctx)
            .expect("fast cold");
        let p_fast_warm = model
            .predict_fast_frame(&fast, &mut ctx)
            .expect("fast warm");

        assert_eq!(
            p_fast_cold.policy, p_canonical.policy,
            "[{character:?}] cold fast policy != canonical"
        );
        assert_eq!(
            p_fast_cold.value, p_canonical.value,
            "[{character:?}] cold fast value != canonical"
        );
        assert_eq!(
            p_fast_warm.policy, p_canonical.policy,
            "[{character:?}] warm fast policy != canonical"
        );
        assert_eq!(
            p_fast_warm.value, p_canonical.value,
            "[{character:?}] warm fast value != canonical"
        );
    }
}

#[test]
#[ignore = "requires the deployed swarm/web/rust_wasm build"]
fn remaining_deck_recording_matches_native_and_wasm() {
    use crate::campaign_self_play::{play_campaign, CampaignConfig};
    use crate::catalog::BoardGameCatalog;
    use crate::rollout::CharacterSelection;
    use std::sync::Arc;

    let script = r#"
import { readFile } from "node:fs/promises";
import { campaignSchemaFor, freshCampaignModel } from "./swarm/web/campaign_model.mjs";
import init, { run_campaign } from "./swarm/web/rust_wasm/spire_wasm.js";

const wasm = await readFile("./swarm/web/rust_wasm/spire_wasm_bg.wasm");
await init({ module_or_path: wasm });
const arch = { width: 16, heads: 2, layers: 1 };
const model = new Uint8Array(freshCampaignModel(101, campaignSchemaFor(arch)));
const config = { seed: 101, character: "ironclad", ascension: 0, simulations: 1, evaluation: true, ...arch };
const { raw } = JSON.parse(run_campaign(JSON.stringify(config), model));
console.log(JSON.stringify([Buffer.from(model).toString("base64"), raw]));
"#;
    let (model, wasm_raw): (String, String) =
        serde_json::from_str(&run_node_script(script, "")).unwrap();
    let wasm_episode: serde_json::Value = serde_json::from_str(&wasm_raw).unwrap();
    let model = CampaignModel::from_swc2_bytes(&base64_decode(&model)).unwrap();
    let catalog = Arc::new(
        BoardGameCatalog::from_json(include_str!("../../../../data/board_game_catalog.json"))
            .unwrap(),
    );
    let native = play_campaign(
        catalog,
        &model,
        &CampaignConfig {
            character: CharacterSelection::Ironclad,
            simulations: 1,
            evaluation: true,
            ..CampaignConfig::new(101)
        },
    )
    .unwrap();
    let native_episode: serde_json::Value = serde_json::from_str(&native.raw_episode_json).unwrap();
    let tactical = native_episode[3].as_array().unwrap();
    assert!(tactical.iter().any(|combat| {
        combat["frames"].as_array().is_some_and(|frames| {
            frames.iter().any(|frame| {
                // The tactical board contains an entity in the unordered known-draw zone.
                frame[0][0]
                    .as_array()
                    .unwrap()
                    .iter()
                    .any(|entity| entity[0][8].as_f64() == Some(1.0))
            })
        })
    }));
    assert!(
        native_episode[3] == wasm_episode[3],
        "tactical frames differ"
    );
    assert!(
        native_episode[4] == wasm_episode[4],
        "mechanics dictionaries differ"
    );
}
