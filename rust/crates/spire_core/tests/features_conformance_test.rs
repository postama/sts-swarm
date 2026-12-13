use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::{json, Value};

use spire_core::catalog::{BoardGameCatalog, Catalog};
use spire_core::codec;
use spire_core::combat::CombatOptions;
use spire_core::experience::{encode_frame, TokenDictionary};
use spire_core::features::{prepare_position_frame, prepare_tactical_frame};
use spire_core::merchant::ShopAction;
use spire_core::model_observation::StaticObservationCache;
use spire_core::position;
use spire_core::powers::PowerChangeOps;
use spire_core::run::{BoardGameOptions, Run, RunAction, RunOptions, RunPhase};
use spire_core::run_decks::Character;
use spire_core::run_items::{RunItemAction, RunItemsOptions};
use spire_core::run_map::{ActRegion, RoomKind, RunMap, RunMapRoom};
use spire_core::state::{State, Zones};
use spire_core::tensor::{
    pack_sti2, strategic_vocab, tactical_vocab, unpack_sti2, PreparedFrame, Sti2Batch,
};
use spire_core::types::{
    Actor, ActorRole, Combat, CombatAction, CombatPhase, OrbBoard, OrbType, PotionInventory, Stance,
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

fn board_game_catalog() -> Arc<BoardGameCatalog> {
    static CATALOG: OnceLock<Arc<BoardGameCatalog>> = OnceLock::new();
    Arc::clone(CATALOG.get_or_init(|| {
        let path = repo_root()
            .join("rust")
            .join("data")
            .join("board_game_catalog.json");
        let raw = std::fs::read_to_string(&path).expect("read board_game_catalog.json");
        let cat =
            Arc::new(BoardGameCatalog::from_json(&raw).expect("parse board_game_catalog.json"));
        let _ = StaticObservationCache::init_global(&cat);
        cat
    }))
}

// ---------------------------------------------------------------------------
// Persistent Elixir Oracle (runs inside `swarm/` with `:spire` + `SpireTactical.*` + `SpireSwarm.Tensor`)
// ---------------------------------------------------------------------------

const ELIXIR_FEATURES_ORACLE: &str = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

Code.require_file("../ml/portable/spire_tactical/features.ex")
Code.require_file("../ml/portable/spire_tactical/run_features.ex")
Code.require_file("../ml/portable/tactical/position.ex")
Code.require_file("../swarm/lib/spire_swarm/tensor.ex")

alias Spire.{Codec, Consequence, ModelObservation}
alias SpireML.Tactical.Position
alias SpireTactical.{Features, RunFeatures}
alias SpireSwarm.Tensor

defmodule FeaturesOracle do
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
        IO.puts(JSON.encode!(resp))
      end
    end)
  end

  defp handle(%{"op" => "tactical_pack", "combat" => doc, "schema" => schema_doc}) do
    combat = Codec.decode_combat(JSON.encode!(doc))
    frame = Position.frame(combat)
    prepared = Features.prepare_tactical_frame(frame.observation, frame.actions, frame.previews)
    schema = Tensor.schema!(schema_doc)
    bytes = Tensor.pack([prepared], schema)
    %{
      sti2_hex: Base.encode16(bytes, case: :lower),
      entity_count: length(prepared.entities),
      action_count: length(prepared.actions),
      actors: prepared.actors,
      entity_tokens: Enum.map(prepared.entities, &encode_tokens(&1.tokens)),
      action_tokens: Enum.map(prepared.actions, &encode_tokens(&1.tokens))
    }
  end

  defp handle(%{"op" => "run_pack", "run" => doc, "schema" => schema_doc}) do
    run = Codec.decode_run(JSON.encode!(doc))
    obs = ModelObservation.observe(run)
    refs = obs.legal_actions.items |> Enum.sort()
    previews = Enum.map(refs, fn ref -> Consequence.preview(run, ModelObservation.engine_action(run, ref)) end)
    prepared = RunFeatures.prepare_run_frame(obs, refs, previews)
    schema = Tensor.schema!(schema_doc)
    bytes = Tensor.pack([prepared], schema)
    %{
      sti2_hex: Base.encode16(bytes, case: :lower),
      entity_count: length(prepared.entities),
      action_count: length(prepared.actions),
      actors: prepared.actors,
      entity_tokens: Enum.map(prepared.entities, &encode_tokens(&1.tokens)),
      action_tokens: Enum.map(prepared.actions, &encode_tokens(&1.tokens))
    }
  end

  defp encode_tokens(tokens) do
    Enum.map(tokens, fn {field, tag, scope, numbers} ->
      [
        Features.category_key(field),
        Features.category_key(tag),
        Features.category_key(scope),
        numbers
      ]
    end)
  end
end

