use std::collections::BTreeSet;
use std::io::{BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};
use std::sync::{Arc, Mutex, OnceLock};

use serde_json::{json, Value};

use spire_core::analytics::{AnalyticsMix, RunAnalytics};
use spire_core::ast::{CardFilter, ChooseCards, Condition, Program, Quantity, Rule, Target};
use spire_core::baseline;
use spire_core::belief::{self, KnownDeck};
use spire_core::catalog::BoardGameCatalog;
use spire_core::codec;
use spire_core::consequence::{self, RunOrCombatConsequence};
use spire_core::model_observation::{canonical_json, observe_combat, observe_run, CombatActionRef};
use spire_core::policy::{self, PolicyMode};
use spire_core::position;
use spire_core::rng::Rng;
use spire_core::rollout::{self, CharacterSelection, CharacterStarter};
use spire_core::run::{ActiveEncounterKind, Run, RunAction, RunPhase};
use spire_core::run_decks::Character;
use spire_core::run_items::RunItemAction;
use spire_core::run_map::{ActRegion, RoomKind};
use spire_core::run_rewards::{RewardAction, RewardClaim};
use spire_core::subsystems::PotionInventoryOps;
use spire_core::types::{
    ChoiceCandidate, Combat, CombatPhase, PendingChoice, PotionInventory, RuntimeRule,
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

// ---------------------------------------------------------------------------
// Inline Elixir Oracle running under `swarm/` (has :spire, ml/portable, Rollout)
// ---------------------------------------------------------------------------

const ELIXIR_ORACLE_SCRIPT: &str = r#"
defmodule SpireTactical.Timing do
  def measure(_key, fun), do: fun.()
end

Code.require_file("../ml/portable/character.ex")
Code.require_file("../ml/portable/sampling.ex")
Code.require_file("../ml/portable/tactical/position.ex")
Code.require_file("../ml/portable/tactical/belief.ex")
Code.require_file("../ml/portable/tactical/baseline.ex")
Code.require_file("../ml/portable/strategic/policy.ex")
Code.require_file("../ml/portable/strategic/analytics.ex")
Code.require_file("../swarm/lib/spire_swarm/rollout.ex")

defmodule BeliefPolicyOracle do
  alias Spire.{Codec, Consequence, ModelObservation, RNG, Run}
  alias Spire.Content.BoardGame.Potions
  alias SpireML.Character
  alias SpireML.Sampling
  alias SpireML.Strategic.{Analytics, Policy}
  alias SpireML.Tactical.{Baseline, Belief, Position}
  alias SpireSwarm.Rollout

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

  defp handle(%{"op" => "character_starter", "character" => ch}) do
    Character.combat_starter(ch)
  end

  defp handle(%{"op" => "campaign_case", "seed" => seed, "ascension" => asc, "character" => ch}) do
    {scenario_seed, rng} = RNG.next53(RNG.new(seed))
    {engine_seed, rng} = RNG.next53(rng)
    {policy_seed, _} = RNG.next53(rng)
    {run, policy_rng} = Rollout.campaign_case(seed, asc, ch)
    %{
      "scenario_seed" => scenario_seed,
      "engine_seed" => engine_seed,
      "policy_seed" => policy_seed,
      "policy_rng_state" => policy_rng.state,
      "character" => Atom.to_string(run.character),
      "run_json" => JSON.decode!(Codec.encode_run(run))
    }
  end

  defp handle(%{
         "op" => "belief_check_and_sample",
         "combat" => combat_doc,
         "deck" => deck,
         "potion_pool" => pool_keys,
         "rng_seed" => rng_seed,
         "samples" => count
       }) do
    combat = Codec.decode_combat(JSON.encode!(combat_doc))
    obs = ModelObservation.observe(combat)
    accounted = Belief.accounted?(obs, deck)

    opts =
      case pool_keys do
        nil ->
          []
        keys ->
          all_potions = Potions.all()
          [potion_pool: Enum.map(keys, &Map.fetch!(all_potions, &1))]
      end

    if accounted do
      belief = Belief.prepare(combat, obs, deck, opts)
      {samples, final_rng} =
        Enum.map_reduce(1..count, RNG.new(rng_seed), fn _, rng ->
          {sampled, rng} = Belief.sample(combat, belief, rng)
          zones = sampled.state.zones[sampled.player]
          potion_keys =
            case sampled.state.potion_deck do
              nil -> nil
              list -> Enum.map(list, & &1.key)
            end
          choice_cands =
            case sampled.state.pending_choice do
              nil -> nil
              ch -> ch.candidates
            end
          entry = %{
            "draw" => zones.draw,
            "discard" => zones.discard,
            "potion_deck" => potion_keys,
            "combat_rng_state" => sampled.state.rng.state,
            "outer_rng_state" => rng.state,
            "choice_candidates" => choice_cands
          }
          {entry, rng}
        end)

      %{
        "accounted" => true,
        "top" => belief.top,
        "hidden" => belief.hidden,
        "discard_top" => belief.discard_top,
        "samples" => samples,
        "final_rng_state" => final_rng.state
      }
    else
      %{"accounted" => false}
    end
  end

  defp handle(%{"op" => "baseline_greedy", "combat" => combat_doc, "rng_seed" => rng_seed}) do
    combat = Codec.decode_combat(JSON.encode!(combat_doc))
    frame = Position.frame(combat)
    greedy = Baseline.greedy_action(frame)
    {rand_action, next_rng} = Baseline.random(combat, RNG.new(rng_seed))
    %{
      "greedy" => serialize_term(greedy),
      "random" => serialize_term(rand_action),
      "random_rng_state" => next_rng.state
    }
  end

  defp handle(%{
         "op" => "policy_select",
         "mode" => mode,
         "weights" => weights,
         "rng_seed" => rng_seed,
         "steps" => steps
       }) do
    {results, final_rng} =
      Enum.map_reduce(1..steps, RNG.new(rng_seed), fn _, rng ->
        {idx, prob, rng} =
          case mode do
            "sample" -> Policy.choose({:sample, fn _ -> %{policy: weights} end}, %{}, rng)
            "greedy" -> Policy.choose({:greedy, fn _ -> %{policy: weights} end}, %{}, rng)
            "random" -> Policy.choose(:random, %{actions: weights}, rng)
          end
        {%{"index" => idx, "probability" => prob, "rng_state" => rng.state}, rng}
      end)

    %{"results" => results, "final_rng_state" => final_rng.state}
  end

  defp handle(%{"op" => "sampling_index", "weights" => weights, "draws" => draws}) do
    %{"indices" => Enum.map(draws, &Sampling.index(weights, &1))}
  end

  defp handle(%{"op" => "policy_heuristic", "run" => run_doc, "rng_seed" => rng_seed}) do
    run = Codec.decode_run(JSON.encode!(run_doc))
    obs = ModelObservation.observe(run)
    actions = Run.legal_actions(run)
    previews = Enum.map(actions, &Consequence.preview(run, &1))
    frame = %{observation: obs, actions: actions, previews: previews}
    {idx, prob, rng} = Policy.choose(:heuristic, frame, RNG.new(rng_seed))
    %{
      "index" => idx,
      "probability" => prob,
      "rng_state" => rng.state,
      "action_count" => length(actions)
    }
  end

  defp handle(%{
         "op" => "analytics_replay",
         "runs" => run_docs,
         "actions" => action_docs,
         "mix" => mix_doc
       }) do
    runs = Enum.map(run_docs, &Codec.decode_run(JSON.encode!(&1)))
    [first | rest] = runs
    actions = Enum.map(action_docs, &Codec.decode_run_action(JSON.encode!(&1)))
    initial_relics = first.items.relic_history
    analytics = Analytics.start(first)

    {analytics, last} =
      Enum.zip(actions, rest)
      |> Enum.reduce({analytics, first}, fn {action, next}, {acc, prev} ->
        {Analytics.record(acc, prev, action, next), next}
      end)

    mix = %{
      rests: mix_doc["rests"],
      smiths: mix_doc["smiths"],
      shop_buys: mix_doc["shop_buys"],
      shop_removals: mix_doc["shop_removals"]
    }

    finished = Analytics.finish(analytics, last, initial_relics, mix)
    serialize_term(finished)
  end

  defp serialize_term(%MapSet{} = set) do
    set |> Enum.map(&serialize_term/1) |> Enum.sort_by(&encode_canonical/1)
  end
  defp serialize_term(%_{} = s), do: s |> Map.from_struct() |> serialize_term()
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

BeliefPolicyOracle.main()
"#;

struct ElixirOracle {
    _child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
}

impl ElixirOracle {
    fn global() -> &'static Mutex<ElixirOracle> {
        static INSTANCE: OnceLock<Mutex<ElixirOracle>> = OnceLock::new();
        INSTANCE.get_or_init(|| Mutex::new(Self::spawn()))
    }

    fn spawn() -> Self {
        let sim_dir = repo_root().join("sim");
        let mut child = Command::new("mix")
            .args(["run", "--no-start", "-e", ELIXIR_ORACLE_SCRIPT])
            .current_dir(&sim_dir)
            .env("MIX_OS_CONCURRENCY_LOCK", "0")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .expect("spawn Elixir BeliefPolicyOracle in sim/");
        let stdin = child.stdin.take().expect("stdin");
        let stdout = BufReader::new(child.stdout.take().expect("stdout"));
        Self {
            _child: child,
            stdin,
            stdout,
        }
    }

    fn call(&mut self, request: Value) -> Result<Value, String> {
        let line = serde_json::to_string(&request).expect("serialize oracle request");
        writeln!(self.stdin, "{line}").expect("write oracle request");
        self.stdin.flush().expect("flush oracle request");

        let mut resp_line = String::new();
        loop {
            resp_line.clear();
            let n = self
                .stdout
                .read_line(&mut resp_line)
                .expect("read oracle response");
            if n == 0 {
                return Err("Elixir oracle closed stdout unexpectedly".to_owned());
            }
            let trimmed = resp_line.trim();
            if trimmed.starts_with('{') {
                let parsed: Value = serde_json::from_str(trimmed)
                    .map_err(|e| format!("invalid JSON from oracle: {e}\nline: {trimmed}"))?;
                if parsed.get("ok").and_then(Value::as_bool) == Some(true) {
                    return Ok(parsed["result"].clone());
                }
                return Err(format!("Elixir oracle returned error: {parsed}"));
            }
        }
    }
}

