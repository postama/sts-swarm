use std::io::Write;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::Arc;
use std::time::Instant;

use serde_json::{json, Value};
use spire_core::campaign_self_play::{
    default_potion_pool, play_campaign, replay_campaign, summary_from_result, CampaignConfig,
};
use spire_core::catalog::BoardGameCatalog;
use spire_core::nn::CampaignModel;
use spire_core::policy::{self, PolicyMode, PolicySelection};
use spire_core::position::PositionFrame;
use spire_core::rng::Rng;
use spire_core::rollout::{campaign_case, CharacterSelection};
use spire_core::runner::{
    run_campaign_loop, CampaignDriver, RunnerConfig, StrategicFrame, DEFAULT_COMBAT_LIMIT,
    DEFAULT_DECISION_LIMIT,
};
use spire_core::search::{SearchConfig, SearchGuideOutput};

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

fn load_catalog() -> Arc<BoardGameCatalog> {
    let path = repo_root().join("rust/data/board_game_catalog.json");
    let raw = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("failed to read {}: {e}", path.display()));
    Arc::new(BoardGameCatalog::from_json(&raw).expect("valid board_game_catalog.json"))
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
    let bytes: Vec<u8> = s.bytes().filter(|b| !b.is_ascii_whitespace()).collect();
    assert_eq!(bytes.len() % 4, 0, "base64 length must be multiple of 4");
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

/// Generates a real `SWC2` campaign model via Node `freshCampaignModel(model_seed)`.
fn generate_swc2_model(model_seed: u32) -> Vec<u8> {
    let web_dir = repo_root().join("swarm/web");
    let script = format!(
        r#"
import {{ freshCampaignModel }} from "./campaign_model.mjs";
const raw = freshCampaignModel({model_seed});
process.stdout.write(Buffer.from(new Uint8Array(raw)).toString("base64"));
"#
    );
    let output = Command::new("node")
        .arg("--input-type=module")
        .arg("-e")
        .arg(&script)
        .current_dir(&web_dir)
        .output()
        .expect("failed to spawn node for freshCampaignModel");
    assert!(
        output.status.success(),
        "node freshCampaignModel failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    base64_decode(std::str::from_utf8(&output.stdout).expect("utf8 base64"))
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
        out.push(if chunk.len() > 1 {
            TABLE[((n >> 6) & 63) as usize] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            TABLE[(n & 63) as usize] as char
        } else {
            '='
        });
    }
    out
}