FeaturesOracle.main()
"#;

struct ElixirOracle {
    _child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
}

impl ElixirOracle {
    fn spawn() -> Self {
        let sim_dir = repo_root().join("sim");
        let mut child = Command::new("mix")
            .args(["run", "--no-start", "-e", ELIXIR_FEATURES_ORACLE])
            .current_dir(&sim_dir)
            .env("MIX_OS_CONCURRENCY_LOCK", "0")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::inherit())
            .spawn()
            .expect("failed to spawn mix run for features oracle");
        let stdin = child.stdin.take().expect("stdin");
        let stdout = BufReader::new(child.stdout.take().expect("stdout"));
        Self {
            _child: child,
            stdin,
            stdout,
        }
    }

    fn call(&mut self, req: &Value) -> Value {
        let line = serde_json::to_string(req).expect("serialize request");
        writeln!(self.stdin, "{line}").expect("write to oracle");
        self.stdin.flush().expect("flush oracle");

        loop {
            let mut resp_line = String::new();
            let n = self
                .stdout
                .read_line(&mut resp_line)
                .expect("read from oracle");
            assert!(n > 0, "elixir oracle exited unexpectedly");
            let trimmed = resp_line.trim();
            if !trimmed.starts_with('{') {
                continue;
            }
            let parsed: Value = serde_json::from_str(trimmed).unwrap_or_else(|e| {
                panic!("failed to parse oracle JSON: {e}\nline: {trimmed}");
            });
            assert!(
                parsed.get("ok").and_then(Value::as_bool) == Some(true),
                "oracle error: {parsed}"
            );
            return parsed["result"].clone();
        }
    }
}

fn oracle() -> &'static Mutex<ElixirOracle> {
    static ORACLE: OnceLock<Mutex<ElixirOracle>> = OnceLock::new();
    ORACLE.get_or_init(|| Mutex::new(ElixirOracle::spawn()))
}

fn load_js_schema(which: &str) -> Value {
    let web_dir = repo_root().join("swarm").join("web");
    let export_name = format!("{which}Schema");
    let script = format!(
        "import {{ {export_name} }} from './{which}_schema.mjs'; console.log(JSON.stringify({export_name}));"
    );
    let out = Command::new("node")
        .args(["--input-type=module", "-e", &script])
        .current_dir(&web_dir)
        .output()
        .expect("node failed to load JS schema");
    assert!(
        out.status.success(),
        "node schema load failed: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    serde_json::from_slice(&out.stdout).expect("parse JS schema JSON")
}

fn tactical_schema_json() -> &'static Value {
    static SCHEMA: OnceLock<Value> = OnceLock::new();
    SCHEMA.get_or_init(|| load_js_schema("tactical"))
}

fn strategic_schema_json() -> &'static Value {
    static SCHEMA: OnceLock<Value> = OnceLock::new();
    SCHEMA.get_or_init(|| load_js_schema("strategic"))
}

fn decode_hex(hex: &str) -> Vec<u8> {
    assert_eq!(hex.len() % 2, 0);
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).expect("valid hex"))
        .collect()
}