fn oracle_call(req: Value) -> Value {
    let result = ElixirOracle::global()
        .lock()
        .expect("lock oracle")
        .call(req);
    result.unwrap_or_else(|e| panic!("{e}"))
}

fn encode_combat_value(combat: &Combat) -> Value {
    serde_json::from_str(&codec::encode_combat(combat).expect("encode combat"))
        .expect("parse combat json")
}

fn encode_run_value(run: &Run) -> Value {
    serde_json::from_str(&codec::encode_run(run).expect("encode run")).expect("parse run json")
}

fn serialize_combat_action_ref(action: &CombatActionRef) -> Value {
    fn strip_tuples(v: Value) -> Value {
        match v {
            Value::Object(mut map) => {
                if map.len() == 1 {
                    if let Some(Value::Array(items)) = map.remove("$tuple") {
                        return Value::Array(items.into_iter().map(strip_tuples).collect());
                    }
                }
                Value::Object(
                    map.into_iter()
                        .map(|(k, val)| (k, strip_tuples(val)))
                        .collect(),
                )
            }
            Value::Array(items) => Value::Array(items.into_iter().map(strip_tuples).collect()),
            other => other,
        }
    }
    strip_tuples(action.to_value())
}

/// Advances a freshly created campaign_case Run through Neow and into its first combat.
fn advance_to_first_combat(mut run: Run) -> (Run, Combat) {
    for _ in 0..32 {
        match run.phase {
            RunPhase::Combat => {
                let combat = run.combat.clone().expect("combat present");
                return (run, combat);
            }
            RunPhase::OpeningStart
            | RunPhase::OpeningChoice
            | RunPhase::Entry
            | RunPhase::Travel
            | RunPhase::Encounter
            | RunPhase::Room
            | RunPhase::EventEntry
            | RunPhase::Event => {
                let actions = run.legal_actions().expect("legal actions");
                let action = actions
                    .iter()
                    .find(|a| matches!(a, RunAction::BeginCombat))
                    .or_else(|| {
                        actions
                            .iter()
                            .find(|a| matches!(a, RunAction::EnterRoom(_)))
                    })
                    .or_else(|| actions.first())
                    .expect("non-empty legal actions")
                    .clone();
                let next = run.step(&action).expect("step run");
                run = next;
            }
            other => panic!("unexpected phase while advancing to first combat: {other:?}"),
        }
    }
    panic!("did not reach combat within 32 steps");
}

