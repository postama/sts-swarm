use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::{json, Value};

use spire_core::ast::{Quantity, Rule, Target};
use spire_core::catalog::{BoardGameCatalog, Card, Catalog};
use spire_core::codec;
use spire_core::combat::CombatOptions;
use spire_core::model_observation::{
    canonical_json, combat_action_pairs, engine_combat_action, engine_run_action, observation_key,
    observe_combat, observe_combat_with_cache, observe_run, observe_run_with_cache, observe_state,
    run_action_pairs, CombatActionRef, StaticObservationCache,
};
use spire_core::position::{self, FrameOptions};
use spire_core::powers::PowerChangeOps;
use spire_core::run::{BoardGameOptions, Run, RunAction, RunPhase};
use spire_core::run_decks::Character;
use spire_core::run_items::{RunItemAction, RunItemsOptions};
use spire_core::run_map::{ActRegion, RoomKind, RunMap, RunMapRoom};
use spire_core::state::{State, Zones};
use spire_core::subsystems::PotionInventoryOps;
use spire_core::types::{
    Action, Actor, ActorRole, Combat, CombatAction, CombatPhase, OrbBoard, PotionInventory,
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

// ---------------------------------------------------------------------------
// Inline Elixir Oracle for ModelObservation + Tactical.Position
// ---------------------------------------------------------------------------

const ELIXIR_OBS_ORACLE: &str = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

Code.require_file("../ml/portable/tactical/position.ex")

defmodule ObsOracle do
  alias Spire.{Codec, Combat, ModelObservation, Run}
  alias SpireML.Tactical.Position

  def main do
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      trimmed = String.trim(line)
      if trimmed != "" do
        resp =
          try do
            req = JSON.decode!(trimmed)
            %{ok: true, result: handle(req)}
          rescue
            e -> %{ok: false, error: Exception.message(e), kind: inspect(e.__struct__)}
          catch
            kind, value -> %{ok: false, error: inspect(value), kind: Atom.to_string(kind)}
          end
        IO.puts(encode_canonical(resp))
      end
    end)
  end

  defp handle(%{"op" => "observe_combat", "combat" => doc}) do
    combat = Codec.decode_combat(JSON.encode!(doc))
    obs = ModelObservation.observe(combat)
    pairs = ModelObservation.combat_action_pairs(combat)
    %{
      observation: serialize_term(obs),
      action_refs: Enum.map(pairs, fn {ref, _} -> serialize_term(ref) end),
      action_pairs_count: length(pairs)
    }
  end

  defp handle(%{"op" => "observe_state", "state" => doc}) do
    state = Codec.decode_state(JSON.encode!(doc))
    %{observation: serialize_term(ModelObservation.observe(state))}
  end

  defp handle(%{"op" => "position_frame", "combat" => doc}) do
    combat = Codec.decode_combat(JSON.encode!(doc))
    frame = Position.frame(combat)
    %{
      observation: serialize_term(frame.observation),
      actions: Enum.map(frame.actions, &serialize_term/1),
      action_references: Enum.map(Position.action_references(combat), &serialize_term/1),
      pass_loss: Position.pass_loss(combat),
      outcome: serialize_term(Position.outcome(combat)),
      previews: Enum.map(frame.previews, &serialize_term/1)
    }
  end

  defp handle(%{"op" => "observe_run", "run" => doc}) do
    run = Codec.decode_run(JSON.encode!(doc))
    obs = ModelObservation.observe(run)
    %{observation: serialize_term(obs)}
  end

  defp serialize_term(%MapSet{} = set) do
    set
    |> Enum.map(&serialize_term/1)
    |> Enum.sort_by(&encode_canonical/1)
  end

  defp serialize_term(%{ordering: :unordered, multiplicities: mult}) when is_map(mult) do
    entries =
      mult
      |> Enum.map(fn {k, v} -> %{"key" => serialize_term(k), "count" => v} end)
      |> Enum.sort_by(&encode_canonical(&1["key"]))
    %{"ordering" => "unordered", "multiplicities" => entries}
  end

  defp serialize_term(%_{} = struct) do
    struct |> Map.from_struct() |> serialize_term()
  end

  defp serialize_term(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {key_to_string(k), serialize_term(v)} end)
  end

  defp serialize_term(list) when is_list(list), do: Enum.map(list, &serialize_term/1)
  defp serialize_term(tuple) when is_tuple(tuple),
    do: tuple |> Tuple.to_list() |> Enum.map(&serialize_term/1)
  defp serialize_term(nil), do: nil
  defp serialize_term(b) when is_boolean(b), do: b
  defp serialize_term(a) when is_atom(a), do: Atom.to_string(a)
  defp serialize_term(other), do: other

  defp key_to_string(k) when is_binary(k), do: k
  defp key_to_string(k) when is_atom(k), do: Atom.to_string(k)
  defp key_to_string(k) when is_integer(k), do: Integer.to_string(k)
  defp key_to_string(k) when is_tuple(k), do: encode_canonical(serialize_term(k))

  defp encode_canonical(value) do
    value
    |> normalize_json()
    |> JSON.encode!(&encode_sorted/2)
  end

  defp normalize_json(%MapSet{} = s), do: serialize_term(s)
  defp normalize_json(%_{} = s), do: s |> Map.from_struct() |> normalize_json()
  defp normalize_json(map) when is_map(map),
    do: Map.new(map, fn {k, v} -> {key_to_string(k), normalize_json(v)} end)
  defp normalize_json(list) when is_list(list), do: Enum.map(list, &normalize_json/1)
  defp normalize_json(nil), do: nil
  defp normalize_json(b) when is_boolean(b), do: b
  defp normalize_json(a) when is_atom(a), do: Atom.to_string(a)
  defp normalize_json(other), do: other

  defp encode_sorted(value, encoder) when is_map(value) do
    value |> Enum.sort_by(&elem(&1, 0)) |> :json.encode_key_value_list(encoder)
  end
  defp encode_sorted(value, encoder), do: JSON.protocol_encode(value, encoder)