fn assert_sti2_parity(
    label: &str,
    rust_bytes: &[u8],
    elixir_bytes: &[u8],
    rust_frame: &PreparedFrame,
    oracle_res: &Value,
) {
    if rust_bytes == elixir_bytes {
        return;
    }
    let rb = unpack_sti2(rust_bytes).expect("unpack rust sti2");
    let eb = unpack_sti2(elixir_bytes).expect("unpack elixir sti2");

    if compare_batches_eps(&rb, &eb, 1e-6) {
        return;
    }

    let mut diffs = Vec::new();
    if (rb.batch, rb.entities, rb.actions, rb.actors)
        != (eb.batch, eb.entities, eb.actions, eb.actors)
    {
        diffs.push(format!(
            "dims: rust=({},{},{},{}) vs elixir=({},{},{},{})",
            rb.batch,
            rb.entities,
            rb.actions,
            rb.actors,
            eb.batch,
            eb.entities,
            eb.actions,
            eb.actors
        ));
    }
    if rb.actor_entity_idx != eb.actor_entity_idx {
        diffs.push(format!(
            "actor_entity_idx: rust={:?} vs elixir={:?}",
            rb.actor_entity_idx, eb.actor_entity_idx
        ));
    }
    if rb.entity_fields != eb.entity_fields {
        for e in 0..rb.entities.min(eb.entities) {
            let rf = &rb.entity_fields[e * 28..(e + 1) * 28];
            let ef = &eb.entity_fields[e * 28..(e + 1) * 28];
            if rf != ef {
                diffs.push(format!("entity_fields[{e}]: rust={rf:?} vs elixir={ef:?}"));
                break;
            }
        }
    }
    if rb.action_scalars != eb.action_scalars {
        for a in 0..rb.actions.min(eb.actions) {
            let rs = &rb.action_scalars[a * 24..(a + 1) * 24];
            let es = &eb.action_scalars[a * 24..(a + 1) * 24];
            if rs != es {
                diffs.push(format!("action_scalars[{a}]: rust={rs:?} vs elixir={es:?}"));
                break;
            }
        }
    }
    if rb.actor_deltas != eb.actor_deltas {
        diffs.push(format!(
            "actor_deltas mismatch (first diff at {:?})",
            rb.actor_deltas
                .iter()
                .zip(eb.actor_deltas.iter())
                .enumerate()
                .find(|(_, (x, y))| (*x - *y).abs() > 1e-6)
        ));
    }
    if rb.actor_affected != eb.actor_affected {
        diffs.push(format!(
            "actor_affected: rust={:?} vs elixir={:?}",
            rb.actor_affected, eb.actor_affected
        ));
    }
    if rb.joins != eb.joins {
        diffs.push(format!(
            "joins: rust len={} vs elixir len={}\n  rust={:?}\n  elixir={:?}",
            rb.joins.len(),
            eb.joins.len(),
            &rb.joins[..rb.joins.len().min(10)],
            &eb.joins[..eb.joins.len().min(10)]
        ));
    }
    if rb.entity_owners != eb.entity_owners {
        diffs.push(format!(
            "entity_owners: rust={:?} vs elixir={:?}",
            rb.entity_owners, eb.entity_owners
        ));
    }
    if rb.action_owners != eb.action_owners {
        diffs.push(format!(
            "action_owners: rust={:?} vs elixir={:?}",
            rb.action_owners, eb.action_owners
        ));
    }
    if rb.tokens != eb.tokens
        || rb.token_numbers != eb.token_numbers
        || rb.token_owners != eb.token_owners
    {
        diffs.push(format!(
            "tokens: rust_count={} vs elixir_count={}",
            rb.token_owners.len(),
            eb.token_owners.len()
        ));
        if let Some(el_ent_toks) = oracle_res.get("entity_tokens").and_then(Value::as_array) {
            for (i, (re, ee)) in rust_frame
                .entities
                .iter()
                .zip(el_ent_toks.iter())
                .enumerate()
            {
                let r_enc = spire_core::experience::encode_tokens(&re.tokens);
                if &r_enc != ee {
                    diffs.push(format!(
                        "entity[{i}] token mismatch (rust len={} vs elixir len={}):\n  first diff: {:?}",
                        re.tokens.len(),
                        ee.as_array().map_or(0, Vec::len),
                        r_enc
                            .as_array()
                            .unwrap()
                            .iter()
                            .zip(ee.as_array().unwrap().iter())
                            .enumerate()
                            .find(|(_, (a, b))| a != b)
                    ));
                    break;
                }
            }
        }
        if let Some(el_act_toks) = oracle_res.get("action_tokens").and_then(Value::as_array) {
            for (i, (ra, ea)) in rust_frame
                .actions
                .iter()
                .zip(el_act_toks.iter())
                .enumerate()
            {
                let r_enc = spire_core::experience::encode_tokens(&ra.tokens);
                if &r_enc != ea {
                    diffs.push(format!(
                        "action[{i}] token mismatch (rust len={} vs elixir len={}):\n  first diff: {:?}",
                        ra.tokens.len(),
                        ea.as_array().map_or(0, Vec::len),
                        r_enc
                            .as_array()
                            .unwrap()
                            .iter()
                            .zip(ea.as_array().unwrap().iter())
                            .enumerate()
                            .find(|(_, (a, b))| a != b)
                    ));
                    break;
                }
            }
        }
    }

    panic!("[{label}] STI2 mismatch:\n{}", diffs.join("\n"));
}

fn compare_batches_eps(a: &Sti2Batch, b: &Sti2Batch, eps: f32) -> bool {
    let fvec = |x: &[f32], y: &[f32]| {
        x.len() == y.len() && x.iter().zip(y.iter()).all(|(u, v)| (u - v).abs() <= eps)
    };
    a.batch == b.batch
        && a.entities == b.entities
        && a.actions == b.actions
        && a.actors == b.actors
        && a.tokens == b.tokens
        && a.token_owners == b.token_owners
        && fvec(&a.token_numbers, &b.token_numbers)
        && a.entity_owners == b.entity_owners
        && fvec(&a.entity_fields, &b.entity_fields)
        && fvec(&a.entity_mask, &b.entity_mask)
        && a.actor_entity_idx == b.actor_entity_idx
        && fvec(&a.actor_mask, &b.actor_mask)
        && a.action_owners == b.action_owners
        && fvec(&a.action_scalars, &b.action_scalars)
        && fvec(&a.actor_deltas, &b.actor_deltas)
        && fvec(&a.actor_affected, &b.actor_affected)
        && fvec(&a.legal_mask, &b.legal_mask)
        && a.joins.len() == b.joins.len()
        && a.joins.iter().zip(b.joins.iter()).all(|(ja, jb)| {
            ja.row == jb.row
                && ja.slot == jb.slot
                && ja.channel == jb.channel
                && (ja.weight - jb.weight).abs() <= eps
        })
}