/// Runs Elixir `SpireSwarm.CampaignSelfPlay.play/5` using the exact same `SWC2` bytes
/// (evaluated by Node `createArrayTacticalModel` over a persistent stdin/stdout pipe)
/// for a batch of `(seed, character, evaluation, simulations)` cases.
fn run_elixir_campaigns(swc2_bytes: &[u8], cases: &[(i64, &str, bool, usize)]) -> Vec<Value> {
    let root = repo_root();
    let sim_dir = root.join("sim");
    let web_dir = root.join("swarm/web");

    let cases_json = serde_json::to_string(
        &cases
            .iter()
            .map(|(seed, ch, eval, sims)| {
                json!({
                    "seed": seed,
                    "character": ch,
                    "evaluation": eval,
                    "simulations": sims,
                })
            })
            .collect::<Vec<_>>(),
    )
    .unwrap();

    let model_b64 = base64_encode(swc2_bytes);
    let node_predictor_script = format!(
        r#"
import readline from "node:readline";
import {{ campaignSchemaFor, decodeCampaignModel }} from "./campaign_model.mjs";
import {{ defaultArchitecture }} from "./tactical_schema.mjs";
import {{ createArrayTacticalModel }} from "./tactical_trainer.mjs";

const schema = campaignSchemaFor(defaultArchitecture);
const bytes = Buffer.from("{model_b64}", "base64");
const {{ strategic, tactical }} = decodeCampaignModel(bytes, schema);
const runModel = createArrayTacticalModel(strategic.weights, schema.strategic);
const combatModel = createArrayTacticalModel(tactical.weights, schema);

const rl = readline.createInterface({{ input: process.stdin, crlfDelay: Infinity }});
rl.on("line", (line) => {{
  if (!line) return;
  const req = JSON.parse(line);
  if (req.cmd === "schemas") {{
    process.stdout.write(JSON.stringify({{
      strategic: {{ version: schema.strategic.version, scales: schema.strategic.scales, vocabulary: schema.strategic.vocabulary }},
      tactical: {{ version: schema.version, scales: schema.scales, vocabulary: schema.vocabulary }},
    }}) + "\n");
    return;
  }}
  const model = req.kind === "strategic" ? runModel : combatModel;
  const {{ predictions: [pred] }} = model.predict(req.sti2, true);
  process.stdout.write(JSON.stringify(pred) + "\n");
}});
"#
    );

    let elixir_script = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

for path <- [
      "../ml/portable/character.ex",
      "../ml/portable/sampling.ex",
      "../ml/portable/spire_tactical/features.ex",
      "../ml/portable/spire_tactical/run_features.ex",
      "../ml/portable/tactical/position.ex",
      "../ml/portable/tactical/belief.ex",
      "../ml/portable/tactical/baseline.ex",
      "../ml/portable/tactical/search.ex",
      "../ml/portable/strategic/policy.ex",
      "../ml/portable/strategic/analytics.ex",
      "../ml/portable/strategic/runner.ex",
      "../swarm/portable/spire_swarm/experience.ex",
      "../swarm/lib/spire_swarm/tensor.ex",
      "../swarm/lib/spire_swarm/tactical.ex",
      "../swarm/lib/spire_swarm/rollout.ex",
      "../swarm/lib/spire_swarm/campaign_self_play.ex"
    ] do
  Code.require_file(path)
end

[web_dir, node_script, cases_json] = System.argv()
cases = JSON.decode!(cases_json)
node_exe = System.find_executable("node") || raise "node not found"

port = Port.open(
  {:spawn_executable, node_exe},
  [:binary, :exit_status, {:line, 4_194_304}, {:cd, web_dir}, {:args, ["--input-type=module", "-e", node_script]}]
)

predict_line = fn kind, sti2_bin ->
  payload = JSON.encode!(%{"kind" => kind, "sti2" => Base.encode64(sti2_bin)}) <> "\n"
  Port.command(port, payload)
  receive do
    {^port, {:data, {:eol, line}}} ->
      %{"policy" => policy, "value" => value} = JSON.decode!(line)
      %{policy: policy, value: value}
    {^port, {:exit_status, status}} ->
      raise "node predictor exited unexpectedly with status #{status}"
  end
end

Port.command(port, JSON.encode!(%{"cmd" => "schemas"}) <> "\n")
schemas =
  receive do
    {^port, {:data, {:eol, line}}} -> JSON.decode!(line)
  end

strategic_schema = SpireSwarm.Tensor.schema!(schemas["strategic"])
tactical_schema = SpireSwarm.Tensor.schema!(schemas["tactical"])

strategic_fn = fn prepared ->
  sti2 = SpireSwarm.Tensor.pack([prepared], strategic_schema)
  predict_line.("strategic", sti2)
end

tactical_fn = fn frame ->
  prepared = SpireSwarm.Tactical.prepare(frame)
  sti2 = SpireSwarm.Tensor.pack([prepared], tactical_schema)
  predict_line.("tactical", sti2)
end

outputs =
  Enum.map(cases, fn c ->
    options = [
      character: c["character"],
      ascension: 0,
      simulations: c["simulations"],
      exploration: 1.4,
      depth: 32,
      evaluation: c["evaluation"]
    ]
    {_result, episode} = SpireSwarm.CampaignSelfPlay.play(c["seed"], strategic_fn, tactical_fn, options)
    SpireSwarm.CampaignSelfPlay.encode_episode(episode)
  end)

Port.close(port)
IO.puts("<<CONFORMANCE_JSON_BEGIN>>")
IO.puts(JSON.encode!(outputs))
IO.puts("<<CONFORMANCE_JSON_END>>")
"#;

    let output = Command::new("mix")
        .env("MIX_OS_CONCURRENCY_LOCK", "0")
        .arg("run")
        .arg("--no-start")
        .arg("-e")
        .arg(elixir_script)
        .arg("--")
        .arg(web_dir.to_str().unwrap())
        .arg(&node_predictor_script)
        .arg(&cases_json)
        .current_dir(&sim_dir)
        .output()
        .expect("failed to run mix in sim/");

    assert!(
        output.status.success(),
        "mix run failed:\nSTDOUT:\n{}\nSTDERR:\n{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );

    let stdout = String::from_utf8_lossy(&output.stdout);
    let start_marker = "<<CONFORMANCE_JSON_BEGIN>>";
    let end_marker = "<<CONFORMANCE_JSON_END>>";
    let start = stdout
        .find(start_marker)
        .unwrap_or_else(|| panic!("missing start marker in mix output:\n{stdout}"))
        + start_marker.len();
    let end = stdout[start..]
        .find(end_marker)
        .unwrap_or_else(|| panic!("missing end marker in mix output:\n{stdout}"))
        + start;
    let raw_list: Vec<String> =
        serde_json::from_str(stdout[start..end].trim()).expect("parse elixir episode list JSON");
    raw_list
        .into_iter()
        .map(|s| serde_json::from_str(&s).expect("parse elixir episode JSON"))
        .collect()
}

/// Validates Rust's `raw_episode_json` directly against the browser training pipeline
/// (`campaign_experience.mjs` + `experience_inputs.mjs`).
fn verify_node_browser_pipeline(
    seed: i64,
    character: &str,
    summary_json: &Value,
    raw_episode_json: &str,
) {
    let web_dir = repo_root().join("swarm/web");
    let script = r#"
import { gzipSync } from "node:zlib";
import {
  addCampaignAnalytics,
  encodeCampaignExperience,
  encodeCampaignRollup,
  readCampaignExperience,
} from "./campaign_experience.mjs";
import { campaignSchemaFor } from "./campaign_model.mjs";
import { frameInputs } from "./experience_inputs.mjs";
import { defaultArchitecture } from "./tactical_schema.mjs";

const chunks = [];
for await (const chunk of process.stdin) chunks.push(chunk);
const payload = JSON.parse(Buffer.concat(chunks).toString("utf8"));

const gzBase64 = gzipSync(Buffer.from(payload.raw_episode_json, "utf8")).toString("base64");
const manifest = {
  id: "test-manifest",
  model_revision: 1,
  chunk_size: 1,
  start_seed: payload.seed,
  character: payload.character,
};
const result = {
  chunk_index: 0,
  summary: payload.summary,
};

const bytes = encodeCampaignExperience(manifest, 0, gzBase64);
const episode = await readCampaignExperience(bytes, manifest, result);

const rollup = { version: 1, by_character: {} };
addCampaignAnalytics(rollup, episode);
const rollupBuf = encodeCampaignRollup(rollup);
if (rollupBuf.byteLength === 0) throw new Error("empty campaign rollup");

const schema = campaignSchemaFor(defaultArchitecture);
let strategicChecked = 0;
if (!episode.summary.truncated) {
  for (const [frame, selected, behavior, progress, win, done] of episode.strategic) {
    const inputs = frameInputs(frame, schema.strategic, episode.dictionary);
    if (!Number.isInteger(selected) || selected < 0 || selected >= inputs.actions) {
      throw new Error(`invalid strategic selected=${selected} actions=${inputs.actions}`);
    }
    if (!(behavior > 0 && behavior <= 1)) throw new Error(`invalid behavior=${behavior}`);
    if (!(progress >= 0 && progress <= 1)) throw new Error(`invalid progress=${progress}`);
    if (![0, 1].includes(win)) throw new Error(`invalid win=${win}`);
    if (typeof done !== "boolean") throw new Error(`invalid done=${done}`);
    strategicChecked++;
  }
}

let tacticalChecked = 0;
for (const combat of episode.tactical.slice(0, episode.summary.combats)) {
  for (const [frame, policy, selected] of combat.frames) {
    const inputs = frameInputs(frame, schema, episode.dictionary);
    if (!Number.isInteger(selected) || selected < 0 || selected >= inputs.actions) {
      throw new Error(`invalid tactical selected=${selected} actions=${inputs.actions}`);
    }
    if (policy.length !== inputs.actions) {
      throw new Error(`policy length mismatch ${policy.length} != ${inputs.actions}`);
    }
    const sum = policy.reduce((a, b) => a + b, 0);
    if (Math.abs(sum - 1) >= 1e-6) {
      throw new Error(`policy does not sum to 1: ${sum}`);
    }
    tacticalChecked++;
  }
}

process.stdout.write(JSON.stringify({
  ok: true,
  strategicChecked,
  tacticalChecked,
  rollupBytes: rollupBuf.byteLength,
}));
"#;

    let mut child = Command::new("node")
        .arg("--input-type=module")
        .arg("-e")
        .arg(script)
        .current_dir(&web_dir)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("failed to spawn node for browser pipeline check");

    let stdin_payload = json!({
        "seed": seed,
        "character": character,
        "summary": summary_json,
        "raw_episode_json": raw_episode_json,
    });
    child
        .stdin
        .take()
        .unwrap()
        .write_all(serde_json::to_string(&stdin_payload).unwrap().as_bytes())
        .expect("write stdin to node");

    let output = child.wait_with_output().expect("wait node");
    assert!(
        output.status.success(),
        "node browser pipeline verification failed:\nSTDOUT:\n{}\nSTDERR:\n{}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    let parsed: Value =
        serde_json::from_slice(&output.stdout).expect("parse node verification output");
    assert_eq!(parsed["ok"], json!(true));
}

fn extract_strategic_selected(episode: &Value) -> Vec<usize> {
    let summary = &episode[1];
    let truncated = summary["truncated"].as_u64().unwrap() != 0;
    let strategic = episode[2].as_array().unwrap();
    if truncated {
        strategic
            .iter()
            .map(|v| v.as_u64().unwrap() as usize)
            .collect()
    } else {
        strategic
            .iter()
            .map(|row| row[1].as_u64().unwrap() as usize)
            .collect()
    }
}

fn extract_tactical_selected(episode: &Value) -> Vec<Vec<usize>> {
    let combats = episode[1]["combats"].as_u64().unwrap() as usize;
    let tactical = episode[3].as_array().unwrap();
    tactical
        .iter()
        .enumerate()
        .map(|(i, c)| {
            if i == combats {
                c["selected"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|v| v.as_u64().unwrap() as usize)
                    .collect()
            } else {
                c["frames"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|f| f[2].as_u64().unwrap() as usize)
                    .collect()
            }
        })
        .collect()
}

#[test]
fn campaign_self_play_matches_elixir_and_browser_pipeline() {
    let catalog = load_catalog();
    let swc2_bytes = generate_swc2_model(42);
    let model = CampaignModel::from_swc2_bytes(&swc2_bytes).expect("decode SWC2 campaign model");

    // Cover all 4 characters (100=Ironclad, 101=Silent, 102=Defect, 103=Watcher)
    // using the exact same `SWC2` model bytes in Rust (`CampaignModel`) and Elixir+Node.
    let cases: Vec<(i64, &str, bool, usize)> = vec![
        (100, "ironclad", false, 4),
        (101, "silent", false, 4),
        (102, "defect", false, 4),
        (103, "watcher", false, 4),
    ];

    let elixir_episodes = run_elixir_campaigns(&swc2_bytes, &cases);
    assert_eq!(elixir_episodes.len(), cases.len());

    for (case_idx, &(seed, character, evaluation, simulations)) in cases.iter().enumerate() {
        let config = CampaignConfig {
            seed,
            character: CharacterSelection::from_str(character).unwrap(),
            ascension: 0,
            simulations,
            exploration: 1.4,
            depth: 32,
            evaluation,
            max_decisions: None,
        };

        let rust_out = play_campaign(Arc::clone(&catalog), &model, &config)
            .unwrap_or_else(|e| panic!("rust play_campaign failed for case {case_idx}: {e}"));
        let rust_ep: Value =
            serde_json::from_str(&rust_out.raw_episode_json).expect("valid rust episode JSON");
        let elixir_ep = &elixir_episodes[case_idx];

        let label = format!("seed={seed} char={character} eval={evaluation} sims={simulations}");

        // 1. Exact seed & 15-field summary parity.
        assert_eq!(rust_ep[0], elixir_ep[0], "{label}: seed mismatch");
        assert_eq!(
            rust_ep[1], elixir_ep[1],
            "{label}: summary mismatch\nrust:   {}\nelixir: {}",
            rust_ep[1], elixir_ep[1]
        );

        // 2. Exact analytics parity.
        assert_eq!(
            rust_ep[5], elixir_ep[5],
            "{label}: analytics mismatch\nrust:   {}\nelixir: {}",
            rust_ep[5], elixir_ep[5]
        );

        // 3. Exact strategic frame count & action sequence parity.
        let rust_strat_sel = extract_strategic_selected(&rust_ep);
        let elixir_strat_sel = extract_strategic_selected(elixir_ep);
        assert_eq!(
            rust_strat_sel, elixir_strat_sel,
            "{label}: strategic selected action sequence mismatch"
        );
        assert_eq!(
            rust_ep[2].as_array().unwrap().len(),
            elixir_ep[2].as_array().unwrap().len(),
            "{label}: strategic frame count mismatch"
        );

        // 4. Exact tactical combat count, per-combat metadata, and action sequence parity.
        let rust_tac_sel = extract_tactical_selected(&rust_ep);
        let elixir_tac_sel = extract_tactical_selected(elixir_ep);
        if rust_tac_sel != elixir_tac_sel {
            for (ci, (r, e)) in rust_tac_sel.iter().zip(elixir_tac_sel.iter()).enumerate() {
                if r != e {
                    for (fi, (ra, ea)) in r.iter().zip(e.iter()).enumerate() {
                        if ra != ea {
                            eprintln!(
                                "[diff] {label} combat {ci} frame {fi}: rust_sel={ra} elixir_sel={ea}\n  rust_policy={}\n  elixir_policy={}",
                                rust_ep[3][ci]["frames"][fi][1],
                                elixir_ep[3][ci]["frames"][fi][1],
                            );
                            break;
                        }
                    }
                }
            }
        }
        assert_eq!(
            rust_tac_sel, elixir_tac_sel,
            "{label}: tactical selected action sequence mismatch"
        );

        let completed_combats = rust_out.summary.combats as usize;
        for c_idx in 0..completed_combats {
            let rc = &rust_ep[3][c_idx];
            let ec = &elixir_ep[3][c_idx];
            assert_eq!(rc["hp"], ec["hp"], "{label}: combat {c_idx} hp mismatch");
            assert_eq!(
                rc["deck_size"], ec["deck_size"],
                "{label}: combat {c_idx} deck_size mismatch"
            );
            assert_eq!(
                rc["value"], ec["value"],
                "{label}: combat {c_idx} value mismatch"
            );
            assert_eq!(
                rc["frames"].as_array().unwrap().len(),
                ec["frames"].as_array().unwrap().len(),
                "{label}: combat {c_idx} frame count mismatch"
            );
        }

        // 5. Verify deterministic replay of Rust's recorded actions matches summary.
        let replay_res = replay_campaign(
            Arc::clone(&catalog),
            seed,
            config.character,
            config.ascension,
            rust_strat_sel,
            rust_tac_sel,
        )
        .unwrap_or_else(|e| panic!("{label}: replay_campaign failed: {e}"));
        let replay_summary = summary_from_result(&replay_res).unwrap();
        assert_eq!(
            replay_summary, rust_out.summary,
            "{label}: replay summary mismatch"
        );

        // 6. Verify 100% browser training pipeline compatibility in Node.
        verify_node_browser_pipeline(
            seed,
            character,
            &rust_out.summary.to_json_value(),
            &rust_out.raw_episode_json,
        );
    }
    // Also verify evaluation mode with SWC2 end-to-end through replay and browser pipeline.
    let eval_cfg = CampaignConfig {
        seed: 100,
        character: CharacterSelection::Ironclad,
        ascension: 0,
        simulations: 4,
        exploration: 1.4,
        depth: 32,
        evaluation: true,
        max_decisions: None,
    };
    let eval_out =
        play_campaign(Arc::clone(&catalog), &model, &eval_cfg).expect("eval play_campaign");
    let eval_ep: Value = serde_json::from_str(&eval_out.raw_episode_json).unwrap();
    let eval_replay = replay_campaign(
        Arc::clone(&catalog),
        100,
        CharacterSelection::Ironclad,
        0,
        extract_strategic_selected(&eval_ep),
        extract_tactical_selected(&eval_ep),
    )
    .expect("eval replay_campaign");
    assert_eq!(summary_from_result(&eval_replay).unwrap(), eval_out.summary);
    verify_node_browser_pipeline(
        100,
        "ironclad",
        &eval_out.summary.to_json_value(),
        &eval_out.raw_episode_json,
    );
}

#[test]
fn benchmark_rust_campaign_self_play() {
    let catalog = load_catalog();
    let swc2_bytes = generate_swc2_model(42);
    let model = CampaignModel::from_swc2_bytes(&swc2_bytes).expect("decode SWC2 campaign model");

    for sims in [4usize, 8usize] {
        let config = CampaignConfig {
            seed: 100,
            character: CharacterSelection::Ironclad,
            ascension: 0,
            simulations: sims,
            exploration: 1.4,
            depth: 32,
            evaluation: false,
            max_decisions: None,
        };
        let t0 = Instant::now();
        let out = play_campaign(Arc::clone(&catalog), &model, &config).expect("play_campaign");
        let elapsed_ms = t0.elapsed().as_secs_f64() * 1_000.0;
        eprintln!(
            "[bench] Rust play_campaign seed=100 ironclad sims={sims}: {:.1} ms \
             (decisions={}, combats={}, strategic={}, tactical={}, raw_json={} bytes)",
            elapsed_ms,
            out.summary.decisions,
            out.summary.combats,
            out.timing.strategic_decisions,
            out.timing.tactical_decisions,
            out.raw_episode_json.len(),
        );
    }
}

struct UniformDriver;

impl CampaignDriver for UniformDriver {
    type StrategicRecord = ();
    type TacticalRecord = ();

    fn choose_strategic(
        &mut self,
        frame: &StrategicFrame,
        mode: PolicyMode,
        rng: &mut Rng,
        _collect: bool,
    ) -> Result<(PolicySelection, Option<()>), String> {
        let n = frame.actions.len();
        let weights = vec![1.0 / (n as f64); n];
        let sel = policy::select_index(mode, &weights, rng)?;
        Ok((sel, Some(())))
    }

    fn predict_tactical(&mut self, frame: &PositionFrame) -> Result<SearchGuideOutput, String> {
        let n = frame.actions.len();
        Ok(SearchGuideOutput {
            policy: vec![1.0 / (n as f64); n],
            value: [0.5, 0.5],
        })
    }

    fn record_tactical(&mut self, _frame: &PositionFrame) -> Result<(), String> {
        Ok(())
    }
}

/// Proves 100% bit-for-bit parity of `search.rs` + `runner.rs` + `campaign_self_play.rs`
/// against Elixir `SpireSwarm.CampaignSelfPlay.play/5` with a zero-ULP-difference
/// uniform guide across all 4 characters in both training and evaluation modes.
#[test]
fn campaign_uniform_guide_exact_parity() {
    let catalog = load_catalog();
    let root = repo_root();
    let sim_dir = root.join("sim");

    let cases: Vec<(i64, &str, bool, usize)> = vec![
        (100, "ironclad", false, 4),
        (100, "ironclad", true, 4),
        (101, "silent", false, 4),
        (101, "silent", true, 4),
        (102, "defect", false, 4),
        (102, "defect", true, 4),
        (103, "watcher", false, 4),
        (103, "watcher", true, 4),
    ];

    let cases_json = serde_json::to_string(
        &cases
            .iter()
            .map(|(seed, ch, eval, sims)| {
                json!({ "seed": seed, "character": ch, "evaluation": eval, "simulations": sims })
            })
            .collect::<Vec<_>>(),
    )
    .unwrap();

    let elixir_script = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

for path <- [
      "../ml/portable/character.ex",
      "../ml/portable/sampling.ex",
      "../ml/portable/spire_tactical/features.ex",
      "../ml/portable/spire_tactical/run_features.ex",
      "../ml/portable/tactical/position.ex",
      "../ml/portable/tactical/belief.ex",
      "../ml/portable/tactical/baseline.ex",
      "../ml/portable/tactical/search.ex",
      "../ml/portable/strategic/policy.ex",
      "../ml/portable/strategic/analytics.ex",
      "../ml/portable/strategic/runner.ex",
      "../swarm/portable/spire_swarm/experience.ex",
      "../swarm/lib/spire_swarm/tensor.ex",
      "../swarm/lib/spire_swarm/tactical.ex",
      "../swarm/lib/spire_swarm/rollout.ex",
      "../swarm/lib/spire_swarm/campaign_self_play.ex"
    ] do
  Code.require_file(path)
end

[cases_json] = System.argv()
cases = JSON.decode!(cases_json)

guide = fn frame ->
  n = length(frame.actions)
  %{policy: List.duplicate(1.0 / n, n), value: [0.5, 0.5]}
end

outputs =
  Enum.map(cases, fn c ->
    options = [
      character: c["character"],
      ascension: 0,
      simulations: c["simulations"],
      exploration: 1.4,
      depth: 32,
      evaluation: c["evaluation"]
    ]
    {result, episode} = SpireSwarm.CampaignSelfPlay.play(c["seed"], guide, guide, options)
    [_, summary, strategic, tactical, _, analytics] = episode
    strat_sel =
      if summary.truncated == 1,
        do: strategic,
        else: Enum.map(strategic, &Enum.at(&1, 1))
    tac_sel =
      tactical
      |> Enum.with_index()
      |> Enum.map(fn {combat, idx} ->
        if idx == summary.combats,
          do: combat.selected,
          else: Enum.map(combat.frames, &Enum.at(&1, 2))
      end)
    %{
      summary: summary,
      analytics: analytics,
      strategic_selected: strat_sel,
      tactical_selected: tac_sel,
      status: Atom.to_string(result.status)
    }
  end)

IO.puts("<<UNIFORM_BEGIN>>")
IO.puts(SpireSwarm.CampaignSelfPlay.encode_episode(outputs))
IO.puts("<<UNIFORM_END>>")
"#;

    let output = Command::new("mix")
        .env("MIX_OS_CONCURRENCY_LOCK", "0")
        .arg("run")
        .arg("--no-start")
        .arg("-e")
        .arg(elixir_script)
        .arg("--")
        .arg(&cases_json)
        .current_dir(&sim_dir)
        .output()
        .expect("failed to run mix in sim/");
    assert!(
        output.status.success(),
        "mix run failed:\n{}",
        String::from_utf8_lossy(&output.stderr)
    );

    let stdout = String::from_utf8_lossy(&output.stdout);
    let start = stdout.find("<<UNIFORM_BEGIN>>").unwrap() + "<<UNIFORM_BEGIN>>".len();
    let end = stdout[start..].find("<<UNIFORM_END>>").unwrap() + start;
    let elixir_results: Vec<Value> = serde_json::from_str(stdout[start..end].trim()).unwrap();

    let potion_pool = default_potion_pool(&catalog).unwrap();
    for (idx, &(seed, ch, eval, sims)) in cases.iter().enumerate() {
        let case = campaign_case(
            Arc::clone(&catalog),
            seed,
            CharacterSelection::from_str(ch).unwrap(),
            0,
        )
        .unwrap();
        let runner_config = RunnerConfig {
            limit: DEFAULT_DECISION_LIMIT,
            combat_limit: DEFAULT_COMBAT_LIMIT,
            evaluation: eval,
            collect: true,
            search: SearchConfig {
                simulations: sims,
                depth: 32,
                exploration: 1.4,
                dirichlet_noise: !eval,
                ..SearchConfig::default()
            },
            potion_pool: Some(potion_pool.clone()),
        };
        let mut driver = UniformDriver;
        let res =
            run_campaign_loop(case.run, case.policy_rng, &mut driver, &runner_config).unwrap();
        let summary = summary_from_result(&res).unwrap();
        let strat_sel: Vec<usize> = match &res.capped_strategic {
            Some(sel) => sel.clone(),
            None => res.strategic.iter().map(|r| r.selected).collect(),
        };
        let mut tac_sel: Vec<Vec<usize>> = res
            .combats
            .iter()
            .map(|c| c.decisions.iter().map(|d| d.selected).collect())
            .collect();
        if let Some(pending) = &res.pending_combat {
            tac_sel.push(pending.clone());
        }

        let ex = &elixir_results[idx];
        let label = format!("uniform seed={seed} char={ch} eval={eval} sims={sims}");
        assert_eq!(
            summary.to_json_value(),
            ex["summary"],
            "{label}: summary mismatch"
        );
        assert_eq!(
            res.analytics.to_json_value(),
            ex["analytics"],
            "{label}: analytics mismatch"
        );
        assert_eq!(
            json!(strat_sel),
            ex["strategic_selected"],
            "{label}: strategic_selected mismatch"
        );
        assert_eq!(
            json!(tac_sel),
            ex["tactical_selected"],
            "{label}: tactical_selected mismatch"
        );
    }
}