end

ObsOracle.main()
"#;

struct ObsElixirOracle {
    _child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
}

impl ObsElixirOracle {
    fn global() -> &'static Mutex<ObsElixirOracle> {
        static INSTANCE: OnceLock<Mutex<ObsElixirOracle>> = OnceLock::new();
        INSTANCE.get_or_init(|| Mutex::new(Self::spawn()))
    }

    fn spawn() -> Self {
        let sim_dir = repo_root().join("sim");
        let mut child = Command::new("mix")
            .args(["run", "--no-start", "-e", ELIXIR_OBS_ORACLE])
            .current_dir(&sim_dir)
            .env("MIX_OS_CONCURRENCY_LOCK", "0")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .expect("spawn Elixir ObsOracle");

        let stdin = child.stdin.take().expect("oracle stdin");
        let stdout = BufReader::new(child.stdout.take().expect("oracle stdout"));
        Self {
            _child: child,
            stdin,
            stdout,
        }
    }

    fn call(req: Value) -> Value {
        let mut guard = Self::global().lock().expect("lock ObsElixirOracle");
        let line = serde_json::to_string(&req).expect("serialize request");
        writeln!(guard.stdin, "{line}").expect("write request");
        guard.stdin.flush().expect("flush request");

        let mut resp_line = String::new();
        loop {
            resp_line.clear();
            let n = guard
                .stdout
                .read_line(&mut resp_line)
                .expect("read oracle response");
            assert!(n > 0, "Elixir ObsOracle closed stdout unexpectedly");
            let trimmed = resp_line.trim();
            if trimmed.starts_with('{') {
                let parsed: Value = serde_json::from_str(trimmed)
                    .unwrap_or_else(|e| panic!("invalid oracle JSON: {e}\nline: {trimmed}"));
                if parsed.get("ok").and_then(Value::as_bool) != Some(true) {
                    panic!("Elixir ObsOracle error: {parsed}");
                }
                return parsed["result"].clone();
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Shared Fixtures & JSON Diffing Helpers
// ---------------------------------------------------------------------------

fn bg_catalog() -> Arc<BoardGameCatalog> {
    static BG: OnceLock<Arc<BoardGameCatalog>> = OnceLock::new();
    BG.get_or_init(|| {
        let path = repo_root()
            .join("rust")
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        Arc::new(BoardGameCatalog::from_json(&raw).expect("parse board_game_catalog.json"))
    })
    .clone()
}

fn static_cache() -> &'static StaticObservationCache {
    StaticObservationCache::get_or_init_global(&bg_catalog()).expect("init StaticObservationCache")
}

fn assert_json_eq(label: &str, rust: &Value, elixir: &Value) {
    if canonical_json(rust) != canonical_json(elixir) {
        let diff = find_first_diff("", rust, elixir)
            .unwrap_or_else(|| "values differed in canonical form".to_owned());
        panic!("{label}: JSON mismatch!\n{diff}");
    }
}

fn find_first_diff(path: &str, a: &Value, b: &Value) -> Option<String> {
    if a == b {
        return None;
    }
    match (a, b) {
        (Value::Object(ma), Value::Object(mb)) => {
            for k in ma.keys() {
                if !mb.contains_key(k) {
                    return Some(format!(
                        "extra key in Rust at {path}.{k}: {}",
                        serde_json::to_string(&ma[k]).unwrap()
                    ));
                }
            }
            for k in mb.keys() {
                if !ma.contains_key(k) {
                    return Some(format!(
                        "missing key in Rust at {path}.{k}: {}",
                        serde_json::to_string(&mb[k]).unwrap()
                    ));
                }
            }
            for k in ma.keys() {
                if let Some(d) = find_first_diff(&format!("{path}.{k}"), &ma[k], &mb[k]) {
                    return Some(d);
                }
            }
            None
        }
        (Value::Array(la), Value::Array(lb)) => {
            if la.len() != lb.len() {
                return Some(format!(
                    "array len mismatch at {path}: rust={} vs elixir={}\n  rust: {}\n  elixir: {}",
                    la.len(),
                    lb.len(),
                    serde_json::to_string(a).unwrap(),
                    serde_json::to_string(b).unwrap(),
                ));
            }
            for (i, (ea, eb)) in la.iter().zip(lb.iter()).enumerate() {
                if let Some(d) = find_first_diff(&format!("{path}[{i}]"), ea, eb) {
                    return Some(d);
                }
            }
            None
        }
        _ => Some(format!(
            "value mismatch at {path}:\n  rust:   {}\n  elixir: {}",
            serde_json::to_string(a).unwrap(),
            serde_json::to_string(b).unwrap(),
        )),
    }
}

fn assert_combat_observation_and_position_parity(label: &str, combat: &Combat) {
    let cache = static_cache();
    let encoded: Value =
        serde_json::from_str(&codec::encode_combat(combat).expect("encode combat"))
            .expect("parse combat doc");

    // 1. Compare ModelObservation.observe(%Combat{})
    let ex_obs = ObsElixirOracle::call(json!({
        "op": "observe_combat",
        "combat": encoded,
    }));
    let rust_obs = observe_combat_with_cache(combat, cache).expect("rust observe_combat");
    let rust_obs_uncached =
        observe_combat_with_cache(combat, &StaticObservationCache::new()).expect("uncached obs");
    assert_json_eq(
        &format!("{label} [cached vs uncached]"),
        &rust_obs,
        &rust_obs_uncached,
    );
    assert_json_eq(
        &format!("{label} [ModelObservation.observe(combat)]"),
        &rust_obs,
        &ex_obs["observation"],
    );

    // 2. Compare combat_action_pairs + engine_combat_action round-trip
    let pairs = combat_action_pairs(combat).expect("combat_action_pairs");
    let rust_refs: Vec<Value> = pairs.iter().map(|(r, _)| r.to_value()).collect();
    assert_json_eq(
        &format!("{label} [combat_action_pairs refs]"),
        &Value::Array(rust_refs),
        &ex_obs["action_refs"],
    );
    for (r, engine_act) in &pairs {
        let translated = engine_combat_action(combat, r).expect("engine_combat_action");
        assert_eq!(
            &translated, engine_act,
            "{label}: engine_combat_action mismatch for {r:?}"
        );
    }

    // 3. Compare Position.frame + pass_loss + action_references + outcome
    let ex_pos = ObsElixirOracle::call(json!({
        "op": "position_frame",
        "combat": encoded,
    }));
    let rust_frame = position::frame_with_cache(combat, cache, FrameOptions::default())
        .expect("position::frame");
    assert_json_eq(
        &format!("{label} [Position.frame observation]"),
        &rust_frame.observation,
        &ex_pos["observation"],
    );
    let rust_action_vals: Vec<Value> = rust_frame.actions.iter().map(|a| a.to_value()).collect();
    assert_json_eq(
        &format!("{label} [Position.frame actions]"),
        &Value::Array(rust_action_vals),
        &ex_pos["actions"],
    );
    let rust_action_refs: Vec<Value> = position::action_references_with_cache(combat, cache)
        .expect("action_references")
        .iter()
        .map(|a| a.to_value())
        .collect();
    assert_json_eq(
        &format!("{label} [Position.action_references]"),
        &Value::Array(rust_action_refs),
        &ex_pos["action_references"],
    );
    let rust_pass_loss = position::pass_loss(combat).expect("pass_loss");
    assert_json_eq(
        &format!("{label} [Position.pass_loss]"),
        &json!(rust_pass_loss),
        &ex_pos["pass_loss"],
    );
    let rust_previews = serde_json::to_value(&rust_frame.previews).expect("serialize previews");
    assert_json_eq(
        &format!("{label} [Position.frame previews]"),
        &rust_previews,
        &ex_pos["previews"],
    );

    let rust_outcome = position::outcome(combat).expect("outcome");
    assert_eq!(
        rust_outcome.won,
        ex_pos["outcome"]["won"].as_bool().unwrap(),
        "{label}: outcome.won"
    );
    assert_eq!(
        rust_outcome.hp,
        ex_pos["outcome"]["hp"].as_i64().unwrap(),
        "{label}: outcome.hp"
    );
    let ex_hp_frac = ex_pos["outcome"]["hp_fraction"].as_f64().unwrap();
    assert!(
        (rust_outcome.hp_fraction - ex_hp_frac).abs() < 1e-12,
        "{label}: outcome.hp_fraction rust={} vs elixir={}",
        rust_outcome.hp_fraction,
        ex_hp_frac
    );
    let expected_utility =
        0.8 * (if rust_outcome.won { 1.0 } else { 0.0 }) + 0.2 * rust_outcome.hp_fraction;
    assert!((rust_outcome.utility - expected_utility).abs() < 1e-12);
}

fn assert_run_observation_parity(label: &str, run: &Run) {
    let cache = static_cache();
    let encoded: Value =
        serde_json::from_str(&codec::encode_run(run).expect("encode run")).expect("parse run doc");
    let ex_obs = ObsElixirOracle::call(json!({
        "op": "observe_run",
        "run": encoded,
    }));
    let rust_obs = observe_run_with_cache(run, cache).expect("rust observe_run");
    assert_json_eq(
        &format!("{label} [ModelObservation.observe(run)]"),
        &rust_obs,
        &ex_obs["observation"],
    );

    // Also verify run_action_pairs + engine_run_action round-trip
    let pairs = run_action_pairs(run).expect("run_action_pairs");
    for (r, engine_act) in &pairs {
        let translated = engine_run_action(run, r).expect("engine_run_action");
        assert_eq!(
            &translated, engine_act,
            "{label}: engine_run_action mismatch for {r:?}"
        );
    }
}

fn build_character_combat(
    character: Character,
    encounter_key: &str,
    seed: i64,
    extra_cards: &[&str],
    extra_relics: &[&str],
    potions: &[&str],
) -> Combat {
    let bg = bg_catalog();
    let cfg = character.starter_config();
    let mut keys: Vec<String> = Vec::new();
    for (k, count) in cfg.starter_cards {
        for _ in 0..*count {
            keys.push((*k).to_owned());
        }
    }
    for &ek in extra_cards {
        keys.push(ek.to_owned());
    }

    let mut defs: BTreeMap<String, Card> = BTreeMap::new();
    let mut copies: BTreeMap<String, String> = BTreeMap::new();
    let mut deck = Vec::new();
    for (i, key) in keys.iter().enumerate() {
        let card = bg
            .card(key)
            .unwrap_or_else(|| panic!("unknown card {key}"))
            .clone();
        defs.insert(key.clone(), card);
        let cid = format!("card/{i}");
        copies.insert(cid.clone(), key.clone());
        deck.push(cid);
    }

    let catalog = Catalog::new(defs.into_values().collect(), copies).expect("catalog");
    let orb_board = if character == Character::Defect {
        Some(OrbBoard::Defect)
    } else {
        None
    };
    let player = Actor::with_orb_board(ActorRole::Player, cfg.max_hp, cfg.max_hp, orb_board)
        .expect("player");
    let mut actors = BTreeMap::new();
    actors.insert("player".to_owned(), player);

    let lineup = bg
        .encounters
        .get(encounter_key)
        .and_then(|by_asc| by_asc.get("0"))
        .unwrap_or_else(|| panic!("unknown encounter {encounter_key}"));

    let mut enemy_order = Vec::new();
    let mut enemy_rules = BTreeMap::new();
    for (idx, slot) in lineup.slots.iter().enumerate() {
        let (monster_key, _row, _) = &slot.items;
        let def = bg.monster(monster_key).expect("monster");
        let eid = format!("enemy/{idx}");
        let mut e = Actor::new(ActorRole::Enemy, def.hp, def.hp).expect("enemy");
        for t in &def.traits {
            if t == "guarded_ally" {
                e.enemy_traits
                    .push(spire_core::types::EnemyTrait::GuardedAlly);
            }
        }
        actors.insert(eid.clone(), e);
        enemy_order.push(eid.clone());
        enemy_rules.insert(eid, def.pattern.clone());
    }

    let mut state = State::new(actors, seed).expect("state");
    let mut z = Zones::new();
    z.draw = deck;
    state.put_zones("player", z).expect("put_zones");

    let pot_defs: Vec<_> = potions
        .iter()
        .map(|k| bg.potion(k).expect("potion").clone())
        .collect();
    if !pot_defs.is_empty() {
        let inv = PotionInventory::new(pot_defs, 3).expect("potion inv");
        state = PotionInventoryOps::put(state, "player", inv).expect("put potions");
    }

    let mut relics = vec![bg.relic(cfg.starter_relic).expect("starter relic").clone()];
    for &rk in extra_relics {
        relics.push(bg.relic(rk).expect("extra relic").clone());
    }

    let combat = Combat::new(
        state,
        catalog,
        "player".to_owned(),
        enemy_order,
        enemy_rules,
        CombatOptions {
            relics,
            ..Default::default()
        },
    )
    .expect("Combat::new");

    let (started, _) = combat.start().expect("Combat::start");
    started
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[test]
fn static_observation_cache_populates_all_catalog_sections_and_keys_hide_rng() {
    let bg = bg_catalog();
    let cache = StaticObservationCache::from_board_game_catalog(&bg).expect("build cache");
    assert!(cache.card_count() > 100);
    assert!(cache.relic_count() > 50);
    assert!(cache.potion_count() > 20);
    assert!(cache.power_count() > 20);
    assert!(cache.monster_count() > 20);
    assert!(cache.event_count() > 10);
    assert!(cache.has_neow());

    // ObservationKey must ignore hidden RNG state and hidden draw-pile order.
    let c1 = build_character_combat(Character::Ironclad, "BGCultist", 11, &[], &[], &[]);
    let mut c2 = c1.clone();
    c2.state.rng = spire_core::rng::Rng::new(999_999);
    let mut z = c2.state.zones("player").unwrap().clone();
    z.draw.reverse();
    c2.state.put_zones("player", z).unwrap();

    let obs1 = observe_combat_with_cache(&c1, &cache).unwrap();
    let obs2 = observe_combat_with_cache(&c2, &cache).unwrap();
    assert_eq!(observation_key(&obs1), observation_key(&obs2));

    // Changing visible player HP must change the ObservationKey.
    let mut c3 = c1.clone();
    let mut p = c3.state.actor("player").unwrap().clone();
    p.hp -= 1;
    c3.state.put_actor("player", p).unwrap();
    let obs3 = observe_combat_with_cache(&c3, &cache).unwrap();
    assert_ne!(observation_key(&obs1), observation_key(&obs3));
}

#[test]
fn combat_observation_and_position_parity_across_all_characters_and_seeds() {
    let cases = [
        (Character::Ironclad, "BGCultist", 1),
        (Character::Silent, "BGCultist", 2),
        (Character::Defect, "BGCultist", 3),
        (Character::Watcher, "BGCultist", 4),
        (Character::Ironclad, "BoardGame:Gremlin Nob", 5),
        (Character::Silent, "BoardGame:Lagavulin", 6),
        (Character::Defect, "BoardGame:3 Sentries", 7),
        (Character::Watcher, "BoardGame:TheGuardian", 8),
    ];

    for (ch, enc, seed) in cases {
        let mut combat = build_character_combat(ch, enc, seed, &[], &[], &[]);
        assert_combat_observation_and_position_parity(
            &format!("{ch:?}/{enc}/seed={seed}/turn1"),
            &combat,
        );

        // Step a few public actions (including card plays, orbs, stances, end_turn) and re-check parity
        for step_idx in 0..4 {
            if position::is_terminal(&combat) {
                break;
            }
            let refs = position::action_references(&combat).expect("refs");
            if refs.is_empty() {
                break;
            }
            // Prefer non-EndTurn action on first 2 steps, then EndTurn to reach turn 2 / discard
            let chosen = if step_idx < 2 {
                refs.iter()
                    .find(|r| !matches!(r, CombatActionRef::EndTurn))
                    .unwrap_or(&refs[0])
            } else {
                refs.iter()
                    .find(|r| matches!(r, CombatActionRef::EndTurn))
                    .unwrap_or(&refs[0])
            };
            combat = position::step(&combat, chosen).expect("position::step");
            assert_combat_observation_and_position_parity(
                &format!("{ch:?}/{enc}/seed={seed}/step={step_idx}"),
                &combat,
            );
        }
    }
}

#[test]
fn combat_observation_and_position_parity_with_potions_relics_choices_shivs_and_powers() {
    let bg = bg_catalog();

    // 1. Silent with Blade Dance (shivs + overflow choice), Survivor (discard choice), potions, and active relic
    let mut c_silent = build_character_combat(
        Character::Silent,
        "BGCultist",
        42,
        &["BGBladeDance", "BGAcrobatics"],
        &["BoardGame:BGTheDieRelic"],
        &["BGFire Potion", "BGBlock Potion"],
    );
    c_silent.state.shivs.insert("player".to_owned(), 4);
    assert_combat_observation_and_position_parity("silent/shivs+potions+die_relic", &c_silent);

    // 2. Ironclad with active power + die control + pending choice (True Grit / Headbutt)
    let mut c_iron = build_character_combat(
        Character::Ironclad,
        "BGCultist",
        99,
        &["BGTrue Grit", "BGHeadbutt", "BGBurn"],
        &["BGGambling Chip"],
        &["BGBloodPotion"],
    );
    // Apply a power with triggers
    let (next_state, _) = PowerChangeOps::resolve(
        c_iron.state.clone(),
        &spire_core::ast::PowerChange {
            op: "apply_power".to_owned(),
            owner: Target::Id("player".to_owned()),
            power: Box::new(bg.powers["BoardGame:BGBurstPower"].clone()),
            amount: Quantity::literal("count", 1),
        },
        &spire_core::enemies::m2b_host(),
    )
    .expect("apply burst");
    c_iron.state = next_state;
    assert_combat_observation_and_position_parity("ironclad/powers+relics+choices", &c_iron);

    // Also check observe_state directly against Elixir
    let encoded_state: Value =
        serde_json::from_str(&codec::encode_state(&c_iron.state).expect("encode state"))
            .expect("parse state");
    let ex_state = ObsElixirOracle::call(json!({
        "op": "observe_state",
        "state": encoded_state,
    }));
    let rust_state = observe_state(&c_iron.state).expect("observe_state");
    assert_json_eq(
        "observe_state parity",
        &rust_state,
        &ex_state["observation"],
    );

    // 3. Watcher with Scry (Third Eye / Cut Through Fate) + Calm/Wrath stance + Miracles
    let mut c_watcher = build_character_combat(
        Character::Watcher,
        "BGCultist",
        77,
        &["BGThirdEye", "BGCutThroughFate"],
        &[],
        &[],
    );
    let mut p = c_watcher.state.actor("player").unwrap().clone();
    p.miracles = 2;
    c_watcher.state.put_actor("player", p).unwrap();
    assert_combat_observation_and_position_parity("watcher/scry+miracles", &c_watcher);

    // 4. Play a choice card (BGTrue Grit) to test pending_choice + public_choice_loss!
    let mut c_choice = build_character_combat(
        Character::Ironclad,
        "BGCultist",
        101,
        &["BGTrue Grit"],
        &[],
        &[],
    );
    // Put BGTrue Grit into hand explicitly by moving its copy from draw to hand
    let true_grit_copy = c_choice
        .catalog
        .copies
        .iter()
        .find(|(_, k)| k.as_str() == "BGTrue Grit")
        .map(|(c, _)| c.clone())
        .expect("BGTrue Grit copy");
    let mut z = c_choice.state.zones("player").unwrap().clone();
    if let Some(pos) = z.draw.iter().position(|c| c == &true_grit_copy) {
        z.draw.remove(pos);
        z.hand.push(true_grit_copy.clone());
        c_choice.state.put_zones("player", z).unwrap();
    }
    assert_combat_observation_and_position_parity("ironclad/before_true_grit_choice", &c_choice);
    let (after_tg, _) = c_choice
        .clone()
        .step(&CombatAction::Play(
            Action::play_card(&true_grit_copy, None, None).unwrap(),
        ))
        .expect("play True Grit");
    assert!(after_tg.state.pending_choice.is_some());
    assert_combat_observation_and_position_parity("ironclad/during_true_grit_choice", &after_tg);

    // 5. Terminal combat (Won and Lost)
    let mut c_won = c_choice.clone();
    for actor in c_won.state.actors.values_mut() {
        if actor.role == ActorRole::Enemy {
            actor.hp = 0;
        }
    }
    c_won.phase = CombatPhase::Won;
    assert_combat_observation_and_position_parity("terminal/won", &c_won);

    let mut c_lost = c_choice;
    c_lost.state.actors.get_mut("player").unwrap().hp = 0;
    c_lost.phase = CombatPhase::Lost;
    assert_combat_observation_and_position_parity("terminal/lost", &c_lost);
}

#[test]
fn run_observation_parity_across_all_run_phases() {
    let bg = bg_catalog();

    // 1. Neow OpeningStart -> OpeningChoice -> Entry -> Encounter -> Combat
    let run = Run::board_game_seeded(
        bg.clone(),
        Character::Ironclad,
        BoardGameOptions {
            seed: 42,
            ascension: 0,
            ..Default::default()
        },
    )
    .expect("seeded run");
    assert_eq!(run.phase, RunPhase::OpeningStart);
    assert_run_observation_parity("run/opening_start", &run);

    let claim = run
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| matches!(a, RunAction::Item(RunItemAction::ClaimRunReward(0))))
        .expect("claim opening card");
    let run = run.step(&claim).expect("step opening claim");
    assert_eq!(run.phase, RunPhase::OpeningChoice);
    assert_run_observation_parity("run/opening_choice", &run);

    let neow_act = run
        .legal_actions()
        .unwrap()
        .into_iter()
        .find(|a| matches!(a, RunAction::Neow(_)))
        .expect("neow choice");
    let mut run = run.step(&neow_act).expect("step neow");
    assert_run_observation_parity("run/after_neow", &run);

    // Settle any follow-up Neow item choices until Entry
    for _ in 0..5 {
        if run.phase == RunPhase::Entry {
            break;
        }
        let next_act = run.legal_actions().unwrap().into_iter().next().unwrap();
        run = run.step(&next_act).expect("settle neow");
    }
    if run.phase == RunPhase::Entry {
        assert_run_observation_parity("run/entry_map", &run);
        let enter = run
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|a| matches!(a, RunAction::EnterRoom(_)))
            .expect("enter room");
        let run = run.step(&enter).expect("enter first room");
        assert_run_observation_parity("run/encounter_room", &run);
        if run.phase == RunPhase::Encounter {
            let run = run.step(&RunAction::BeginCombat).expect("begin combat");
            assert_eq!(run.phase, RunPhase::Combat);
            assert_run_observation_parity("run/in_combat", &run);
        }
    }

    // 2. Campfire, Shop, Event, and Treasure/Rewards phases on a controlled map
    let items =
        Run::starter_items(&bg, Character::Silent, RunItemsOptions::default()).expect("items");
    let custom_map = RunMap::new(
        vec![
            RunMapRoom {
                key: "camp".to_owned(),
                kind: RoomKind::Campfire,
                row: 0,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "shop".to_owned(),
                kind: RoomKind::Shop,
                row: 1,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "event".to_owned(),
                kind: RoomKind::Event,
                row: 2,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "treasure".to_owned(),
                kind: RoomKind::Treasure,
                row: 3,
                token: false,
                token_back: None,
                burning: false,
            },
            RunMapRoom {
                key: "boss".to_owned(),
                kind: RoomKind::Boss,
                row: 4,
                token: false,
                token_back: None,
                burning: false,
            },
        ],
        vec![
            ("camp".to_owned(), "shop".to_owned()),
            ("shop".to_owned(), "event".to_owned()),
            ("event".to_owned(), "treasure".to_owned()),
            ("treasure".to_owned(), "boss".to_owned()),
        ],
        "camp".to_owned(),
    )
    .expect("custom map");

    let run = Run::new(
        bg.clone(),
        items,
        BTreeMap::from([(ActRegion::Exordium, custom_map)]),
        spire_core::run::RunOptions {
            character: Some(Character::Silent),
            seed: 17,
            act_four_unlocked: true,
            neow: false,
            ..Default::default()
        },
    )
    .expect("custom run");

    // Campfire
    let run = run
        .step(&RunAction::EnterRoom("camp".to_owned()))
        .expect("enter camp");
    assert_run_observation_parity("run/campfire", &run);
    let run = run.step(&RunAction::Recall).expect("recall");
    assert_run_observation_parity("run/travel_after_recall", &run);

    // Shop
    let run = run
        .step(&RunAction::EnterRoom("shop".to_owned()))
        .expect("enter shop");
    assert_run_observation_parity("run/shop", &run);
    let run = run
        .step(&RunAction::Shop(
            spire_core::merchant::ShopAction::CloseShop,
        ))
        .expect("close shop");

    // Event
    let run = run
        .step(&RunAction::EnterRoom("event".to_owned()))
        .expect("enter event");
    assert_run_observation_parity("run/event", &run);
    // Complete event by picking first legal action until Travel
    let mut run = run;
    for _ in 0..8 {
        if run.phase == RunPhase::Travel {
            break;
        }
        if let Some(act) = run.legal_actions().unwrap().into_iter().next() {
            if matches!(act, RunAction::BeginCombat) {
                break;
            }
            run = run.step(&act).expect("step event");
            assert_run_observation_parity("run/event_step", &run);
        } else {
            break;
        }
    }

    // Treasure / Rewards
    if run.phase == RunPhase::Travel {
        let run = run
            .step(&RunAction::EnterRoom("treasure".to_owned()))
            .expect("enter treasure");
        assert_run_observation_parity("run/treasure_rewards", &run);
        if let Some(reveal) = run
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|a| matches!(a, RunAction::Reward(_)))
        {
            let run = run.step(&reveal).expect("reveal treasure reward");
            assert_run_observation_parity("run/treasure_revealed", &run);
        }
    }

    // Keep unused imports quiet
    let _ = Rule::empty_sequence();
    let _ = observe_combat;
    let _ = observe_run;
}