fn verify_combat_parity(label: &str, combat: &Combat) -> PreparedFrame {
    let pos_frame = position::frame(combat).expect("rust position::frame");
    let rust_prepared = prepare_position_frame(&pos_frame).expect("rust prepare_position_frame");
    let empty_cache = spire_core::model_observation::StaticObservationCache::new();
    let cache =
        spire_core::model_observation::StaticObservationCache::global().unwrap_or(&empty_cache);
    let direct_pos =
        position::previews_with_cache(combat, cache, spire_core::position::FrameOptions::default())
            .expect("rust position::previews_with_cache");
    assert_eq!(
        direct_pos.actions, pos_frame.actions,
        "[{label}] direct actions mismatch"
    );
    assert_eq!(
        direct_pos.previews, pos_frame.previews,
        "[{label}] direct previews mismatch"
    );
    let direct_prepared = spire_core::features::prepare_combat_frame_direct(
        combat,
        &direct_pos.actions,
        &direct_pos.previews,
        cache,
    )
    .expect("rust prepare_combat_frame_direct");
    assert_eq!(
        direct_prepared, rust_prepared,
        "[{label}] prepare_combat_frame_direct mismatch vs prepare_position_frame"
    );
    let rust_sti2 = pack_sti2(&[rust_prepared.clone()], tactical_vocab()).expect("rust pack_sti2");

    let combat_doc: Value =
        serde_json::from_str(&codec::encode_combat(combat).expect("encode_combat")).unwrap();
    let res = oracle()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .call(&json!({
            "op": "tactical_pack",
            "combat": combat_doc,
            "schema": tactical_schema_json(),
        }));
    let elixir_sti2 = decode_hex(res["sti2_hex"].as_str().expect("sti2_hex"));
    assert_sti2_parity(label, &rust_sti2, &elixir_sti2, &rust_prepared, &res);
    rust_prepared
}

fn verify_run_parity(label: &str, run: &Run) -> PreparedFrame {
    let rust_prepared = spire_core::run_features::prepare_run_frame_from_run(run)
        .expect("prepare_run_frame_from_run");
    let rust_sti2 = pack_sti2(&[rust_prepared.clone()], strategic_vocab()).expect("rust pack_sti2");

    let run_doc: Value =
        serde_json::from_str(&codec::encode_run(run).expect("encode_run")).unwrap();
    let res = oracle()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .call(&json!({
            "op": "run_pack",
            "run": run_doc,
            "schema": strategic_schema_json(),
        }));
    let elixir_sti2 = decode_hex(res["sti2_hex"].as_str().expect("sti2_hex"));
    assert_sti2_parity(label, &rust_sti2, &elixir_sti2, &rust_prepared, &res);
    rust_prepared
}

// ---------------------------------------------------------------------------
// Helper to build rich combats from BoardGameCatalog
// ---------------------------------------------------------------------------

fn make_character_combat(character: Character, seed: i64) -> Combat {
    let cat = board_game_catalog();
    let mut run = Run::board_game_seeded(
        Arc::clone(&cat),
        character,
        BoardGameOptions {
            seed,
            ascension: 0,
            ..Default::default()
        },
    )
    .expect("board_game_seeded");

    // Step through OpeningStart -> OpeningChoice -> Entry -> Encounter -> Combat
    for _ in 0..10 {
        if run.phase == RunPhase::Combat {
            break;
        }
        let actions = run.legal_actions().expect("legal_actions");
        let chosen = actions
            .iter()
            .find(|a| matches!(a, RunAction::BeginCombat))
            .or_else(|| {
                actions
                    .iter()
                    .find(|a| matches!(a, RunAction::EnterRoom(_)))
            })
            .or_else(|| actions.iter().find(|a| matches!(a, RunAction::Neow(_))))
            .or_else(|| {
                actions
                    .iter()
                    .find(|a| matches!(a, RunAction::Item(RunItemAction::ClaimRunReward(0))))
            })
            .unwrap_or(&actions[0])
            .clone();
        run = run.step(&chosen).expect("step run to combat");
    }
    assert_eq!(run.phase, RunPhase::Combat, "expected Combat phase");
    run.combat.expect("active combat")
}

