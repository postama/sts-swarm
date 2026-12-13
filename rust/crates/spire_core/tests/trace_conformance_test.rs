use std::path::PathBuf;
use std::process::Command;
use std::sync::{Arc, OnceLock};

use serde_json::{json, Value};

use spire_core::catalog::BoardGameCatalog;
use spire_core::model_observation::canonical_json;
use spire_core::rollout::CharacterSelection;
use spire_core::trace::{
    campaign_playback, campaign_playback_json, format_label, localized_enemy_name, localized_name,
};

fn repo_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("crates/")
        .parent()
        .expect("rust/")
        .parent()
        .expect("repo root")
        .to_path_buf()
}

fn load_catalog() -> Arc<BoardGameCatalog> {
    static CATALOG: OnceLock<Arc<BoardGameCatalog>> = OnceLock::new();
    Arc::clone(CATALOG.get_or_init(|| {
        let path = repo_root().join("rust/data/board_game_catalog.json");
        let text = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        Arc::new(BoardGameCatalog::from_json(&text).expect("parse board_game_catalog.json"))
    }))
}

const ELIXIR_PRELUDE: &str = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

Code.require_file("../ml/portable/character.ex")
Code.require_file("../ml/portable/sampling.ex")
Code.require_file("../ml/portable/tactical/position.ex")
Code.require_file("../ml/portable/tactical/belief.ex")
Code.require_file("../ml/portable/tactical/baseline.ex")
Code.require_file("../ml/portable/tactical/search.ex")
Code.require_file("../ml/portable/strategic/policy.ex")
Code.require_file("../ml/portable/strategic/analytics.ex")
Code.require_file("../ml/portable/strategic/runner.ex")
Code.require_file("../swarm/lib/spire_swarm/rollout.ex")
Code.require_file("../swarm/lib/spire_swarm/campaign_self_play.ex")
Code.require_file("../swarm/lib/spire_swarm/trace.ex")
"#;

fn run_elixir_swarm(code: &str) -> Value {
    let sim_dir = repo_root().join("sim");
    let full_code = format!("{ELIXIR_PRELUDE}\n{code}");
    let output = Command::new("mix")
        .arg("run")
        .arg("--no-start")
        .arg("-e")
        .arg(&full_code)
        .current_dir(&sim_dir)
        .env("MIX_OS_CONCURRENCY_LOCK", "0")
        .output()
        .expect("invoke mix run in sim/");

    if !output.status.success() {
        panic!(
            "Elixir oracle failed (status {:?}):\nstdout:\n{}\nstderr:\n{}",
            output.status.code(),
            String::from_utf8_lossy(&output.stdout),
            String::from_utf8_lossy(&output.stderr)
        );
    }

    let stdout = String::from_utf8(output.stdout).expect("valid utf8 stdout");
    let line = stdout
        .lines()
        .rev()
        .find(|l| l.starts_with("ORACLE_JSON:"))
        .unwrap_or_else(|| panic!("missing ORACLE_JSON marker in stdout:\n{stdout}"));
    serde_json::from_str(&line["ORACLE_JSON:".len()..]).expect("parse oracle JSON")
}

fn first_json_diff(path: &str, left: &Value, right: &Value) -> Option<String> {
    if left == right {
        return None;
    }
    match (left, right) {
        (Value::Object(a), Value::Object(b)) => {
            for (k, va) in a {
                match b.get(k) {
                    None => {
                        return Some(format!(
                            "{path}.{k}: present in Rust ({va}), missing in Elixir"
                        ))
                    }
                    Some(vb) => {
                        if let Some(diff) = first_json_diff(&format!("{path}.{k}"), va, vb) {
                            return Some(diff);
                        }
                    }
                }
            }
            for (k, vb) in b {
                if !a.contains_key(k) {
                    return Some(format!(
                        "{path}.{k}: missing in Rust, present in Elixir ({vb})"
                    ));
                }
            }
            None
        }
        (Value::Array(a), Value::Array(b)) => {
            if a.len() != b.len() {
                return Some(format!(
                    "{path}: array len mismatch (Rust {} vs Elixir {})",
                    a.len(),
                    b.len()
                ));
            }
            for (i, (va, vb)) in a.iter().zip(b.iter()).enumerate() {
                if let Some(diff) = first_json_diff(&format!("{path}[{i}]"), va, vb) {
                    return Some(diff);
                }
            }
            None
        }
        _ => Some(format!("{path}: Rust={left} vs Elixir={right}")),
    }
}