// ---------------------------------------------------------------------------
// 1. Rollout & CharacterStarter Conformance
// ---------------------------------------------------------------------------

#[test]
fn rollout_campaign_case_conformance() {
    let catalog = load_catalog();

    // Verify CharacterStarter for all 4 characters against Elixir SpireML.Character.combat_starter/1.
    for ch in [
        Character::Ironclad,
        Character::Silent,
        Character::Defect,
        Character::Watcher,
    ] {
        let rust_starter = CharacterStarter::for_character(ch);
        let ex = oracle_call(json!({
            "op": "character_starter",
            "character": ch.as_str(),
        }));
        assert_eq!(
            rust_starter.character.as_str(),
            ex["character"].as_str().unwrap()
        );
        assert_eq!(rust_starter.max_hp, ex["max_hp"].as_i64().unwrap());
        assert_eq!(rust_starter.copies as i64, ex["copies"].as_i64().unwrap());
        let ex_cards: Vec<String> = ex["cards"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_str().unwrap().to_owned())
            .collect();
        let ex_relics: Vec<String> = ex["relics"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_str().unwrap().to_owned())
            .collect();
        assert_eq!(rust_starter.cards, ex_cards);
        assert_eq!(rust_starter.relics, ex_relics);
    }

    // Verify campaign_case across "all" (all 4 characters via seed % 4) and explicit characters/ascensions.
    let cases = [
        (0i64, CharacterSelection::All, 0u8),
        (1, CharacterSelection::All, 0),
        (2, CharacterSelection::All, 0),
        (3, CharacterSelection::All, 0),
        (42, CharacterSelection::All, 4),
        (100, CharacterSelection::Ironclad, 8),
        (7, CharacterSelection::Silent, 13),
        (19, CharacterSelection::Defect, 5),
        (31, CharacterSelection::Watcher, 10),
    ];

    for (seed, selection, ascension) in cases {
        let case = rollout::campaign_case(Arc::clone(&catalog), seed, selection, ascension)
            .expect("rust campaign_case");
        let ex = oracle_call(json!({
            "op": "campaign_case",
            "seed": seed,
            "ascension": ascension,
            "character": selection.as_str(),
        }));

        assert_eq!(case.scenario_seed, ex["scenario_seed"].as_i64().unwrap());
        assert_eq!(case.engine_seed, ex["engine_seed"].as_i64().unwrap());
        assert_eq!(case.policy_seed, ex["policy_seed"].as_i64().unwrap());
        assert_eq!(
            case.policy_rng.state(),
            ex["policy_rng_state"].as_u64().unwrap()
        );
        assert_eq!(case.character.as_str(), ex["character"].as_str().unwrap());

        let rust_run_json = encode_run_value(&case.run);
        assert_eq!(
            canonical_json(&rust_run_json),
            canonical_json(&ex["run_json"]),
            "campaign_case Run JSON mismatch for seed={seed}, sel={selection:?}, asc={ascension}"
        );
    }
}