#[test]
fn tactical_features_all_four_characters_parity() {
    for (name, ch, seed) in [
        ("ironclad", Character::Ironclad, 101),
        ("silent", Character::Silent, 202),
        ("defect", Character::Defect, 303),
        ("watcher", Character::Watcher, 404),
    ] {
        let mut combat = make_character_combat(ch, seed);
        verify_combat_parity(&format!("{name}_turn1"), &combat);

        let pairs = spire_core::model_observation::combat_action_pairs(&combat).unwrap();
        if let Some((_, first_play)) = pairs
            .iter()
            .find(|(_, a)| matches!(a, CombatAction::Play(_)))
        {
            let (next, _) = combat.clone().step(first_play).unwrap();
            combat = next;
            if combat.phase == CombatPhase::Play {
                verify_combat_parity(&format!("{name}_after_play"), &combat);
            }
        }
    }
}

#[test]
fn tactical_features_potions_orbs_stances_powers_and_supply_parity() {
    let cat = board_game_catalog();
    let mut combat = make_character_combat(Character::Defect, 505);

    // Add potions & potion offers
    let mut pot_iter = cat.potions.values();
    let pot1 = pot_iter.next().unwrap().clone();
    let pot2 = pot_iter.next().unwrap().clone();
    let inv = PotionInventory::new(vec![pot1.clone(), pot2], 3).unwrap();
    combat.state.potions.insert(combat.player.clone(), inv);
    combat
        .state
        .potion_offers
        .insert(combat.player.clone(), vec![pot1]);

    // Channel orbs + set stance + add statuses + add shivs + poison
    if let Some(p) = combat.state.actors.get_mut(&combat.player) {
        p.orb_board = Some(OrbBoard::Defect);
        p.orb_slots = 3;
        p.orbs = vec![OrbType::Dark, OrbType::Frost, OrbType::Lightning];
        p.miracles = 2;
        p.strength = 2;
        p.weak = 1;
        p.vulnerable = 1;
    }
    combat
        .state
        .stances
        .insert(combat.player.clone(), Stance::Wrath);
    combat.state.shivs.insert(combat.player.clone(), 2);

    let host = spire_core::enemies::m2b_host();
    if let Some(enemy_id) = combat.enemy_order.first().cloned() {
        let poison_eff = spire_core::ast::Effect {
            op: "apply_poison".to_owned(),
            target: spire_core::ast::EffectTarget::Target(spire_core::ast::Target::Id(enemy_id)),
            amount: spire_core::ast::Quantity::literal("count", 3),
            source: None,
        };
        let (next_state, _) =
            spire_core::subsystems::PoisonOps::apply(combat.state.clone(), &poison_eff, &host)
                .expect("apply poison");
        combat.state = next_state;
    }

    // Add a player power
    if let Some(power) = cat.powers.values().next() {
        let (next_state, _) = PowerChangeOps::resolve(
            combat.state.clone(),
            &spire_core::ast::PowerChange {
                op: "apply_power".to_owned(),
                owner: spire_core::ast::Target::Id(combat.player.clone()),
                power: Box::new(power.clone()),
                amount: spire_core::ast::Quantity::literal("count", 1),
            },
            &host,
        )
        .expect("apply power");
        combat.state = next_state;
    }

    // Add 3 identical BGBurn cards in supply to exercise collapse_entities
    if let Some(burn) = cat.cards.get("BGBurn") {
        let mut new_catalog = combat.catalog.clone();
        new_catalog
            .definitions
            .insert(burn.key.clone(), burn.clone());
        for i in 1..=3 {
            let copy_id = format!("supply_burn_{i}");
            new_catalog.copies.insert(copy_id.clone(), burn.key.clone());
            if let Some(z) = combat.state.zones.get_mut(&combat.player) {
                z.supply.push(copy_id);
            }
        }
        combat.catalog = new_catalog;
    }

    verify_combat_parity("defect_rich_potions_orbs_supply", &combat);
}