#[test]
fn localization_names_and_labels_match_elixir() {
    let elixir = run_elixir_swarm(
        r#"
        # Exercise private-equivalent name/enemy_name/label via SpireSwarm.Trace's own embedded tables
        # and verify known card, relic, potion, monster, and fallback strings.
        loc = Path.expand("../assets/board_game_mod/resources/localization/eng", File.cwd!())
        files = ~w(DefaultMod-Card-Strings.json DefaultMod-Relic-Strings.json DefaultMod-Potion-Strings.json)
        names =
          Map.new(
            Enum.flat_map(files, fn f ->
              for {k, %{"NAME" => n}} <- JSON.decode!(File.read!(Path.join(loc, f))), do: {k, n}
            end) ++
              for(%{"id" => k, "name" => n} <- JSON.decode!(File.read!(Path.join(loc, "Bestiary-Monsters.json")))["monsters"], do: {k, n})
          )

        label_fn = fn v ->
          v
          |> String.replace_prefix("BoardGame:", "")
          |> String.replace_prefix("BG", "")
          |> String.replace(~r/_[RGBPW](?=\+?$)/, "")
          |> String.replace(~r/([a-z])([A-Z])/, "\\1 \\2")
          |> String.replace("_", " ")
          |> String.split()
          |> Enum.map_join(" ", &String.capitalize/1)
        end

        name_fn = fn key ->
          base = String.trim_trailing(key, "+")
          stripped = base |> String.replace_prefix("BoardGame:", "") |> String.replace_prefix("BG", "")
          n = names[base] || names["BoardGame:" <> base] || names["BoardGame:" <> stripped] || label_fn.(base)
          if base == key, do: n, else: n <> "+"
        end

        enemy_fn = fn key ->
          canonical = key |> String.split("_", parts: 2) |> hd() |> String.trim_trailing("!")
          names[key] || names[canonical] || name_fn.(canonical)
        end

        keys = [
          "BGStrike_R", "BGStrike_R+", "BGDefend_G", "BGBash+", "BGNeutralize",
          "BGZap+", "BGEruption", "BoardGame:BurningBlood", "BGRing of the Snake",
          "BGCrackedCore", "BoardGame:BGMiracles", "BoardGame:BGTheDieRelic",
          "BoardGame:BGFirePotion", "BoardGame:UnknownCamelCase_R+", "simple_snake_case"
        ]
        enemies = [
          "JawWorm", "JawWorm_A1", "Cultist!", "RedLouse_2", "BoardGame:BGFungiBeast", "UnknownBoss_3"
        ]

        out = %{
          names: Map.new(keys, &{&1, name_fn.(&1)}),
          enemies: Map.new(enemies, &{&1, enemy_fn.(&1)}),
          labels: Map.new(keys, &{&1, label_fn.(&1)})
        }
        IO.puts("ORACLE_JSON:" <> JSON.encode!(out))
        "#,
    );

    for (key, expected) in elixir["names"].as_object().unwrap() {
        assert_eq!(
            localized_name(key),
            expected.as_str().unwrap(),
            "localized_name mismatch for {key}"
        );
    }
    for (key, expected) in elixir["enemies"].as_object().unwrap() {
        assert_eq!(
            localized_enemy_name(key),
            expected.as_str().unwrap(),
            "localized_enemy_name mismatch for {key}"
        );
    }
    for (key, expected) in elixir["labels"].as_object().unwrap() {
        assert_eq!(
            format_label(key),
            expected.as_str().unwrap(),
            "format_label mismatch for {key}"
        );
    }
}