// ---------------------------------------------------------------------------
// 2. Belief Conformance
// ---------------------------------------------------------------------------

#[test]
fn belief_accounted_and_sample_conformance() {
    let catalog = load_catalog();
    let case = rollout::campaign_case(Arc::clone(&catalog), 0, CharacterSelection::Ironclad, 0)
        .expect("campaign_case");
    let (run, base_combat) = advance_to_first_combat(case.run);
    let deck = run.items.deck.clone();

    // Case A: Standard combat with no potion pool needed (if potion_deck is non-empty, supply pool)
    // First test with potion_deck = None, populated discard + known_top + known_draw.
    let mut combat_no_potions = base_combat.clone();
    combat_no_potions.state.potion_deck = None;
    {
        let mut zones = combat_no_potions
            .state
            .zones(&combat_no_potions.player)
            .unwrap()
            .clone();
        // Move 3 cards from hand to discard so discard has a top and 2 non-top cards to shuffle.
        for _ in 0..3 {
            if let Some(c) = zones.hand.pop() {
                zones.discard.push(c);
            }
        }
        // Set known_top to top 2 cards of draw pile (draw is bottom-to-top, known_top is top-first).
        if zones.draw.len() >= 2 {
            let n = zones.draw.len();
            zones.known_top = vec![zones.draw[n - 1].clone(), zones.draw[n - 2].clone()];
        }
        combat_no_potions
            .state
            .put_zones(&combat_no_potions.player.clone(), zones)
            .unwrap();
    }

    verify_belief_parity(&combat_no_potions, &deck, None, 12345, 5);

    // Case B: Empty potion_deck (Some([])), no potion_pool option.
    let mut combat_empty_potions = combat_no_potions.clone();
    combat_empty_potions.state.potion_deck = Some(Vec::new().into());
    verify_belief_parity(&combat_empty_potions, &deck, None, 54321, 3);

    // Case C: Concealed potion_deck with physical potion pool, owned potion, and potion offer.
    let mut combat_with_potions = combat_no_potions.clone();
    let pool_keys: Vec<String> = catalog.potions.keys().take(8).cloned().collect();
    let pool: Vec<_> = pool_keys
        .iter()
        .map(|k| catalog.potion(k).unwrap().clone())
        .collect();
    combat_with_potions.state = PotionInventoryOps::put(
        combat_with_potions.state,
        &combat_with_potions.player.clone(),
        PotionInventory::new(vec![pool[0].clone()], 3).unwrap(),
    )
    .unwrap();
    combat_with_potions
        .state
        .potion_offers
        .insert(combat_with_potions.player.clone(), vec![pool[1].clone()]);
    combat_with_potions.state.potion_deck = Some(pool[2..6].to_vec().into());

    // Without a potion_pool, prepare must fail.
    let err = belief::prepare(&combat_with_potions, &KnownDeck::new(deck.clone()))
        .expect_err("concealed potions without pool should fail");
    assert!(err.contains("concealed potions"), "unexpected error: {err}");

    verify_belief_parity(
        &combat_with_potions,
        &deck,
        Some((&pool, &pool_keys)),
        999,
        5,
    );

    // Case D: Pending ChooseCards on zone="discard" must reorder candidates to match sampled discard.
    let mut combat_discard_choice = combat_no_potions.clone();
    let discard_cards = combat_discard_choice
        .state
        .zones(&combat_discard_choice.player)
        .unwrap()
        .discard
        .clone();
    assert!(discard_cards.len() >= 3);
    let spec = ChooseCards {
        owner: Target::Id(combat_discard_choice.player.clone()),
        zone: "discard".to_owned(),
        filter: CardFilter::All(Vec::new()),
        minimum: Quantity::literal("count", 1),
        maximum: Quantity::literal("count", 1),
        order_by: "source".to_owned(),
        timing: "ordered".to_owned(),
        condition: Condition::always(),
        body: Box::new(Rule::Program(Program::Sequence(Vec::new()))),
        after_selection: None,
    };
    combat_discard_choice.state.pending_choice = Some(PendingChoice {
        spec: RuntimeRule::Ast(Rule::ChooseCards(spec)),
        minimum: 1,
        maximum: 1,
        candidates: discard_cards
            .iter()
            .cloned()
            .map(ChoiceCandidate::Id)
            .collect(),
        continuation: Vec::new(),
        completion: None,
        catalog: None,
        ethereal: false,
    });
    verify_belief_parity(&combat_discard_choice, &deck, None, 777, 4);

    // Case E: Unaccounted deck (missing a hidden draw card, and extra phantom card).
    let prepared_ok = belief::prepare(&combat_no_potions, &KnownDeck::new(deck.clone())).unwrap();
    let missing_hidden = prepared_ok
        .hidden
        .first()
        .expect("at least one hidden draw card")
        .clone();
    let truncated_deck: Vec<String> = deck
        .iter()
        .filter(|c| *c != &missing_hidden)
        .cloned()
        .collect();
    let known_bad = KnownDeck::new(truncated_deck.clone());
    assert!(!belief::accounted(&combat_no_potions, &known_bad).unwrap());
    let obs = observe_combat(&combat_no_potions).unwrap();
    assert!(!belief::accounted_obs(&obs, &known_bad).unwrap());
    assert!(belief::prepare(&combat_no_potions, &known_bad).is_err());

    let ex_bad = oracle_call(json!({
        "op": "belief_check_and_sample",
        "combat": encode_combat_value(&combat_no_potions),
        "deck": truncated_deck,
        "potion_pool": Value::Null,
        "rng_seed": 1,
        "samples": 1,
    }));
    assert_eq!(ex_bad["accounted"].as_bool(), Some(false));

    let mut extra_deck = deck.clone();
    extra_deck.push("phantom/99".to_owned());
    let known_extra = KnownDeck::new(extra_deck.clone());
    assert!(!belief::accounted(&combat_no_potions, &known_extra).unwrap());
    assert!(!belief::accounted_obs(&obs, &known_extra).unwrap());
    let ex_extra = oracle_call(json!({
        "op": "belief_check_and_sample",
        "combat": encode_combat_value(&combat_no_potions),
        "deck": extra_deck,
        "potion_pool": Value::Null,
        "rng_seed": 1,
        "samples": 1,
    }));
    assert_eq!(ex_extra["accounted"].as_bool(), Some(false));
}