#[test]
fn tactical_features_pending_choice_parity() {
    let cat = board_game_catalog();
    let strike = cat.cards.get("BGStrike_G").unwrap().clone();
    let survivor = cat.cards.get("BGSurvivor").unwrap().clone();
    let defend = cat.cards.get("BGDefend_G").unwrap().clone();
    let louse = cat.monsters.values().next().unwrap().clone();

    let mut actors = BTreeMap::new();
    let mut player = Actor::new(ActorRole::Player, 10, 10).unwrap();
    player.energy = 3;
    actors.insert("player".to_owned(), player);
    let enemy = Actor::new(ActorRole::Enemy, louse.hp, louse.hp).unwrap();
    actors.insert("e1".to_owned(), enemy);

    let mut state = State::new(actors, 77).expect("state new");
    let mut zones = Zones::default();
    zones.draw = vec![
        "c1".to_owned(),
        "c2".to_owned(),
        "c3".to_owned(),
        "c4".to_owned(),
    ];
    state.zones.insert("player".to_owned(), zones);
    state.potions.insert(
        "player".to_owned(),
        PotionInventory::new(vec![], 3).unwrap(),
    );

    let mut copies = BTreeMap::new();
    copies.insert("c1".to_owned(), survivor.key.clone());
    copies.insert("c2".to_owned(), strike.key.clone());
    copies.insert("c3".to_owned(), defend.key.clone());
    copies.insert("c4".to_owned(), strike.key.clone());
    let catalog = Catalog::new(
        vec![survivor.clone(), strike.clone(), defend.clone()],
        copies,
    )
    .expect("catalog new");

    let mut enemy_rules = BTreeMap::new();
    enemy_rules.insert("e1".to_owned(), louse.pattern.clone());
    let (combat, _) = Combat::new(
        state,
        catalog,
        "player".to_owned(),
        vec!["e1".to_owned()],
        enemy_rules,
        CombatOptions::default(),
    )
    .expect("combat new")
    .start()
    .expect("combat start");

    verify_combat_parity("before_survivor", &combat);

    let pairs = spire_core::model_observation::combat_action_pairs(&combat).unwrap();
    if let Some((_, play_surv)) = pairs
        .iter()
        .find(|(_, a)| matches!(a, CombatAction::Play(p) if p.copy == "c1"))
    {
        let (next, _) = combat.clone().step(play_surv).unwrap();
        verify_combat_parity("pending_choose_cards", &next);
    }
}

#[test]
fn strategic_run_features_all_phases_parity() {
    let bg = board_game_catalog();

    // 1. OpeningStart & OpeningChoice (Neow) & Entry (Map) across characters
    for (name, ch, seed) in [
        ("ironclad", Character::Ironclad, 11),
        ("silent", Character::Silent, 22),
        ("defect", Character::Defect, 33),
        ("watcher", Character::Watcher, 44),
    ] {
        let run = Run::board_game_seeded(
            Arc::clone(&bg),
            ch,
            BoardGameOptions {
                seed,
                ascension: 0,
                ..Default::default()
            },
        )
        .expect("board_game_seeded");
        verify_run_parity(&format!("opening_start_{name}"), &run);

        let claim = run
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|a| matches!(a, RunAction::Item(RunItemAction::ClaimRunReward(0))))
            .expect("claim opening card");
        let run = run.step(&claim).expect("step opening claim");
        verify_run_parity(&format!("opening_choice_{name}"), &run);

        if ch == Character::Ironclad {
            let neow_act = run
                .legal_actions()
                .unwrap()
                .into_iter()
                .find(|a| matches!(a, RunAction::Neow(_)))
                .expect("neow choice");
            let mut run = run.step(&neow_act).expect("step neow");
            for _ in 0..5 {
                if run.phase == RunPhase::Entry {
                    break;
                }
                let next_act = run.legal_actions().unwrap().into_iter().next().unwrap();
                run = run.step(&next_act).expect("settle neow");
            }
            if run.phase == RunPhase::Entry {
                verify_run_parity("entry_map_ironclad", &run);
            }
        }
    }

    // 2. Campfire, Shop, Event, and Treasure / Reward phases on a controlled map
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
        Arc::clone(&bg),
        items,
        BTreeMap::from([(ActRegion::Exordium, custom_map)]),
        RunOptions {
            character: Some(Character::Silent),
            seed: 17,
            act_four_unlocked: true,
            neow: false,
            ..Default::default()
        },
    )
    .expect("custom run");

    verify_run_parity("custom_entry", &run);

    // Campfire
    let run = run
        .step(&RunAction::EnterRoom("camp".to_owned()))
        .expect("enter camp");
    verify_run_parity("campfire", &run);
    let run = run.step(&RunAction::Recall).expect("recall");
    verify_run_parity("travel_after_recall", &run);

    // Shop
    let run = run
        .step(&RunAction::EnterRoom("shop".to_owned()))
        .expect("enter shop");
    verify_run_parity("shop", &run);
    let run = run
        .step(&RunAction::Shop(ShopAction::CloseShop))
        .expect("close shop");

    // Event
    let mut run = run
        .step(&RunAction::EnterRoom("event".to_owned()))
        .expect("enter event");
    verify_run_parity("event", &run);
    for _ in 0..8 {
        if run.phase == RunPhase::Travel {
            break;
        }
        if let Some(act) = run.legal_actions().unwrap().into_iter().next() {
            if matches!(act, RunAction::BeginCombat) {
                break;
            }
            run = run.step(&act).expect("step event");
            if run.phase != RunPhase::Combat {
                verify_run_parity("event_step", &run);
            }
        } else {
            break;
        }
    }

    // Treasure / Rewards
    if run.phase == RunPhase::Travel {
        let run = run
            .step(&RunAction::EnterRoom("treasure".to_owned()))
            .expect("enter treasure");
        verify_run_parity("treasure_rewards", &run);
        if let Some(reveal) = run
            .legal_actions()
            .unwrap()
            .into_iter()
            .find(|a| matches!(a, RunAction::Reward(_)))
        {
            let run = run.step(&reveal).expect("reveal treasure reward");
            verify_run_parity("treasure_revealed", &run);
        }
    }
}