#[test]
fn campaign_playback_exact_json_parity_across_characters_and_ascensions() {
    let catalog = load_catalog();

    // Generate real multi-floor campaigns across all 4 characters (via both explicit
    // character names and `"all"` round-robin) and multiple ascensions in Elixir, then
    // verify bit-for-bit JSON parity between Elixir `SpireSwarm.Trace.campaign_playback/6`
    // and Rust `spire_core::trace::campaign_playback`.
    let cases = run_elixir_swarm(
        r#"
        alias Spire.Content.BoardGame.Potions
        alias SpireML.Strategic.Runner
        alias SpireML.Tactical.Baseline
        alias SpireSwarm.{CampaignSelfPlay, Rollout, Trace}

        guide = fn frame ->
          action = Baseline.greedy_action(frame)
          policy = Enum.map(frame.actions, &if(&1 == action, do: 1.0, else: 0.0))
          %{policy: policy, value: [0.5, 0.5]}
        end

        specs = [
          {0, 0, "all"},
          {1, 0, "all"},
          {2, 0, "all"},
          {3, 0, "all"},
          {7, 1, "ironclad"},
          {11, 5, "silent"},
          {19, 10, "defect"},
          {23, 2, "watcher"}
        ]

        results =
          Enum.map(specs, fn {seed, ascension, character} ->
            {run, rng} = Rollout.campaign_case(seed, ascension, character)
            search = [simulations: 1, depth: 8, potion_pool: Potions.shuffled_deck(0)]
            settings = [combat_limit: 150, sample_combat: false, collect: true]
            played = Runner.play(run, rng, :heuristic, guide, search, 2_000, settings)

            strategic =
              played.capped_strategic || Enum.map(played.strategic, & &1.selected)

            combats =
              Enum.map(played.combats, fn c -> Enum.map(c.decisions, & &1.selected) end) ++
                if(played.pending_combat, do: [played.pending_combat], else: [])

            summary = CampaignSelfPlay.summary(played)
            trace = Trace.campaign_playback(seed, strategic, combats, summary, ascension, character)

            %{
              seed: seed,
              ascension: ascension,
              character: character,
              strategic: strategic,
              combats: combats,
              summary: summary,
              trace: trace
            }
          end)

        IO.puts("ORACLE_JSON:" <> JSON.encode!(results))
        "#,
    );

    let cases_arr = cases.as_array().expect("cases array");
    assert_eq!(cases_arr.len(), 8);

    let mut total_floors = 0usize;
    let mut total_combats = 0usize;
    let mut saw_shop_or_campfire_or_event = false;

    for case in cases_arr {
        let seed = case["seed"].as_i64().unwrap();
        let ascension = case["ascension"].as_u64().unwrap() as u8;
        let char_str = case["character"].as_str().unwrap();
        let character = CharacterSelection::from_str(char_str).unwrap();

        let strategic: Vec<usize> = case["strategic"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_u64().unwrap() as usize)
            .collect();
        let combats: Vec<Vec<usize>> = case["combats"]
            .as_array()
            .unwrap()
            .iter()
            .map(|list| {
                list.as_array()
                    .unwrap()
                    .iter()
                    .map(|v| v.as_u64().unwrap() as usize)
                    .collect()
            })
            .collect();
        let summary = &case["summary"];
        let elixir_trace = &case["trace"];
        assert!(
            elixir_trace.get("error").is_none(),
            "Elixir trace returned error for seed {seed}: {elixir_trace}"
        );

        let rust_trace = campaign_playback(
            Arc::clone(&catalog),
            seed,
            character,
            ascension,
            &strategic,
            &combats,
            Some(summary),
        )
        .unwrap_or_else(|e| {
            panic!("Rust campaign_playback failed for seed={seed} char={char_str} asc={ascension}: {e}")
        });

        if let Some(diff) = first_json_diff("trace", &rust_trace, elixir_trace) {
            panic!("Trace JSON mismatch for seed={seed} char={char_str} asc={ascension}:\n{diff}");
        }
        assert_eq!(canonical_json(&rust_trace), canonical_json(elixir_trace));
        assert_eq!(rust_trace["verification"], json!("recorded_actions"));

        // Also verify recorded_summary = None produces the exact same trace.
        let rust_trace_unchecked = campaign_playback(
            Arc::clone(&catalog),
            seed,
            character,
            ascension,
            &strategic,
            &combats,
            None,
        )
        .expect("unchecked campaign_playback");
        assert_eq!(rust_trace_unchecked, rust_trace);

        let floors = rust_trace["floors"].as_array().unwrap();
        total_floors += floors.len();
        for floor in floors {
            if !floor["combat"].is_null() {
                total_combats += 1;
            }
            if matches!(
                floor["kind"].as_str(),
                Some("shop" | "campfire" | "event" | "treasure")
            ) {
                saw_shop_or_campfire_or_event = true;
            }
        }
    }

    assert!(
        total_floors >= 16,
        "expected multi-floor coverage across 8 campaigns, got {total_floors} floors"
    );
    assert!(
        total_combats >= 8,
        "expected combat coverage across 8 campaigns, got {total_combats} combats"
    );
    assert!(
        saw_shop_or_campfire_or_event,
        "expected non-combat room coverage (shop/campfire/event/treasure)"
    );
}