fn verify_belief_parity(
    combat: &Combat,
    deck: &[String],
    potion_pool: Option<(&[spire_core::catalog::Potion], &[String])>,
    rng_seed: i64,
    sample_count: usize,
) {
    let known = match potion_pool {
        Some((pool, _)) => KnownDeck::with_potion_pool(deck.to_vec(), pool.to_vec()),
        None => KnownDeck::new(deck.to_vec()),
    };
    let obs = observe_combat(combat).expect("observe_combat");

    assert!(belief::accounted(combat, &known).unwrap());
    assert!(belief::accounted_obs(&obs, &known).unwrap());

    let prepared = belief::prepare(combat, &known).expect("prepare");
    let prepared_obs = belief::prepare_obs(combat, &obs, &known).expect("prepare_obs");
    assert_eq!(prepared, prepared_obs);

    let ex = oracle_call(json!({
        "op": "belief_check_and_sample",
        "combat": encode_combat_value(combat),
        "deck": deck,
        "potion_pool": potion_pool.map(|(_, keys)| json!(keys)).unwrap_or(Value::Null),
        "rng_seed": rng_seed,
        "samples": sample_count,
    }));

    assert_eq!(ex["accounted"].as_bool(), Some(true));
    assert_eq!(json!(prepared.top), ex["top"]);
    assert_eq!(json!(prepared.hidden), ex["hidden"]);
    assert_eq!(json!(prepared.discard_top), ex["discard_top"]);

    let mut rng = Rng::new(rng_seed);
    let ex_samples = ex["samples"].as_array().unwrap();
    for (i, ex_sample) in ex_samples.iter().enumerate() {
        let sampled =
            belief::sample_prepared(combat, &prepared, &mut rng).expect("sample_prepared");
        let zones = sampled.state.zones(&sampled.player).unwrap();
        assert_eq!(
            json!(zones.draw),
            ex_sample["draw"],
            "sample {i} draw mismatch"
        );
        assert_eq!(
            json!(zones.discard),
            ex_sample["discard"],
            "sample {i} discard mismatch"
        );
        let rust_potions = sampled
            .state
            .potion_deck
            .as_ref()
            .map(|list| list.iter().map(|p| p.key.clone()).collect::<Vec<_>>());
        assert_eq!(
            json!(rust_potions),
            ex_sample["potion_deck"],
            "sample {i} potion_deck mismatch"
        );
        assert_eq!(
            sampled.state.rng.state(),
            ex_sample["combat_rng_state"].as_u64().unwrap(),
            "sample {i} combat rng mismatch"
        );
        assert_eq!(
            rng.state(),
            ex_sample["outer_rng_state"].as_u64().unwrap(),
            "sample {i} outer rng mismatch"
        );
        let rust_cands = sampled.state.pending_choice.as_ref().map(|ch| {
            ch.candidates
                .iter()
                .map(|c| match c {
                    ChoiceCandidate::Id(s) => json!(s),
                    ChoiceCandidate::Index(n) => json!(n),
                })
                .collect::<Vec<_>>()
        });
        assert_eq!(
            json!(rust_cands),
            ex_sample["choice_candidates"],
            "sample {i} pending_choice.candidates mismatch"
        );
    }
    assert_eq!(rng.state(), ex["final_rng_state"].as_u64().unwrap());
}