#[test]
fn experience_compact_json_and_dictionary_node_parity() {
    let c1 = make_character_combat(Character::Ironclad, 808);
    let f1 = prepare_position_frame(&position::frame(&c1).unwrap()).unwrap();
    let pairs = spire_core::model_observation::combat_action_pairs(&c1).unwrap();
    let (_, act) = pairs
        .iter()
        .find(|(_, a)| matches!(a, CombatAction::Play(_)))
        .unwrap();
    let (c2, _) = c1.clone().step(act).unwrap();
    let f2 = prepare_position_frame(&position::frame(&c2).unwrap()).unwrap();

    let mut dict = TokenDictionary::new();
    assert_eq!(dict.len(), 1);
    assert_eq!(dict.entries()[0], json!([]));

    let shared1 = dict.encode_shared_frame(&f1);
    let added1 = dict.take_added();
    assert!(!added1.is_empty());
    assert_eq!(added1[0], json!([]));

    let before_f2 = dict.len();
    let shared2 = dict.encode_shared_frame(&f2);
    let added2 = dict.take_added();
    assert!(dict.len() < before_f2 + f2.entities.len() + f2.actions.len());
    assert_eq!(added2.len(), dict.len() - before_f2);

    let inline1 = encode_frame(&f1);
    let sti2_1 = pack_sti2(&[f1], tactical_vocab()).unwrap();
    let sti2_2 = pack_sti2(&[f2], tactical_vocab()).unwrap();

    let bg = board_game_catalog();
    let run = Run::board_game_seeded(
        Arc::clone(&bg),
        Character::Watcher,
        BoardGameOptions {
            seed: 909,
            ascension: 0,
            ..Default::default()
        },
    )
    .unwrap();
    let rf = spire_core::run_features::prepare_run_frame_from_run(&run).unwrap();
    let mut sdict = TokenDictionary::new();
    let r_shared = sdict.encode_shared_frame(&rf);
    let r_sti2 = pack_sti2(&[rf], strategic_vocab()).unwrap();

    let payload = json!({
        "tactical": {
            "dictionary": dict.to_json(),
            "shared1": shared1,
            "inline1": inline1,
            "sti2_1": hex_encode(&sti2_1),
            "shared2": shared2,
            "sti2_2": hex_encode(&sti2_2),
        },
        "strategic": {
            "dictionary": sdict.to_json(),
            "shared": r_shared,
            "sti2": hex_encode(&r_sti2),
        }
    });

    let node_script = r#"
import fs from "node:fs";
import { frameInputs } from "./experience_inputs.mjs";
import { prepareInputs } from "./tactical_trainer.mjs";
import { tacticalSchema } from "./tactical_schema.mjs";
import { strategicSchema } from "./strategic_schema.mjs";

const data = JSON.parse(fs.readFileSync(0, "utf8"));

function hexToBase64(hex) {
  return Buffer.from(hex, "hex").toString("base64");
}

function assertEqArrays(name, a, b, eps = 1e-6) {
  if (a.length !== b.length) {
    throw new Error(`${name} length mismatch: ${a.length} vs ${b.length}`);
  }
  for (let i = 0; i < a.length; i++) {
    if (Math.abs(a[i] - b[i]) > eps) {
      throw new Error(`${name}[${i}] mismatch: ${a[i]} vs ${b[i]}`);
    }
  }
}

function assertInputsMatch(label, fromFrame, fromBin) {
  for (const k of ["batch", "entities", "actions", "actors"]) {
    if (fromFrame[k] !== fromBin[k]) {
      throw new Error(`${label}.${k}: ${fromFrame[k]} vs ${fromBin[k]}`);
    }
  }
  for (const k of [
    "tokens", "token_owners", "token_numbers",
    "entity_owners", "entity_fields", "entity_mask",
    "actor_entity_idx", "actor_mask",
    "action_owners", "action_scalars",
    "actor_deltas", "actor_affected", "legal_mask"
  ]) {
    assertEqArrays(`${label}.${k}`, fromFrame[k], fromBin[k]);
  }
}

const t1Shared = frameInputs(data.tactical.shared1, tacticalSchema, data.tactical.dictionary);
const t1Inline = frameInputs(data.tactical.inline1, tacticalSchema);
const t1Bin = prepareInputs(hexToBase64(data.tactical.sti2_1), tacticalSchema, true);
assertInputsMatch("tactical1_shared", t1Shared, t1Bin);
assertInputsMatch("tactical1_inline", t1Inline, t1Bin);

const t2Shared = frameInputs(data.tactical.shared2, tacticalSchema, data.tactical.dictionary);
const t2Bin = prepareInputs(hexToBase64(data.tactical.sti2_2), tacticalSchema, true);
assertInputsMatch("tactical2_shared", t2Shared, t2Bin);

const sShared = frameInputs(data.strategic.shared, strategicSchema, data.strategic.dictionary);
const sBin = prepareInputs(hexToBase64(data.strategic.sti2), strategicSchema, true);
assertInputsMatch("strategic_shared", sShared, sBin);

console.log("OK");
"#;

    let web_dir = repo_root().join("swarm").join("web");
    let mut child = Command::new("node")
        .args(["--input-type=module", "-e", node_script])
        .current_dir(&web_dir)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn node for experience_inputs verification");
    child
        .stdin
        .take()
        .unwrap()
        .write_all(serde_json::to_string(&payload).unwrap().as_bytes())
        .unwrap();
    let out = child.wait_with_output().unwrap();
    assert!(
        out.status.success(),
        "node verification failed:\nstdout: {}\nstderr: {}",
        String::from_utf8_lossy(&out.stdout),
        String::from_utf8_lossy(&out.stderr)
    );
    assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), "OK");
}

