defmodule SpireML.TacticalModelTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    ChooseOption,
    Combat,
    Effect,
    EnemyLayout,
    Program,
    Quantity,
    RNG,
    State
  }

  alias SpireML.{Encoder, Scenario, Trainer}
  alias SpireML.Tactical.{Benchmark, Model, Position}

  test "native Adam clips the global gradient before accumulating moments" do
    {init, update} = Trainer.adam(0.003)
    params = %{first: Nx.tensor([0.0]), second: Nx.tensor([0.0])}
    gradient = %{first: Nx.tensor([60.0]), second: Nx.tensor([80.0])}
    step = Nx.Defn.jit(fn gradient, params -> update.(gradient, init.(params), params) end)

    {_, {_, %{mu: mu, nu: nu}}} = step.(gradient, params)
    assert_in_delta Nx.to_number(mu.first[0]), 0.3, 1.0e-6
    assert_in_delta Nx.to_number(mu.second[0]), 0.4, 1.0e-6
    assert_in_delta Nx.to_number(nu.first[0]), 0.009, 1.0e-6
    assert_in_delta Nx.to_number(nu.second[0]), 0.016, 1.0e-6
  end

  test "scores exactly the legal actions, masks padding, and learns from a terminal target" do
    [test_case | _] = Benchmark.cases(:lethal, 1..1)
    frame = Position.frame(test_case.combat)
    prepared = Model.prepare(frame)
    schema = Model.schema([prepared])
    single_inputs = Model.inputs([prepared], schema)
    doubled_inputs = Model.inputs([prepared, prepared], schema)
    assert single_inputs["tokens"] == doubled_inputs["tokens"]
    assert single_inputs["token_numbers"] == doubled_inputs["token_numbers"]
    target = [1.0 | List.duplicate(0.0, length(prepared.actions) - 1)]
    batch = Model.batch([%{prepared: prepared, policy: target, value: [1.0, 0.5]}], schema)
    {inputs, labels} = batch

    network =
      Model.build(schema, %{
        "width" => 8,
        "heads" => 2,
        "layers" => 2
      })

    {init, update} =
      Axon.Loop.train_step(network, &Model.loss/2, Polaris.Optimizers.adam(), seed: 7)

    state = Nx.Defn.jit(init).(batch, Axon.ModelState.empty())
    {_, predict} = Axon.build(network)
    fresh = Model.prediction(predict, state.model_state, schema, frame)
    assert fresh.policy == List.duplicate(1.0 / length(frame.actions), length(frame.actions))

    step = Nx.Defn.jit(update)
    first = step.(batch, state)

    assert first.model_state.data["policy_logits"]["kernel"] !=
             state.model_state.data["policy_logits"]["kernel"]

    updated = Enum.reduce(1..4, state, fn _, current -> step.(batch, current) end)
    layers = ~w(board_1_attention_norm board_2_ffn_norm actor_effects combat_value policy_logits)

    for layer <- layers do
      assert state.model_state.data[layer] != updated.model_state.data[layer]
    end

    [out] = state.model_state |> predict.(inputs) |> Nx.to_list()
    assert Enum.at(out, length(frame.actions)) == -1.0e9

    changed_incidence = Map.update!(inputs, "action_joins", &Nx.multiply(&1, 0))
    [changed] = predict.(state.model_state, changed_incidence) |> Nx.to_list()
    assert Enum.take(out, -2) == Enum.take(changed, -2)

    assert Nx.to_number(Model.loss(labels, predict.(updated.model_state, inputs))) <
             Nx.to_number(Model.loss(labels, predict.(state.model_state, inputs)))

    %{policy: policy, value: [win, hp]} =
      Model.prediction(predict, updated.model_state, schema, frame)

    assert length(policy) == length(frame.actions)
    assert_in_delta Enum.sum(policy), 1.0, 1.0e-6
    assert win > 0 and win < 1
    assert hp > 0 and hp < 1

    other = hd(Benchmark.cases(:tradeoff, 1..1))
    other_frame = Position.frame(other.combat)
    batched = Model.predictions(predict, updated.model_state, schema, [frame, other_frame], 4)

    for {item, %{policy: batch_policy, value: batch_value}} <-
          Enum.zip([frame, other_frame], batched) do
      single = Model.prediction(predict, updated.model_state, schema, item)

      for {expected, actual} <-
            Enum.zip(single.policy ++ single.value, batch_policy ++ batch_value) do
        assert_in_delta expected, actual, 1.0e-6
      end
    end
  end

  test "changing the private RNG and hidden order leaves preview inputs unchanged" do
    [test_case | _] = Benchmark.cases(:lethal, 6..6)
    combat = test_case.combat
    zones = State.zones!(combat.state, combat.player)

    changed =
      State.put_zones(%{combat.state | rng: RNG.new(7)}, combat.player, %{
        zones
        | draw: Enum.reverse(zones.draw)
      })

    assert Model.prepare(Position.frame(combat)) ==
             Model.prepare(Position.frame(%{combat | state: changed}))
  end

  test "tactical context encodes the enemy-turn losses as scaled HP quantities" do
    [%{combat: attack}, %{combat: idle}] = Benchmark.cases(:tradeoff, 1..1)

    for {combat, expected} <- [
          {attack, %{"BGDefend_R+" => [1, 0, 1], "BGStrike_R+" => [1, 1, 0]}},
          {idle, %{"BGDefend_R+" => [0, 0, 0], "BGStrike_R+" => [0, 0, 0]}}
        ] do
      frame = Position.frame(combat)
      prepared = Encoder.prepare_tactical_frame(frame.observation, frame.actions, frame.previews)

      for {{:play, action}, candidate} <- Enum.zip(frame.actions, prepared.actions),
          losses = expected[combat.catalog.copies[action.copy]],
          losses != nil do
        assert Enum.map([13, 15, 17], &Enum.at(candidate.scalars, &1)) ==
                 Enum.map(losses, &(&1 / 20))
      end
    end
  end

  test "Survivor previews and encodes the HP saved by its public discard choice" do
    combat = "silent" |> combat(["BGSurvivor", "BGDefend_G"]) |> with_attack_intent()
    frame = Position.frame(combat)
    {action, preview} = play_preview(combat, frame, "BGSurvivor")

    assert preview.status == :requires_choice
    assert preview.enemy_turn == %{incoming_hp_loss: 4, after_hp_loss: 2, prevented_hp_loss: 2}

    encoded = candidate(frame, action)

    assert Enum.slice(encoded.actions |> hd() |> Map.fetch!(:scalars), 12, 6) ==
             [1.0, 0.2, 1.0, 0.1, 1.0, 0.1]
  end

  test "Cleave takes the minimum enemy-turn HP loss across public row choices" do
    combat = "ironclad" |> combat(["BGCleave"]) |> with_attack_intent()
    [enemy] = combat.enemy_order
    other = "other"

    actors =
      Map.merge(combat.state.actors, %{
        enemy => Actor.new(:enemy, 2, 2),
        other => Actor.new(:enemy, 2, 2)
      })

    state = %{combat.state | actors: actors, enemy_layout: EnemyLayout.new(actors)}
    state = EnemyLayout.put_row(state, other, 1)

    rules = Map.put(combat.enemy_rules, other, attack_intent(other, combat.player, 1))

    combat =
      Combat.new(state, combat.catalog, combat.player, [enemy, other], rules,
        phase: :play,
        turn: 1
      )

    frame = Position.frame(combat)
    {action, preview} = play_preview(combat, frame, "BGCleave")

    assert preview.status == :requires_choice
    assert preview.enemy_turn == %{incoming_hp_loss: 5, after_hp_loss: 1, prevented_hp_loss: 4}

    choice = Position.step(combat, action)

    losses =
      for select <- Position.observe(choice).actions do
        choice |> Position.step(select) |> Position.pass_loss()
      end

    assert Enum.sort(losses) == [1, 4]

    same_row = %{combat | state: EnemyLayout.put_row(combat.state, other, 0)}
    {_, lethal} = play_preview(same_row, Position.frame(same_row), "BGCleave")
    assert lethal.enemy_turn == %{incoming_hp_loss: 5, after_hp_loss: 0, prevented_hp_loss: 5}
  end

  test "concealed draws leave HP saved unknown directly and after a public discard" do
    combat =
      "silent"
      |> combat(["BGBackflip", "BGDefend_G", "BGStrike_G"])
      |> with_attack_intent()

    zones = State.zones!(combat.state, combat.player)
    draw = Enum.filter(zones.hand, &(combat.catalog.copies[&1] in ["BGDefend_G", "BGStrike_G"]))

    choice =
      ChooseOption.new(combat.player, [
        Effect.gain_block(combat.player, Quantity.literal(:block, 4)),
        Effect.draw(combat.player, Quantity.literal(:count, 1))
      ])

    card = Card.new("optional_draw", Quantity.literal(:energy, 1), :skill, choice)
    {state, copy} = Catalog.instantiate(combat.state, combat.catalog, card)

    state =
      State.put_zones(state, combat.player, %{
        zones
        | hand: [copy | zones.hand -- draw],
          draw: draw
      })

    combat = %{combat | state: state}
    frame = Position.frame(combat)
    {_, backflip} = play_preview(combat, frame, "BGBackflip")
    {action, optional_draw} = play_preview(combat, frame, "optional_draw")

    assert backflip.status == :requires_chance
    assert get_in(backflip, [:enemy_turn, :after_hp_loss]) == nil
    assert get_in(backflip, [:enemy_turn, :prevented_hp_loss]) == nil
    assert optional_draw.status == :requires_choice

    assert optional_draw.enemy_turn == %{
             incoming_hp_loss: 4,
             after_hp_loss: nil,
             prevented_hp_loss: nil
           }

    choice = Position.step(combat, action)

    assert Enum.any?(Combat.legal_actions(choice), fn selected ->
             Combat.preview(choice, selected)[:status] == :requires_chance
           end)

    changed =
      State.put_zones(%{state | rng: RNG.new(7)}, combat.player, %{
        State.zones!(state, combat.player)
        | draw: Enum.reverse(draw)
      })

    assert Position.frame(%{combat | state: changed}) == frame
  end

  test "public choice previews stop at the depth and width limits" do
    combat = "silent" |> combat(["BGDefend_G"]) |> with_attack_intent()
    block = Effect.gain_block(combat.player, Quantity.literal(:block, 2))
    one_choice = ChooseOption.new(combat.player, [block])
    two_choices = ChooseOption.new(combat.player, [one_choice])
    three_choices = ChooseOption.new(combat.player, [two_choices])
    wide_choice = ChooseOption.new(combat.player, List.duplicate(block, 9))

    for {choice, expected} <- [{two_choices, 2}, {three_choices, nil}, {wide_choice, nil}] do
      card = Card.new("bounded_choice", Quantity.literal(:energy, 1), :skill, choice)
      {state, copy} = Catalog.instantiate(combat.state, combat.catalog, card)
      zones = State.zones!(state, combat.player)
      state = State.put_zones(state, combat.player, %{zones | hand: [copy | zones.hand]})
      fixture = %{combat | state: state}
      {_, preview} = play_preview(fixture, Position.frame(fixture), "bounded_choice")

      assert preview.status == :requires_choice

      assert preview.enemy_turn == %{
               incoming_hp_loss: 4,
               after_hp_loss: expected,
               prevented_hp_loss: expected
             }
    end
  end

  test "shared frame encoding preserves independent action features across enemy targets" do
    test_case =
      :act_one
      |> Benchmark.cases(1..1, :expanded)
      |> Enum.find(&(&1.variant == "BoardGame:3 Sentries"))

    frame = Position.frame(test_case.combat)
    assert length(frame.actions) > 3

    prepared = Model.prepare(frame)

    for {{action, preview}, candidate} <-
          Enum.zip(Enum.zip(frame.actions, frame.previews), prepared.actions) do
      single = Encoder.prepare_tactical(frame.observation, action, preview)
      assert single.entities == prepared.entities
      assert single.actors == prepared.actors
      assert single.actions == [candidate]
    end
  end

  test "Silent encodes live Shivs, Poison, and the discard pile" do
    combat = combat("silent", ["BGBladeDance", "BGDeadlyPoison"])
    enemy = hd(combat.enemy_order)
    combat = combat |> play_card("BGBladeDance") |> play_card("BGDeadlyPoison", enemy)
    frame = Position.frame(combat)
    assert {:use_shiv, enemy} in frame.actions
    candidate = candidate(frame, {:use_shiv, enemy})
    assert [{{:field, :shivs}, :number, _, [0.25 | _]}] = tokens(candidate, :shivs)
    assert [{{:field, :poison}, :number, _, [0.125 | _]}] = tokens(candidate, :poison)

    assert Enum.count(candidate.entities, &(Enum.at(&1.fields, 9) == 1.0)) == 2
    assert [{{:field, :discard_top}, {:enum, true}, _, _}] = tokens(candidate, :discard_top)
  end

  test "Defect encodes numeric slot capacity, held Orb counts, and ordered Evoke effects" do
    combat = combat("defect", ["BGZap", "BGColdSnap", "BGDualcast+"])
    enemy = hd(combat.enemy_order)
    combat = combat |> play_card("BGZap") |> play_card("BGColdSnap", enemy)
    frame = Position.frame(combat)
    candidate = candidate(frame, :end_turn)

    assert Enum.any?(tokens(candidate, :orb_slots), &match?({_, :number, _, [0.375 | _]}, &1))

    for type <- [:frost, :lightning] do
      assert Enum.any?(tokens(candidate, :member), fn
               {{:field, :member}, {:enum, ^type}, {:scope, :actor},
                [_, _, order_depth, _, 0.125 | _]}
               when order_depth == 0 ->
                 true

               _ ->
                 false
             end)
    end

    assert Enum.any?(tokens(candidate, :remaining), fn
             {{:field, :remaining}, :number, {:scope, :orb_supply}, [0.625 | _]} -> true
             _ -> false
           end)

    # The held Orb bag is invariant to storage order. Dualcast's chosen program
    # still removes the selected Orb before resolving its two Evokes.
    state = combat.state
    actor = State.actor!(state, combat.player)
    reversed = put_in(state.actors[combat.player].orbs, Enum.reverse(actor.orbs))
    assert reversed.actors[combat.player].orbs != actor.orbs

    assert Model.prepare(frame) == Model.prepare(Position.frame(%{combat | state: reversed}))

    choice = combat |> play_card("BGDualcast+") |> Position.frame()
    assert length(choice.actions) == 2

    for action <- choice.actions do
      candidate = candidate(choice, action)

      assert Enum.any?(tokens(candidate, :item), fn
               {{:field, :item}, {:node, :remove_orb}, _, [_, _, _, _, _, 0.125 | _]} -> true
               _ -> false
             end)

      assert Enum.any?(tokens(candidate, :orb), fn
               {{:field, :orb}, {:enum, type}, _, [_, _, _, _, _, position | _]}
               when type in [:frost, :lightning] and position > 0 ->
                 true

               _ ->
                 false
             end)
    end

    assert Enum.uniq(Model.prepare(choice).actions) |> length() == 2
  end

  test "Watcher encodes stance rules, Miracle spending, Retain, and ordered Scry cards" do
    combat = combat("watcher", ["BGVigilance", "BGEruption", "BGProtect", "BGThirdEye"])
    enemy = hd(combat.enemy_order)
    calm = play_card(combat, "BGVigilance")
    actor = State.actor!(calm.state, calm.player)
    calm = %{calm | state: State.put_actor(calm.state, calm.player, %{actor | miracles: 1})}
    prepared = calm |> Position.frame() |> candidate(:use_miracle)

    assert [{{:field, :stance}, {:enum, :calm}, _, _} | _] = tokens(prepared, :stance, :enum)

    assert Enum.any?(tokens(prepared, :exit_energy), fn
             {{:field, :exit_energy}, {:quantity, :energy}, {:scope, :stance},
              [amount, _, depth | _]} ->
               amount == 2 / 6 and depth == 0
           end)

    assert %{actions: [%{deltas: [player | _]}]} = prepared
    assert Enum.at(player, 8) == -0.2

    energized = Position.step(calm, :use_miracle)

    wrath =
      energized |> play_card("BGEruption", enemy) |> Position.frame() |> candidate(:end_turn)

    assert Enum.any?(tokens(wrath, :stance, :enum), fn
             {{:field, :stance}, {:enum, :wrath}, {:scope, :stance}, [_, _, depth | _]} ->
               depth == 0

             _ ->
               false
           end)

    assert Enum.any?(tokens(wrath, :retain), &match?({_, {:enum, true}, _, _}, &1))

    zones = State.zones!(combat.state, combat.player)
    draw = zones.hand |> Enum.reject(&(combat.catalog.copies[&1] == "BGThirdEye")) |> Enum.take(2)

    state =
      State.put_zones(combat.state, combat.player, %{zones | hand: zones.hand -- draw, draw: draw})

    frame = %{combat | state: state} |> play_card("BGThirdEye") |> Position.frame()
    top = List.last(draw)
    first = candidate(frame, {:choose_scry_discards, [top]})

    %{actions: [%{joins: [selected, _, remaining]}]} = first

    assert Enum.sort(
             for {%{fields: fields}, slot} <- Enum.with_index(first.entities),
                 Enum.at(fields, 7) == 1.0,
                 do: {List.last(fields), selected[slot], remaining[slot]}
           ) == [{0.0, 1.0, nil}, {0.125, nil, 1.0}]
  end

  defp combat(character, cards) do
    {combat, _} =
      Scenario.build(
        %{
          "mode" => "combat",
          "character" => character,
          "encounter" => "BGCultist",
          "start" => "play",
          "cards" => cards,
          "relics" => []
        },
        42
      )

    combat
  end

  defp with_attack_intent(combat) do
    [enemy] = combat.enemy_order
    player = State.actor!(combat.state, combat.player)
    foe = State.actor!(combat.state, enemy)

    state =
      combat.state
      |> State.put_actor(combat.player, %{
        player
        | hp: player.max_hp,
          block: 0,
          weak: 0,
          strength: 0
      })
      |> State.put_actor(enemy, %{foe | hp: 8, max_hp: 8, block: 0, vulnerable: 0})

    attack = attack_intent(enemy, combat.player, 4)

    Combat.new(state, combat.catalog, combat.player, [enemy], %{enemy => attack},
      phase: :play,
      turn: 1
    )
  end

  defp attack_intent(enemy, player, damage) do
    Program.sequence([Effect.damage_from(enemy, player, Quantity.literal(:damage, damage))])
  end

  defp play_preview(combat, frame, key) do
    Enum.find(Enum.zip(frame.actions, frame.previews), fn
      {{:play, action}, _preview} ->
        Catalog.card!(combat.catalog, combat.state, action.copy).key == key

      _ ->
        false
    end)
  end

  defp play_card(combat, key, target \\ nil) do
    action =
      Enum.find(Position.observe(combat).actions, fn
        {:play, %{copy: copy, target: ^target}} -> combat.catalog.copies[copy] == key
        _ -> false
      end)

    Position.step(combat, action)
  end

  defp candidate(frame, action) do
    index = Enum.find_index(frame.actions, &(&1 == action))
    Encoder.prepare_tactical(frame.observation, action, Enum.fetch!(frame.previews, index))
  end

  defp tokens(candidate, field, type \\ nil) do
    for entity <- candidate.entities ++ candidate.actions,
        {{:field, ^field}, tag, _, _} = token <- entity.tokens,
        is_nil(type) or match?({^type, _}, tag),
        do: token
  end
end