// ---------------------------------------------------------------------------
// 3. Baseline Conformance
// ---------------------------------------------------------------------------

#[test]
fn baseline_greedy_action_conformance() {
    let catalog = load_catalog();

    for (seed, ch) in [
        (0, CharacterSelection::Ironclad),
        (1, CharacterSelection::Silent),
        (2, CharacterSelection::Defect),
        (3, CharacterSelection::Watcher),
    ] {
        let case =
            rollout::campaign_case(Arc::clone(&catalog), seed, ch, 0).expect("campaign_case");
        let (_, mut combat) = advance_to_first_combat(case.run);

        // Check multiple turns/steps in each combat.
        for step_idx in 0..4 {
            if matches!(combat.phase, CombatPhase::Won | CombatPhase::Lost) {
                break;
            }
            let frame = position::frame(&combat).expect("position::frame");
            let rust_greedy = baseline::greedy_action(&frame).expect("greedy_action");
            let mut rng = Rng::new(100 + seed * 10 + step_idx);
            let rust_random = baseline::random_action(&combat, &mut rng).expect("random_action");

            let ex = oracle_call(json!({
                "op": "baseline_greedy",
                "combat": encode_combat_value(&combat),
                "rng_seed": 100 + seed * 10 + step_idx,
            }));

            assert_eq!(
                serialize_combat_action_ref(&rust_greedy),
                ex["greedy"],
                "greedy_action mismatch for {ch:?} step {step_idx}"
            );
            assert_eq!(
                serialize_combat_action_ref(&rust_random),
                ex["random"],
                "random_action mismatch for {ch:?} step {step_idx}"
            );
            assert_eq!(rng.state(), ex["random_rng_state"].as_u64().unwrap());

            combat = position::step(&combat, &rust_greedy).expect("step greedy");
        }
    }
}

// ---------------------------------------------------------------------------
// 4. Policy Conformance
// ---------------------------------------------------------------------------