fn hex_encode(bytes: &[u8]) -> String {
    let mut s = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

#[test]
fn prepare_tactical_frame_validation_errors() {
    let combat = make_character_combat(Character::Ironclad, 123);
    let pf = position::frame(&combat).unwrap();
    let err = prepare_tactical_frame(&pf.observation, &pf.actions, &[]).unwrap_err();
    assert!(err.contains("preview"), "unexpected err: {err}");
}

#[test]
fn direct_frame_merges_mechanically_equivalent_relics() {
    let cat = board_game_catalog();
    let cache = StaticObservationCache::get_or_init_global(&cat).expect("cache");
    let mut run = Run::board_game_seeded(
        Arc::clone(&cat),
        Character::Silent,
        BoardGameOptions {
            seed: 42,
            ascension: 0,
            ..Default::default()
        },
    )
    .expect("board_game_seeded");

    // Silent starts with Ring of the Snake (draw 2 at start of combat).
    // Add Bag of Preparation, which has identical normalized combat mechanics.
    let bag = cat
        .relics
        .get("BGBag of Preparation")
        .expect("BGBag of Preparation relic")
        .clone();

    for _ in 0..10 {
        if run.phase == RunPhase::Combat {
            break;
        }
        let actions = run.legal_actions().expect("legal_actions");
        let chosen = actions
            .iter()
            .find(|a| matches!(a, RunAction::EnterRoom { .. }))
            .unwrap_or(&actions[0])
            .clone();
        run = run.step(&chosen).expect("step");
    }
    let mut combat = run.combat.expect("combat");
    let player = combat.player.clone();
    combat.state = spire_core::powers::RelicOps::install(
        combat.state,
        &player,
        &bag,
        &spire_core::eval::NoopEvalHost,
    )
    .expect("install BGBag of Preparation");
    let player_powers = combat
        .state
        .powers
        .get(&combat.player)
        .expect("player powers");
    let relic_power_count = player_powers
        .keys()
        .filter(|k| k.starts_with("@relic/"))
        .count();
    assert!(
        relic_power_count >= 3,
        "expected Ring of the Snake, The Die Relic, and Bag of Preparation in combat, got {:?}",
        player_powers.keys().collect::<Vec<_>>()
    );
    let pos_frame = position::frame_with_cache(&combat, cache, position::FrameOptions::default())
        .expect("frame_with_cache");
    let canonical = spire_core::features::prepare_position_frame(&pos_frame).expect("canonical");
    let direct = spire_core::features::prepare_combat_frame_direct(
        &combat,
        &pos_frame.actions,
        &pos_frame.previews,
        cache,
    )
    .expect("direct");

    assert_eq!(
        direct, canonical,
        "Silent with Ring of the Snake + Bag of Preparation must match canonical frame"
    );
    // ROLES = ["context", "player", "enemy", "card", "relic", "power"] => index 4 is relic.
    let relic_entities: Vec<_> = direct
        .entities
        .iter()
        .filter(|e| (e.fields[4] - 1.0).abs() < 1e-6)
        .collect();
    assert_eq!(
        relic_entities.len(),
        relic_power_count - 1,
        "Ring of the Snake and Bag of Preparation must collapse into one relic entity"
    );
}
