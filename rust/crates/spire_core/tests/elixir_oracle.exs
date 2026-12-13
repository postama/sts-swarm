# Differential Conformance Oracle for `spire_core` (Phases 2–3)
#
# Invoked from `sim/` without modifying any `:spire` source or test files:
#   cd sim && MIX_OS_CONCURRENCY_LOCK=0 mix run ../rust/crates/spire_core/tests/elixir_oracle.exs
#
# Reads one JSON command per line from stdin and writes one JSON response per line to stdout.

defmodule SpireCoreOracle do
  alias Spire.{
    Actor,
    Card,
    CardPlay,
    CardSupply,
    Catalog,
    Choices,
    Codec,
    Combat,
    Consequence,
    Effect,
    Encounter,
    PotionInventory,
    Program,
    Quantity,
    Reactions,
    RNG,
    Run,
    RunItems,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Encounters, Maps, Potions, Relics}

  @characters %{
    "ironclad" => :ironclad,
    "silent" => :silent,
    "defect" => :defect,
    "watcher" => :watcher
  }

  @act_keys %{
    "ruby" => :ruby,
    "sapphire" => :sapphire,
    "emerald" => :emerald
  }

  @regions %{
    "exordium" => :exordium,
    "city" => :city,
    "beyond" => :beyond,
    "ending" => :ending
  }

  @combat_starters %{
    "ironclad" => {10, "R", 5, 4, ["BGBash"], "BoardGame:BurningBlood"},
    "silent" => {9, "G", 5, 5, ["BGNeutralize", "BGSurvivor"], "BGRing of the Snake"},
    "defect" => {9, "B", 4, 4, ["BGZap", "BGDualcast"], "BGCrackedCore"},
    "watcher" => {9, "W", 4, 4, ["BGEruption", "BGVigilance"], "BoardGame:BGMiracles"}
  }

  def main do
    IO.stream(:stdio, :line)
    |> Enum.each(fn line ->
      trimmed = String.trim(line)

      if trimmed != "" do
        response =
          try do
            req = JSON.decode!(trimmed)
            %{ok: true, result: handle(req)}
          rescue
            e ->
              %{
                ok: false,
                error: Exception.message(e),
                kind: inspect(e.__struct__)
              }
          catch
            kind, value ->
              %{
                ok: false,
                error: inspect(value),
                kind: Atom.to_string(kind)
              }
          end

        IO.puts(encode_canonical(response))
      end
    end)
  end

  defp handle(%{"op" => "ping"}) do
    %{schema_version: Codec.schema_version(), status: "ready"}
  end

  defp handle(%{"op" => "validate_codec", "kind" => kind, "doc" => doc}) do
    json = doc_to_json(doc)

    {decoded_reencoded, canonical_doc} =
      case kind do
        "rule" -> roundtrip(json, &Codec.decode_rule/1, &Codec.encode_rule/1)
        "trigger" -> roundtrip(json, &Codec.decode_trigger/1, &Codec.encode_trigger/1)
        "enemy_pattern" -> roundtrip(json, &Codec.decode_enemy_pattern/1, &Codec.encode_enemy_pattern/1)
        "die_control" -> roundtrip(json, &Codec.decode_die_control/1, &Codec.encode_die_control/1)
        "card" -> roundtrip(json, &Codec.decode_card/1, &Codec.encode_card/1)
        "catalog" -> roundtrip(json, &Codec.decode_catalog/1, &Codec.encode_catalog/1)
        "action" -> roundtrip(json, &Codec.decode_action/1, &Codec.encode_action/1)
        "combat" -> roundtrip(json, &Codec.decode_combat/1, &Codec.encode_combat/1)
        "combat_action" -> roundtrip(json, &Codec.decode_combat_action/1, &Codec.encode_combat_action/1)
        "state" -> roundtrip(json, &Codec.decode_state/1, &Codec.encode_state/1)
        "potion" -> roundtrip(json, &Codec.decode_potion/1, &Codec.encode_potion/1)
        "relic" -> roundtrip(json, &Codec.decode_relic/1, &Codec.encode_relic/1)
        "run_item_action" -> roundtrip(json, &Codec.decode_run_item_action/1, &Codec.encode_run_item_action/1)
        "run_action" -> roundtrip(json, &Codec.decode_run_action/1, &Codec.encode_run_action/1)
        "run_items" -> roundtrip(json, &Codec.decode_run_items/1, &Codec.encode_run_items/1)
        "run" -> roundtrip(json, &Codec.decode_run/1, &Codec.encode_run/1)
        other -> raise ArgumentError, "unsupported codec kind: #{other}"
      end

    %{encoded: decoded_reencoded, doc: canonical_doc}
  end

  defp handle(%{"op" => "build_character_combat"} = req) do
    character = Map.fetch!(req, "character")
    ascension = Map.get(req, "ascension", 0)
    encounter_key = Map.get(req, "encounter", "BGCultist")
    seed = Map.get(req, "seed", 0)
    burning_elite = Map.get(req, "burning_elite", false)
    started = Map.get(req, "started", true)
    hp_override = Map.get(req, "hp")
    extra_cards = Map.get(req, "extra_cards", [])
    extra_relics = Map.get(req, "extra_relics", [])
    potion_keys = Map.get(req, "potions", [])
    include_supply = Map.get(req, "include_supply", true)

    {base_max_hp, color, strikes, defends, unique, starter_relic} =
      Map.fetch!(@combat_starters, character)

    unless is_integer(ascension) and ascension in 0..13 do
      raise ArgumentError, "ascension must be in 0..13"
    end

    max_hp = base_max_hp - if(ascension >= 2, do: 1, else: 0)

    hp =
      case hp_override do
        nil -> max_hp - if(ascension >= 9, do: 1, else: 0)
        v when is_integer(v) -> min(v, max_hp)
      end

    if hp < 1, do: raise(ArgumentError, "starting HP must be positive")

    card_defs = Cards.all()
    relic_defs = Relics.all()
    potion_defs = Potions.all()

    starter_keys =
      List.duplicate("BGStrike_" <> color, strikes) ++
        List.duplicate("BGDefend_" <> color, defends) ++
        unique ++
        if(ascension >= 5, do: ["BGAscendersBane"], else: []) ++
        extra_cards

    {deck_copies, definitions_map} =
      starter_keys
      |> Enum.with_index()
      |> Enum.reduce({[], %{}}, fn {key, idx}, {copies, defs} ->
        card = Map.fetch!(card_defs, key)
        copy_id = "card/#{idx}"
        {[copy_id | copies], Map.put(defs, key, card)}
      end)

    deck_copies = Enum.reverse(deck_copies)
    copy_map = Enum.zip(deck_copies, starter_keys) |> Map.new()

    burn = CardSupply.shared_status(Map.fetch!(card_defs, "BGBurn"))
    dazed = Map.fetch!(card_defs, "BGDazed")

    definitions_map =
      definitions_map
      |> Map.put("BGBurn", burn)
      |> Map.put("BGDazed", dazed)

    catalog = Catalog.new(Map.values(definitions_map), copy_map)

    actor_opts =
      if character == "defect",
        do: [orb_board: :defect, orb_slots: 3],
        else: []

    player = Actor.new(:player, hp, max_hp, actor_opts)
    {encounter, _pools, rng} = Encounters.prepare(encounter_key, ascension, %{}, RNG.new(seed))
    {combat_seed, _rng} = RNG.next53(rng)

    state = State.new(%{"player" => player}, combat_seed)

    potions = Enum.map(potion_keys, &Map.fetch!(potion_defs, &1))

    state =
      PotionInventory.put(
        state,
        "player",
        PotionInventory.for_ascension(potions, ascension)
      )

    state = PotionInventory.put_deck(state, Potions.shuffled_deck(seed, potions))

    burn_count = if burning_elite, do: 2, else: 0

    {temporary_copies, state} =
      if burn_count > 0 do
        Enum.map_reduce(List.duplicate(burn, burn_count), state, fn card, s ->
          {s, copy} = Catalog.instantiate(s, catalog, card)
          {copy, s}
        end)
      else
        {[], state}
      end

    {supply_copies, state} =
      if include_supply do
        supply_cards = List.duplicate(dazed, 10) ++ List.duplicate(burn, 36 - burn_count)

        Enum.map_reduce(supply_cards, state, fn card, s ->
          {s, copy} = Catalog.instantiate(s, catalog, card)
          {copy, s}
        end)
      else
        {[], state}
      end

    state =
      State.put_zones(
        state,
        "player",
        Zones.new(draw: deck_copies ++ temporary_copies, supply: supply_copies)
      )

    relic_keys = Enum.uniq([starter_relic, "BoardGame:BGTheDieRelic" | extra_relics])
    relics = Enum.map(relic_keys, &Map.fetch!(relic_defs, &1))

    combat = Encounter.combat(encounter, state, catalog, "player", relics: relics)

    combat =
      if started do
        {started_combat, _trace} = Combat.start(combat)
        started_combat
      else
        combat
      end

    combat_summary(combat)
  end

  defp handle(%{"op" => "build_combat_test_fixture"} = req) do
    seed = Map.get(req, "seed", 0)
    hp = Map.get(req, "hp", 10)
    initial_block = Map.get(req, "initial_block")
    started = Map.get(req, "started", true)

    own = Target.relative(:self)
    target = Target.relative(:target)
    energy = Quantity.literal(:energy, 1)

    cards = [
      Card.new(
        "hit",
        energy,
        :attack,
        Program.hits(own, [target], [Quantity.literal(:damage, 2)]),
        target: :enemy
      ),
      Card.new("block", energy, :skill, Effect.gain_block(own, Quantity.literal(:block, 2))),
      Card.new("draw", energy, :skill, Effect.draw(own, Quantity.literal(:count, 1))),
      Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([])),
      Card.new("locked", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
        playable: false
      ),
      Card.new("heal", energy, :skill, Effect.heal(own, Quantity.literal(:hp, 1)))
    ]

    deck = ["hit", "block", "draw", "idle", "locked", "heal"]
    catalog = Catalog.new(cards, Map.new(deck, &{&1, &1}))

    state =
      State.new(
        %{"player" => Actor.new(:player, hp, 10), "enemy" => Actor.new(:enemy, 12, 12)},
        seed
      )
      |> State.put_zones("player", Zones.new(draw: deck))

    combat =
      Combat.new(
        state,
        catalog,
        "player",
        ["enemy"],
        %{"enemy" => Program.hits(own, [target], [Quantity.literal(:damage, 2)])},
        hand_size: 3
      )

    combat =
      if started do
        {started_combat, _} = Combat.start(combat)
        started_combat
      else
        combat
      end

    combat =
      if initial_block do
        put_in(combat.state.actors["player"].block, initial_block)
      else
        combat
      end

    combat_summary(combat)
  end

  defp handle(%{"op" => "legal_actions", "combat" => combat_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    %{legal_actions: encode_legal_actions(combat)}
  end

  defp handle(%{"op" => "start", "combat" => combat_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    {next, trace} = Combat.start(combat)

    combat_summary(next)
    |> Map.put(:trace_ops, Enum.map(trace, &Atom.to_string(&1.op)))
  end

  defp handle(%{"op" => "step", "combat" => combat_doc, "action" => action_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    action = action_doc |> doc_to_json() |> Codec.decode_combat_action()
    {next, trace} = Combat.step(combat, action)

    combat_summary(next)
    |> Map.put(:trace_ops, Enum.map(trace, &Atom.to_string(&1.op)))
  end

  defp handle(%{"op" => "resume_run_item", "combat" => combat_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    {next, trace} = Combat.resume_run_item(combat)

    combat_summary(next)
    |> Map.put(:trace_ops, Enum.map(trace, &Atom.to_string(&1.op)))
  end

  defp handle(%{"op" => "preview_transition", "combat" => combat_doc, "action" => action_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    action = action_doc |> doc_to_json() |> Codec.decode_combat_action()
    result = Combat.preview_transition(combat, action)

    %{
      status: Atom.to_string(Map.get(result, :status, :resolved)),
      blocked_effect: serialize_term(Map.get(result, :blocked_effect)),
      combat: JSON.decode!(Codec.encode_combat(result.combat)),
      trace_ops: Enum.map(result.trace, &Atom.to_string(&1.op))
    }
  end

  defp handle(%{"op" => "preview_consequence", "combat" => combat_doc, "action" => action_doc}) do
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    action = action_doc |> doc_to_json() |> Codec.decode_combat_action()
    preview = Consequence.preview(combat, action)
    %{consequence: serialize_consequence(preview)}
  end

  defp handle(%{"op" => "rollout", "combat" => combat_doc} = req) do
    max_steps = Map.get(req, "max_steps", 64)
    seed = Map.get(req, "seed", 0)
    policy = Map.get(req, "policy", "first")
    include_consequence = Map.get(req, "include_consequence", false)
    combat = combat_doc |> doc_to_json() |> Codec.decode_combat()
    {steps, final_combat} = do_rollout(combat, max_steps, policy, RNG.new(seed), include_consequence, [])

    %{
      steps: steps,
      final: combat_summary(final_combat)
    }
  end

  defp handle(%{"op" => "state_run_program", "state" => state_doc, "rule" => rule_doc} = req) do
    state = state_doc |> doc_to_json() |> Codec.decode_state()
    rule = rule_doc |> doc_to_json() |> Codec.decode_rule()
    combat_flag = Map.get(req, "combat", false)

    catalog =
      case Map.get(req, "catalog") do
        nil -> nil
        doc -> doc |> doc_to_json() |> Codec.decode_catalog()
      end

    opts = [combat: combat_flag] ++ if(catalog, do: [catalog: catalog], else: [])
    {next, trace} = Program.run(state, rule, opts)

    %{
      state: JSON.decode!(Codec.encode_state(next)),
      trace_ops: Enum.map(trace, &Atom.to_string(&1.op))
    }
  end

  defp handle(%{
         "op" => "state_card_play",
         "state" => state_doc,
         "catalog" => catalog_doc,
         "owner" => owner,
         "action" => action_doc
       }) do
    state = state_doc |> doc_to_json() |> Codec.decode_state()
    catalog = catalog_doc |> doc_to_json() |> Codec.decode_catalog()
    action = action_doc |> doc_to_json() |> Codec.decode_action()
    {next, trace} = CardPlay.play(state, catalog, owner, action)

    %{
      state: JSON.decode!(Codec.encode_state(next)),
      trace_ops: Enum.map(trace, &Atom.to_string(&1.op))
    }
  end

  defp handle(%{"op" => "state_resolve_choice", "state" => state_doc, "selected" => selected} = req) do
    state = state_doc |> doc_to_json() |> Codec.decode_state()
    combat_flag = Map.get(req, "combat", false)

    catalog =
      case Map.get(req, "catalog") do
        nil -> nil
        doc -> doc |> doc_to_json() |> Codec.decode_catalog()
      end

    opts = [combat: combat_flag] ++ if(catalog, do: [catalog: catalog], else: [])
    {next, trace} = Choices.resolve(state, selected, opts)

    %{
      state: JSON.decode!(Codec.encode_state(next)),
      trace_ops: Enum.map(trace, &Atom.to_string(&1.op))
    }
  end

  defp handle(%{"op" => "state_resolve_reaction", "state" => state_doc, "id" => id} = req) do
    state = state_doc |> doc_to_json() |> Codec.decode_state()
    combat_flag = Map.get(req, "combat", false)

    catalog =
      case Map.get(req, "catalog") do
        nil -> nil
        doc -> doc |> doc_to_json() |> Codec.decode_catalog()
      end

    opts = [combat: combat_flag] ++ if(catalog, do: [catalog: catalog], else: [])
    {next, trace} = Reactions.resolve(state, id, opts)

    %{
      state: JSON.decode!(Codec.encode_state(next)),
      trace_ops: Enum.map(trace, &Atom.to_string(&1.op))
    }
  end

  # ============================================================================
  # Phase 3 Run-Level Oracle Operations
  # ============================================================================

  defp handle(%{"op" => "build_board_game_run"} = req) do
    run = build_board_game_run_struct(req)
    run_summary(run, true)
  end

  defp handle(%{"op" => "run_observe", "run" => run_doc}) do
    run = run_doc |> doc_to_json() |> Codec.decode_run()
    %{observe: serialize_run_observe(Run.observe(run))}
  end

  defp handle(%{"op" => "run_step", "run" => run_doc, "action" => action_doc}) do
    run = run_doc |> doc_to_json() |> Codec.decode_run()
    action = action_doc |> doc_to_json() |> Codec.decode_run_action()
    next = Run.step(run, action)
    run_summary(next, true)
  end

  defp handle(%{"op" => "run_consequence_preview", "run" => run_doc, "action" => action_doc}) do
    run = run_doc |> doc_to_json() |> Codec.decode_run()
    action = action_doc |> doc_to_json() |> Codec.decode_run_action()

    %{
      consequence: serialize_consequence(Consequence.preview(run, action)),
      preview: serialize_run_preview(Run.preview(run, action))
    }
  end

  defp handle(%{"op" => "run_step_trace"} = req) do
    run =
      case req do
        %{"run" => run_doc} when not is_nil(run_doc) ->
          run_doc |> doc_to_json() |> Codec.decode_run()

        %{"spec" => spec} when is_map(spec) ->
          build_board_game_run_struct(spec)

        _ ->
          build_board_game_run_struct(req)
      end

    include_consequence = Map.get(req, "include_consequence", false)
    include_preview = Map.get(req, "include_preview", false)
    include_preview_transition = Map.get(req, "include_preview_transition", false)
    include_encoded_run = Map.get(req, "include_encoded_run", true)

    initial = run_summary(run, include_encoded_run)

    {steps, final_run} =
      case Map.get(req, "actions") do
        actions when is_list(actions) ->
          do_run_scripted_trace(
            run,
            actions,
            include_consequence,
            include_preview,
            include_preview_transition,
            include_encoded_run,
            []
          )

        nil ->
          max_steps = Map.get(req, "max_steps", 64)
          policy = Map.get(req, "policy", "first")
          seed = Map.get(req, "seed", 0)

          do_run_policy_trace(
            run,
            max_steps,
            policy,
            RNG.new(seed),
            include_consequence,
            include_preview,
            include_preview_transition,
            include_encoded_run,
            []
          )
      end

    %{
      initial: initial,
      steps: steps,
      final: run_summary(final_run, true)
    }
  end

  defp handle(%{"op" => other}) do
    raise ArgumentError, "unknown oracle op: #{other}"
  end

  defp build_board_game_run_struct(req) do
    character_str = Map.get(req, "character", "ironclad")
    character = Map.fetch!(@characters, character_str)
    seed = Map.get(req, "seed", 0)
    map_seed = Map.get(req, "map_seed", seed)
    ascension = Map.get(req, "ascension", 0)
    act_four_unlocked = Map.get(req, "act_four_unlocked", false)
    act_key_strs = Map.get(req, "act_keys", [])
    colorless_unlocked = Map.get(req, "colorless_unlocked", false)
    claw_pack_count = Map.get(req, "claw_pack_count", Map.get(req, "claw", 0))
    target_region_str = Map.get(req, "region")
    neow = Map.get(req, "neow", target_region_str in [nil, "exordium"])
    extra_cards = Map.get(req, "extra_cards", [])
    extra_relics = Map.get(req, "extra_relics", [])
    potion_keys = Map.get(req, "potions", [])
    hp_override = Map.get(req, "hp")
    event_seed = Map.get(req, "event_seed")

    unless is_integer(ascension) and ascension in 0..13 do
      raise ArgumentError, "ascension must be in 0..13"
    end

    act_keys = Enum.map(act_key_strs, &Map.fetch!(@act_keys, &1))

    {base_max_hp, color, strikes, defends, unique, starter_relic} =
      Map.fetch!(@combat_starters, character_str)

    hp =
      case hp_override do
        nil -> base_max_hp
        v when is_integer(v) -> min(v, base_max_hp)
      end

    if hp < 1, do: raise(ArgumentError, "starting HP must be positive")

    card_defs = Cards.all()
    relic_defs = Relics.all()
    potion_defs = Potions.all()

    starter_keys =
      List.duplicate("BGStrike_" <> color, strikes) ++
        List.duplicate("BGDefend_" <> color, defends) ++
        unique ++
        extra_cards

    {deck_copies, definitions_map} =
      starter_keys
      |> Enum.with_index()
      |> Enum.reduce({[], %{}}, fn {key, idx}, {copies, defs} ->
        card = Map.fetch!(card_defs, key)
        copy_id = "card/#{idx}"
        {[copy_id | copies], Map.put(defs, key, card)}
      end)

    deck_copies = Enum.reverse(deck_copies)
    copy_map = Enum.zip(deck_copies, starter_keys) |> Map.new()
    catalog = Catalog.new(Map.values(definitions_map), copy_map)

    player = Actor.new(:player, hp, base_max_hp)
    potions = Enum.map(potion_keys, &Map.fetch!(potion_defs, &1))

    state =
      State.new(%{"player" => player})
      |> PotionInventory.put("player", PotionInventory.for_ascension(potions, ascension))

    items = RunItems.new(state, "player", catalog, deck_copies)

    items =
      if extra_relics == [] do
        items
      else
        Enum.reduce(
          Enum.uniq([starter_relic, "BoardGame:BGTheDieRelic" | extra_relics]),
          items,
          fn key, acc ->
            RunItems.equip(acc, Map.fetch!(relic_defs, key))
          end
        )
      end

    maps = Maps.generate(map_seed)

    opts =
      [
        seed: seed,
        ascension: ascension,
        act_four_unlocked: act_four_unlocked,
        act_keys: act_keys,
        colorless_unlocked: colorless_unlocked,
        claw_pack_count: claw_pack_count,
        neow: neow
      ] ++ if(event_seed != nil, do: [event_seed: event_seed], else: [])

    run = Run.board_game(items, maps, character, opts)

    case target_region_str do
      nil ->
        run

      region_str ->
        target_region = Map.fetch!(@regions, region_str)
        advance_to_region(run, target_region)
    end
  end

  defp advance_to_region(%{region: target} = run, target), do: run

  defp advance_to_region(run, target_region) do
    unless RunItems.settled?(run.items) do
      raise ArgumentError, "cannot advance region while run items are unsettled"
    end

    steps =
      case {run.region, target_region} do
        {:exordium, :city} -> 1
        {:exordium, :beyond} -> 2
        {:exordium, :ending} -> 3
        {:city, :beyond} -> 1
        {:city, :ending} -> 2
        {:beyond, :ending} -> 1
        _ -> raise ArgumentError, "cannot advance backwards to #{target_region}"
      end

    Enum.reduce(1..steps, run, fn _, acc ->
      acc
      |> Map.put(:phase, :boss_defeated)
      |> Map.put(:opening, nil)
      |> Run.step(:advance_region)
    end)
  end

  defp do_run_scripted_trace(
         run,
         [],
         _inc_cons,
         _inc_prev,
         _inc_pt,
         _inc_enc,
         acc
       ),
       do: {Enum.reverse(acc), run}

  defp do_run_scripted_trace(
         run,
         [action_doc | rest],
         inc_cons,
         inc_prev,
         inc_pt,
         inc_enc,
         acc
       ) do
    action = action_doc |> doc_to_json() |> Codec.decode_run_action()
    {entry, next} = execute_run_trace_step(run, action, inc_cons, inc_prev, inc_pt, inc_enc)
    do_run_scripted_trace(next, rest, inc_cons, inc_prev, inc_pt, inc_enc, [entry | acc])
  end

  defp do_run_policy_trace(
         run,
         0,
         _policy,
         _rng,
         _inc_cons,
         _inc_prev,
         _inc_pt,
         _inc_enc,
         acc
       ),
       do: {Enum.reverse(acc), run}

  defp do_run_policy_trace(
         run,
         remaining,
         policy,
         rng,
         inc_cons,
         inc_prev,
         inc_pt,
         inc_enc,
         acc
       ) do
    actions = Run.legal_actions(run)

    if actions == [] do
      {Enum.reverse(acc), run}
    else
      {action, rng} = pick_action(actions, policy, rng)
      {entry, next} = execute_run_trace_step(run, action, inc_cons, inc_prev, inc_pt, inc_enc)

      do_run_policy_trace(
        next,
        remaining - 1,
        policy,
        rng,
        inc_cons,
        inc_prev,
        inc_pt,
        inc_enc,
        [entry | acc]
      )
    end
  end

  defp execute_run_trace_step(run, action, inc_cons, inc_prev, inc_pt, inc_enc) do
    action_json = JSON.decode!(Codec.encode_run_action(action))

    consequence =
      if inc_cons do
        serialize_consequence(Consequence.preview(run, action))
      else
        nil
      end

    preview =
      if inc_prev do
        serialize_run_preview(Run.preview(run, action))
      else
        nil
      end

    preview_transition =
      if inc_pt do
        serialize_run_preview_transition(Run.preview_transition(run, action))
      else
        nil
      end

    next = Run.step(run, action)

    entry = %{
      action: action_json,
      observe: serialize_run_observe(Run.observe(next)),
      legal_actions: encode_run_legal_actions(next),
      encoded_run: if(inc_enc, do: JSON.decode!(Codec.encode_run(next)), else: nil),
      phase: Atom.to_string(next.phase),
      region: Atom.to_string(next.region),
      floor: next.floor,
      rng_state: next.rng.state,
      state_rng_state: next.items.state.rng.state,
      consequence: consequence,
      preview: preview,
      preview_transition: preview_transition
    }

    {entry, next}
  end

  defp run_summary(run, include_encoded_run) do
    %{
      run: if(include_encoded_run, do: JSON.decode!(Codec.encode_run(run)), else: nil),
      observe: serialize_run_observe(Run.observe(run)),
      legal_actions: encode_run_legal_actions(run),
      phase: Atom.to_string(run.phase),
      region: Atom.to_string(run.region),
      floor: run.floor,
      rng_state: run.rng.state,
      state_rng_state: run.items.state.rng.state
    }
  end

  defp encode_run_legal_actions(run) do
    run
    |> Run.legal_actions()
    |> Enum.map(fn action ->
      JSON.decode!(Codec.encode_run_action(action))
    end)
  end

  defp serialize_run_observe(obs) do
    obs
    |> Map.update!(:map, fn map ->
      Map.update!(map, :paths, fn paths ->
        Enum.map(paths, fn {from, to} -> [from, to] end)
      end)
    end)
    |> Map.update!(:items, &serialize_run_items_observe/1)
    |> Map.update!(:combat, fn
      nil -> nil
      combat -> serialize_combat_observe(combat)
    end)
    |> Map.update!(:legal_actions, fn actions ->
      Enum.map(actions, &(Codec.encode_run_action(&1) |> JSON.decode!()))
    end)
    |> serialize_observe_term()
  end

  defp serialize_run_items_observe(items_obs) do
    items_obs
    |> Map.update!(:deck, fn deck ->
      Enum.map(deck, fn {copy, card} -> [copy, serialize_observe_term(card)] end)
    end)
    |> Map.update!(:legal_actions, fn actions ->
      Enum.map(actions, &(Codec.encode_run_item_action(&1) |> JSON.decode!()))
    end)
  end

  defp serialize_combat_observe(combat_obs) do
    combat_obs
    |> Map.update!(:legal_actions, fn actions ->
      Enum.map(actions, &(Codec.encode_combat_action(&1) |> JSON.decode!()))
    end)
    |> serialize_observe_term()
  end

  defp serialize_run_preview(%{scope: :run} = preview) do
    preview
    |> Map.update!(:observation, &serialize_run_observe/1)
    |> serialize_term()
  end

  defp serialize_run_preview(%{scope: :combat} = preview) do
    preview
    |> Map.update!(:observation, &serialize_combat_observe/1)
    |> serialize_term()
  end

  defp serialize_run_preview_transition(%{scope: :combat, combat: combat} = pt) do
    %{
      scope: "combat",
      status: Atom.to_string(Map.get(pt, :status, :resolved)),
      blocked_effect: serialize_term(Map.get(pt, :blocked_effect)),
      combat: JSON.decode!(Codec.encode_combat(combat)),
      trace_ops: Enum.map(pt.trace, &Atom.to_string(&1.op))
    }
  end

  defp serialize_run_preview_transition(%{scope: :run, run: next} = pt) do
    %{
      scope: "run",
      status: Atom.to_string(Map.get(pt, :status, :resolved)),
      blocked_effect: serialize_term(Map.get(pt, :blocked_effect)),
      run: JSON.decode!(Codec.encode_run(next)),
      trace: serialize_term(pt.trace)
    }
  end

  defp serialize_observe_term(%MapSet{} = set) do
    set
    |> Enum.map(&serialize_observe_term/1)
    |> Enum.sort_by(&encode_canonical/1)
  end

  defp serialize_observe_term(%_{} = struct) do
    struct
    |> Map.from_struct()
    |> serialize_observe_term()
  end

  defp serialize_observe_term(map) when is_map(map) do
    Map.new(map, fn {k, v} ->
      {key_to_string(k), serialize_observe_term(v)}
    end)
  end

  defp serialize_observe_term(list) when is_list(list) do
    Enum.map(list, &serialize_observe_term/1)
  end

  defp serialize_observe_term(tuple) when is_tuple(tuple) do
    tuple |> Tuple.to_list() |> Enum.map(&serialize_observe_term/1)
  end

  defp serialize_observe_term(nil), do: nil
  defp serialize_observe_term(bool) when is_boolean(bool), do: bool
  defp serialize_observe_term(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp serialize_observe_term(other), do: other

  defp do_rollout(combat, 0, _policy, _rng, _inc, acc), do: {Enum.reverse(acc), combat}

  defp do_rollout(combat, remaining, policy, rng, inc, acc) do
    actions = Combat.legal_actions(combat)

    if actions == [] do
      {Enum.reverse(acc), combat}
    else
      {action, rng} = pick_action(actions, policy, rng)
      action_json = JSON.decode!(Codec.encode_combat_action(action))

      consequence =
        if inc do
          serialize_consequence(Consequence.preview(combat, action))
        else
          nil
        end

      {next, trace} = Combat.step(combat, action)

      entry = %{
        action: action_json,
        legal_actions_before: Enum.map(actions, &(Codec.encode_combat_action(&1) |> JSON.decode!())),
        consequence: consequence,
        after: combat_summary(next),
        trace_ops: Enum.map(trace, &Atom.to_string(&1.op))
      }

      do_rollout(next, remaining - 1, policy, rng, inc, [entry | acc])
    end
  end

  defp pick_action([first | _], "first", rng), do: {first, rng}

  defp pick_action(actions, "seeded_random", rng) do
    {val, rng} = RNG.random(rng)
    idx = trunc(val * length(actions))
    {Enum.fetch!(actions, idx), rng}
  end

  defp roundtrip(json, decode_fn, encode_fn) do
    decoded = decode_fn.(json)
    reencoded = encode_fn.(decoded)
    {reencoded, JSON.decode!(reencoded)}
  end

  defp combat_summary(combat) do
    %{
      combat: JSON.decode!(Codec.encode_combat(combat)),
      legal_actions: encode_legal_actions(combat),
      phase: Atom.to_string(combat.phase),
      turn: combat.turn,
      outcome: Atom.to_string(State.outcome(combat.state)),
      rng_state: combat.state.rng.state
    }
  end

  defp encode_legal_actions(combat) do
    combat
    |> Combat.legal_actions()
    |> Enum.map(fn action ->
      JSON.decode!(Codec.encode_combat_action(action))
    end)
  end

  defp doc_to_json(doc) when is_binary(doc), do: doc
  defp doc_to_json(doc) when is_map(doc), do: encode_canonical(doc)

  # Canonical test-only JSON projection of Spire.Consequence.preview/2.
  defp serialize_consequence(consequence) do
    serialize_term(consequence)
  end

  defp serialize_term(%MapSet{} = set) do
    set
    |> Enum.map(&serialize_term/1)
    |> Enum.sort_by(&encode_canonical/1)
  end

  defp serialize_term(%{ordering: :unordered, multiplicities: mult}) when is_map(mult) do
    entries =
      mult
      |> Enum.map(fn {k, v} ->
        %{"key" => serialize_term(k), "count" => v}
      end)
      |> Enum.sort_by(&encode_canonical(&1["key"]))

    %{"ordering" => "unordered", "multiplicities" => entries}
  end

  defp serialize_term(%_{} = struct) do
    struct
    |> Map.from_struct()
    |> serialize_term()
  end

  defp serialize_term(map) when is_map(map) do
    Map.new(map, fn {k, v} ->
      {key_to_string(k), serialize_term(v)}
    end)
  end

  defp serialize_term(list) when is_list(list) do
    Enum.map(list, &serialize_term/1)
  end

  defp serialize_term(tuple) when is_tuple(tuple) do
    %{"$tuple" => tuple |> Tuple.to_list() |> Enum.map(&serialize_term/1)}
  end

  defp serialize_term(nil), do: nil
  defp serialize_term(bool) when is_boolean(bool), do: bool
  defp serialize_term(atom) when is_atom(atom), do: Atom.to_string(atom)
  defp serialize_term(other), do: other

  defp key_to_string(k) when is_binary(k), do: k
  defp key_to_string(k) when is_atom(k), do: Atom.to_string(k)
  defp key_to_string(k) when is_integer(k), do: Integer.to_string(k)

  defp encode_canonical(value) do
    value
    |> normalize_json()
    |> JSON.encode!(&encode_sorted/2)
  end

  defp normalize_json(%MapSet{} = set), do: serialize_term(set)
  defp normalize_json(%_{} = s), do: s |> Map.from_struct() |> normalize_json()

  defp normalize_json(map) when is_map(map) do
    Map.new(map, fn {k, v} -> {key_to_string(k), normalize_json(v)} end)
  end

  defp normalize_json(list) when is_list(list), do: Enum.map(list, &normalize_json/1)
  defp normalize_json(nil), do: nil
  defp normalize_json(b) when is_boolean(b), do: b
  defp normalize_json(a) when is_atom(a), do: Atom.to_string(a)
  defp normalize_json(other), do: other

  defp encode_sorted(value, encoder) when is_map(value) do
    value
    |> Enum.sort_by(&elem(&1, 0))
    |> :json.encode_key_value_list(encoder)
  end

  defp encode_sorted(value, encoder), do: JSON.protocol_encode(value, encoder)
end

SpireCoreOracle.main()