#[test]
fn policy_sampling_greedy_and_heuristic_conformance() {
    // Sampling.index/2 bit-for-bit parity.
    let weight_cases: Vec<Vec<f64>> = vec![
        vec![0.1, 0.2, 0.3, 0.4],
        vec![0.0, 0.0, 0.5, 0.0, 0.5, 0.0],
        vec![0.0, 1.0, 0.0],
        vec![3.0, 1.0, 2.0, 0.0, 4.0],
    ];
    let draws = vec![0.0, 0.099999999999, 0.1, 0.25, 0.5, 0.75, 0.999999999999];
    for weights in &weight_cases {
        let ex = oracle_call(json!({
            "op": "sampling_index",
            "weights": weights,
            "draws": draws,
        }));
        let ex_indices: Vec<Option<usize>> = ex["indices"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_u64().map(|n| n as usize))
            .collect();
        let rust_indices: Vec<Option<usize>> = draws
            .iter()
            .map(|&d| policy::sampling_index(weights, d))
            .collect();
        assert_eq!(
            rust_indices, ex_indices,
            "sampling_index mismatch for {weights:?}"
        );
    }

    // PolicyMode::Sample, PolicyMode::Greedy (with ties and without ties), and choose_random.
    let policy_cases: Vec<(&str, Vec<f64>, i64)> = vec![
        ("sample", vec![0.15, 0.35, 0.0, 0.50], 42),
        ("sample", vec![0.25, 0.25, 0.25, 0.25], 99),
        ("greedy", vec![0.4, 0.4, 0.1, 0.4, 0.2], 7),
        ("greedy", vec![0.1, 0.9, 0.2], 123),
        ("random", vec![1.0, 1.0, 1.0, 1.0, 1.0], 55),
    ];

    for (mode_name, weights, seed) in policy_cases {
        let steps = 12usize;
        let ex = oracle_call(json!({
            "op": "policy_select",
            "mode": mode_name,
            "weights": weights,
            "rng_seed": seed,
            "steps": steps,
        }));
        let ex_results = ex["results"].as_array().unwrap();
        let mut rng = Rng::new(seed);
        for (i, ex_step) in ex_results.iter().enumerate() {
            let sel = match mode_name {
                "sample" => policy::select_index(PolicyMode::Sample, &weights, &mut rng).unwrap(),
                "greedy" => policy::select_index(PolicyMode::Greedy, &weights, &mut rng).unwrap(),
                "random" => policy::choose_random(weights.len(), &mut rng).unwrap(),
                _ => unreachable!(),
            };
            assert_eq!(
                sel.index,
                ex_step["index"].as_u64().unwrap() as usize,
                "mode={mode_name} step={i} index mismatch"
            );
            assert_eq!(
                sel.probability.to_bits(),
                ex_step["probability"].as_f64().unwrap().to_bits(),
                "mode={mode_name} step={i} probability mismatch"
            );
            assert_eq!(
                rng.state(),
                ex_step["rng_state"].as_u64().unwrap(),
                "mode={mode_name} step={i} rng_state mismatch"
            );
        }
        assert_eq!(rng.state(), ex["final_rng_state"].as_u64().unwrap());
    }

    // Strategic heuristic conformance on real Run states (Neow opening + map travel).
    let catalog = load_catalog();
    let case = rollout::campaign_case(Arc::clone(&catalog), 0, CharacterSelection::Ironclad, 0)
        .expect("campaign_case");
    let mut run = case.run;
    for step_idx in 0..4 {
        if run.phase == RunPhase::Combat {
            break;
        }
        let obs = observe_run(&run).expect("observe_run");
        let actions = run.legal_actions().expect("legal_actions");
        let previews: Vec<_> = actions
            .iter()
            .map(
                |a| match consequence::preview_run(&run, a).expect("preview_run") {
                    RunOrCombatConsequence::Run(rc) => rc,
                    RunOrCombatConsequence::Combat(_) => panic!("expected run consequence"),
                },
            )
            .collect();

        let mut rng = Rng::new(700 + step_idx);
        let sel = policy::choose_strategic_heuristic(&obs, &actions, &previews, &mut rng)
            .expect("choose_strategic_heuristic");

        let ex = oracle_call(json!({
            "op": "policy_heuristic",
            "run": encode_run_value(&run),
            "rng_seed": 700 + step_idx,
        }));

        assert_eq!(actions.len(), ex["action_count"].as_u64().unwrap() as usize);
        assert_eq!(sel.index, ex["index"].as_u64().unwrap() as usize);
        assert_eq!(sel.probability, ex["probability"].as_f64().unwrap());
        assert_eq!(rng.state(), ex["rng_state"].as_u64().unwrap());

        let chosen = actions[sel.index].clone();
        let next = run.step(&chosen).expect("step run");
        run = next;
    }
}

// ---------------------------------------------------------------------------
// 5. Analytics Conformance
// ---------------------------------------------------------------------------