#[test]
fn campaign_playback_error_contracts_match_elixir() {
    let catalog = load_catalog();

    // 1. Missing strategic action index
    let err = campaign_playback(
        Arc::clone(&catalog),
        0,
        CharacterSelection::All,
        0,
        &[],
        &[],
        None,
    )
    .expect_err("empty strategic indices should fail");
    assert_eq!(err, "Missing or invalid recorded action index.");

    let json_err = campaign_playback_json(
        Arc::clone(&catalog),
        0,
        CharacterSelection::All,
        0,
        &[],
        &[],
        None,
    );
    assert_eq!(
        json_err,
        json!({ "error": "Missing or invalid recorded action index." })
    );

    // 2. Out-of-bounds strategic action index
    let err = campaign_playback(
        Arc::clone(&catalog),
        0,
        CharacterSelection::All,
        0,
        &[999],
        &[],
        None,
    )
    .expect_err("out-of-bounds strategic index should fail");
    assert_eq!(err, "Recorded action index is outside the legal actions.");

    // 3. Summary mismatch returns exact error
    let case = run_elixir_swarm(
        r#"
        alias Spire.Content.BoardGame.Potions
        alias SpireML.Strategic.Runner
        alias SpireML.Tactical.Baseline
        alias SpireSwarm.{CampaignSelfPlay, Rollout}

        guide = fn frame ->
          action = Baseline.greedy_action(frame)
          policy = Enum.map(frame.actions, &if(&1 == action, do: 1.0, else: 0.0))
          %{policy: policy, value: [0.5, 0.5]}
        end

        {run, rng} = Rollout.campaign_case(0, 0, "ironclad")
        played = Runner.play(run, rng, :heuristic, guide, [simulations: 1, depth: 8, potion_pool: Potions.shuffled_deck(0)], 2_000, [combat_limit: 150, sample_combat: false, collect: true])
        strategic = played.capped_strategic || Enum.map(played.strategic, & &1.selected)
        combats = Enum.map(played.combats, fn c -> Enum.map(c.decisions, & &1.selected) end) ++ if(played.pending_combat, do: [played.pending_combat], else: [])
        summary = CampaignSelfPlay.summary(played)
        IO.puts("ORACLE_JSON:" <> JSON.encode!(%{strategic: strategic, combats: combats, summary: summary}))
        "#,
    );

    let strategic: Vec<usize> = case["strategic"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_u64().unwrap() as usize)
        .collect();
    let combats: Vec<Vec<usize>> = case["combats"]
        .as_array()
        .unwrap()
        .iter()
        .map(|list| {
            list.as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_u64().unwrap() as usize)
                .collect()
        })
        .collect();
    let mut bad_summary = case["summary"].clone();
    bad_summary["hp"] = json!(999);

    let err = campaign_playback(
        Arc::clone(&catalog),
        0,
        CharacterSelection::Ironclad,
        0,
        &strategic,
        &combats,
        Some(&bad_summary),
    )
    .expect_err("summary mismatch should fail");
    assert_eq!(err, "Playback did not match the recorded campaign summary.");

    // 4. Unused strategic actions at end of campaign
    let mut extra_strategic = strategic.clone();
    extra_strategic.push(0);
    let err = campaign_playback(
        Arc::clone(&catalog),
        0,
        CharacterSelection::Ironclad,
        0,
        &extra_strategic,
        &combats,
        None,
    )
    .expect_err("extra strategic actions should fail");
    assert_eq!(err, "Unused recorded actions at the end of the campaign.");

    // 5. Missing combat action list
    let err = campaign_playback(
        Arc::clone(&catalog),
        0,
        CharacterSelection::Ironclad,
        0,
        &strategic,
        &[],
        None,
    )
    .expect_err("missing combat action lists should fail");
    assert_eq!(err, "Missing recorded action list for combat.");
}

