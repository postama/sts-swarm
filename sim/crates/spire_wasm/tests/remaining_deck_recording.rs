use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::Arc;

use spire_core::{
    play_campaign, BoardGameCatalog, CampaignConfig, CampaignModel, CharacterSelection,
    DEFAULT_EXPLORATION, DEFAULT_SEARCH_DEPTH,
};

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

fn run_node_script(script: &str) -> String {
    let child = Command::new("node")
        .arg("--input-type=module")
        .arg("-e")
        .arg(script)
        .current_dir(repo_root())
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("failed to spawn node");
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

#[test]
fn remaining_deck_recording_matches_native_and_wasm() {
    let root = repo_root();
    for artifact in [
        "swarm/web/rust_wasm/spire_wasm.js",
        "swarm/web/rust_wasm/spire_wasm_bg.wasm",
    ] {
        assert!(
            root.join(artifact).is_file(),
            "missing {artifact}; build swarm/web/rust_wasm first"
        );
    }

    let script = r#"
import { campaignSchemaFor, freshCampaignModel } from "./swarm/web/campaign_model.mjs";
import init, { run_campaign } from "./swarm/web/rust_wasm/spire_wasm.js";
import { readFile } from "node:fs/promises";

const wasm = await readFile("./swarm/web/rust_wasm/spire_wasm_bg.wasm");
await init({ module_or_path: wasm });
const arch = { width: 16, heads: 2, layers: 1 };
const model = new Uint8Array(freshCampaignModel(101, campaignSchemaFor(arch)));
const config = { seed: 101, character: "ironclad", ascension: 0, simulations: 1, evaluation: true, ...arch };
const { raw } = JSON.parse(run_campaign(JSON.stringify(config), model));
console.log(JSON.stringify([Array.from(model), raw]));
"#;
    let output = run_node_script(script);
    let (model_bytes, wasm_raw): (Vec<u8>, String) = serde_json::from_str(&output).unwrap();
    let wasm_episode: serde_json::Value = serde_json::from_str(&wasm_raw).unwrap();
    let model = CampaignModel::from_swc2_bytes(&model_bytes).unwrap();
    let catalog = Arc::new(
        BoardGameCatalog::from_json(include_str!("../../../data/board_game_catalog.json")).unwrap(),
    );
    let native = play_campaign(
        catalog,
        &model,
        &CampaignConfig {
            seed: 101,
            character: CharacterSelection::Ironclad,
            ascension: 0,
            simulations: 1,
            exploration: DEFAULT_EXPLORATION,
            depth: DEFAULT_SEARCH_DEPTH,
            evaluation: true,
            max_decisions: None,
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