#[test]
fn analytics_conformance() {
    let catalog = load_catalog();
    let case = rollout::campaign_case(Arc::clone(&catalog), 0, CharacterSelection::Ironclad, 0)
        .expect("campaign_case");
    let mut run = case.run;
    let mut analytics = RunAnalytics::start(&run);
    let mut run_snapshots = vec![encode_run_value(&run)];
    let mut action_docs = Vec::new();

    // Drive the run through Neow, map travel, first combat, and reward claiming (or until lost/settled).
    for _ in 0..40 {
        if matches!(run.phase, RunPhase::Lost | RunPhase::Won) {
            break;
        }
        if run.phase == RunPhase::Combat {
            // Play combat with greedy baseline until combat finishes.
            let mut combat = run.combat.clone().expect("active combat");
            while !matches!(combat.phase, CombatPhase::Won | CombatPhase::Lost) {
                let frame = position::frame(&combat).expect("frame");
                let act_ref = baseline::greedy_action(&frame).expect("greedy");
                let engine_act =
                    spire_core::model_observation::engine_combat_action(&combat, &act_ref)
                        .expect("engine_combat_action");
                let (next_combat, _) = combat.step(&engine_act).expect("step combat");
                combat = next_combat;
            }
            // Install finished combat and execute FinishCombat through Run::step so Analytics sees it.
            run.combat = Some(combat);
            // Sync last snapshot so Elixir sees the finished combat before FinishCombat.
            *run_snapshots.last_mut().unwrap() = encode_run_value(&run);
            let action = RunAction::FinishCombat;
            let next = run.clone().step(&action).expect("finish combat");
            analytics.record(&run, &action, &next);
            action_docs.push(encode_run_action_value(&action));
            run_snapshots.push(encode_run_value(&next));
            run = next;
            continue;
        }

        let actions = run.legal_actions().expect("legal_actions");
        if actions.is_empty() {
            break;
        }
        // Prefer revealing/claiming rewards, smithing, buying, entering rooms so analytics sees rich events.
        let action = actions
            .iter()
            .find(|a| matches!(a, RunAction::Reward(RewardAction::RevealReward(_))))
            .or_else(|| {
                actions.iter().find(|a| {
                    matches!(
                        a,
                        RunAction::Reward(RewardAction::ClaimReward(
                            _,
                            RewardClaim::Item(RunItemAction::ClaimRunReward(_))
                        ))
                    )
                })
            })
            .or_else(|| {
                actions
                    .iter()
                    .find(|a| matches!(a, RunAction::Item(RunItemAction::ClaimRunReward(_))))
            })
            .or_else(|| actions.iter().find(|a| matches!(a, RunAction::Smith(_))))
            .or_else(|| actions.iter().find(|a| matches!(a, RunAction::BeginCombat)))
            .or_else(|| {
                actions
                    .iter()
                    .find(|a| matches!(a, RunAction::EnterRoom(_)))
            })
            .or_else(|| actions.first())
            .unwrap()
            .clone();

        let next = run.clone().step(&action).expect("step run");
        analytics.record(&run, &action, &next);
        action_docs.push(encode_run_action_value(&action));
        run_snapshots.push(encode_run_value(&next));
        run = next;

        // Stop once we've collected at least one card offer & pick after first combat.
        if run.floor >= 2 && run.phase == RunPhase::Travel && !analytics.cards.is_empty() {
            break;
        }
    }

    // Verify exact JSON parity against Elixir SpireML.Strategic.Analytics.
    let mix = analytics.mix;
    let rust_finished = analytics.finish(&run);
    let ex_finished = oracle_call(json!({
        "op": "analytics_replay",
        "runs": run_snapshots,
        "actions": action_docs,
        "mix": {
            "rests": mix.rests,
            "smiths": mix.smiths,
            "shop_buys": mix.shop_buys,
            "shop_removals": mix.shop_removals,
        },
    }));

    assert_eq!(
        canonical_json(&rust_finished.to_json_value()),
        canonical_json(&ex_finished),
        "RunAnalytics finished JSON mismatch"
    );

    // Also verify elite counting and killed_by directly via synthetic transition.
    let mut elite_before = run.clone();
    elite_before.active_encounter = Some((ActiveEncounterKind::Elite, "GremlinNob".to_owned()));
    let mut elite_after_win = elite_before.clone();
    elite_after_win.active_encounter = None;
    elite_after_win.phase = RunPhase::Room;

    let mut elite_analytics = RunAnalytics::start(&elite_before);
    elite_analytics.record(&elite_before, &RunAction::FinishCombat, &elite_after_win);
    assert_eq!(elite_analytics.elites, [0, 1]);

    let mut elite_after_loss = elite_before.clone();
    elite_after_loss.phase = RunPhase::Lost;
    elite_analytics.record(&elite_before, &RunAction::FinishCombat, &elite_after_loss);
    assert_eq!(elite_analytics.killed_by.as_deref(), Some("GremlinNob"));

    // Verify elite room entry increments elites[0].
    if let Some((elite_key, _)) = elite_before.maps[&ActRegion::Exordium]
        .rooms
        .iter()
        .find(|(_, r)| r.kind == RoomKind::Elite)
    {
        let mut enter_after = elite_before.clone();
        enter_after.phase = RunPhase::Encounter;
        enter_after.floor = elite_before.floor + 1;
        enter_after.position = Some(elite_key.clone());
        let mut enter_analytics = RunAnalytics::start(&elite_before);
        enter_analytics.record(
            &elite_before,
            &RunAction::EnterRoom(elite_key.clone()),
            &enter_after,
        );
        assert_eq!(enter_analytics.elites, [1, 0]);
    }

    // Verify finish_with explicit mix and initial_relics sorting.
    let empty_initial = BTreeSet::new();
    let custom_mix = AnalyticsMix {
        rests: 2,
        smiths: 3,
        shop_buys: 4,
        shop_removals: 1,
    };
    let finished_custom =
        elite_analytics.finish_with(&elite_after_loss, &empty_initial, custom_mix);
    let val = finished_custom.to_json_value();
    assert_eq!(val["campfire"], json!([2, 3]));
    assert_eq!(val["shops"], json!([4, 1]));
    assert_eq!(val["killed_by"], json!("GremlinNob"));
    assert_eq!(val["character"], json!("ironclad"));
    let relics: Vec<String> = val["relics"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_str().unwrap().to_owned())
        .collect();
    let mut sorted = relics.clone();
    sorted.sort();
    assert_eq!(relics, sorted);
}

fn encode_run_action_value(action: &RunAction) -> Value {
    let raw = codec::encode_run_action(action).expect("encode_run_action");
    serde_json::from_str(&raw).expect("parse encoded run action")
}