#[test]
fn campaign_playback_random_policy_wide_coverage_parity() {
    let catalog = load_catalog();

    // Run additional seeds with `:random` strategic policy to exercise diverse
    // room types (events, shops, campfires, treasures, elites), skips, and smiths.
    let cases = run_elixir_swarm(
        r#"
        alias Spire.Content.BoardGame.Potions
        alias SpireML.Strategic.Runner
        alias SpireML.Tactical.Baseline
        alias SpireSwarm.{CampaignSelfPlay, Rollout, Trace}

        guide = fn frame ->
          action = Baseline.greedy_action(frame)
          policy = Enum.map(frame.actions, &if(&1 == action, do: 1.0, else: 0.0))
          %{policy: policy, value: [0.5, 0.5]}
        end

        specs = [
          {101, 0, "ironclad"},
          {102, 0, "silent"},
          {103, 0, "defect"},
          {104, 0, "watcher"}
        ]

        results =
          Enum.map(specs, fn {seed, ascension, character} ->
            {run, rng} = Rollout.campaign_case(seed, ascension, character)
            search = [simulations: 1, depth: 8, potion_pool: Potions.shuffled_deck(0)]
            settings = [combat_limit: 150, sample_combat: false, collect: true]
            played = Runner.play(run, rng, :random, guide, search, 2_000, settings)

            strategic =
              played.capped_strategic || Enum.map(played.strategic, & &1.selected)

            combats =
              Enum.map(played.combats, fn c -> Enum.map(c.decisions, & &1.selected) end) ++
                if(played.pending_combat, do: [played.pending_combat], else: [])

            summary = CampaignSelfPlay.summary(played)
            trace = Trace.campaign_playback(seed, strategic, combats, summary, ascension, character)

            %{
              seed: seed,
              ascension: ascension,
              character: character,
              strategic: strategic,
              combats: combats,
              summary: summary,
              trace: trace
            }
          end)

        IO.puts("ORACLE_JSON:" <> JSON.encode!(results))
        "#,
    );

    for case in cases.as_array().expect("cases array") {
        let seed = case["seed"].as_i64().unwrap();
        let ascension = case["ascension"].as_u64().unwrap() as u8;
        let char_str = case["character"].as_str().unwrap();
        let character = CharacterSelection::from_str(char_str).unwrap();
        let strategic: Vec<usize> = case["strategic"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_u64().unwrap() as usize)
            .collect();
        let combats: Vec<Vec<usize>> = case["combats"]
            .as_array()
            .unwrap()
            .iter()
            .map(|list| {
                list.as_array()
                    .unwrap()
                    .iter()
                    .map(|v| v.as_u64().unwrap() as usize)
                    .collect()
            })
            .collect();
        let summary = &case["summary"];
        let elixir_trace = &case["trace"];

        let rust_trace = campaign_playback(
            Arc::clone(&catalog),
            seed,
            character,
            ascension,
            &strategic,
            &combats,
            Some(summary),
        )
        .unwrap_or_else(|e| panic!("Rust playback failed for seed={seed}: {e}"));

        if let Some(diff) = first_json_diff("trace", &rust_trace, elixir_trace) {
            panic!("Trace JSON mismatch for random seed={seed} ({char_str}):\n{diff}");
        }
        assert_eq!(canonical_json(&rust_trace), canonical_json(elixir_trace));
    }
}
