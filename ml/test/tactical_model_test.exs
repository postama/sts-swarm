defmodule SpireML.TacticalModelTest do
  use ExUnit.Case, async: true
  alias Spire.{RNG, State}
  alias SpireML.{Encoder, Scenario}
  alias SpireML.Tactical.{Benchmark, Model, Position}

  test "scores exactly the legal actions, masks padding, and learns from a terminal target" do
    [test_case | _] = Benchmark.cases(:lethal, 1..1)
    frame = Position.frame(test_case.combat)
    prepared = Model.prepare(frame)
    schema = Model.schema([prepared])
    single_inputs = Model.inputs([prepared], schema)
    doubled_inputs = Model.inputs([prepared, prepared], schema)
    assert single_inputs["tokens"] == doubled_inputs["tokens"]
    assert single_inputs["token_numbers"] == doubled_inputs["token_numbers"]
    target = [1.0 | List.duplicate(0.0, length(prepared) - 1)]
    batch = Model.batch([%{prepared: prepared, policy: target, value: [1.0, 0.5]}], schema)
    {inputs, labels} = batch
    network = Model.build(schema, %{"width" => 8, "heads" => 2})

    {init, update} =
      Axon.Loop.train_step(network, &Model.loss/2, Polaris.Optimizers.adam(), seed: 7)

    state = Nx.Defn.jit(init).(batch, Axon.ModelState.empty())
    updated = Nx.Defn.jit(update).(batch, state)
    {_, predict} = Axon.build(network)
    [out] = state.model_state |> predict.(inputs) |> Nx.to_list()
    assert Enum.at(out, length(frame.actions)) == -1.0e9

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
      hp_scale = Encoder.schema_from_prepared(prepared).scales.hp

      for {{:play, action}, candidate} <- Enum.zip(frame.actions, prepared),
          losses = expected[combat.catalog.copies[action.copy]],
          losses != nil do
        context = Enum.find(candidate.entities, &(hd(&1.fields) == 1.0))
        fields = [:incoming_hp_loss, :after_hp_loss, :prevented_hp_loss]

        for {field, loss} <- Enum.zip(fields, losses) do
          assert [{{:field, ^field}, {:quantity, :hp}, {:scope, :enemy_turn}, [amount | _]}] =
                   Enum.filter(context.tokens, &(elem(&1, 0) == {:field, field}))

          assert amount == loss / hp_scale
        end
      end
    end
  end

  test "shared frame encoding preserves independent action features across enemy targets" do
    test_case =
      :act_one
      |> Benchmark.cases(1..1, :expanded)
      |> Enum.find(&(&1.variant == "BoardGame:3 Sentries"))

    frame = Position.frame(test_case.combat)
    assert length(frame.actions) > 3

    assert Model.prepare(frame) ==
             Enum.zip_with(frame.actions, frame.previews, fn action, preview ->
               Encoder.prepare_tactical(frame.observation, action, preview)
             end)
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

    assert Enum.uniq(Model.prepare(choice)) |> length() == 2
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

    assert Enum.any?(tokens(prepared, :miracles), &match?({_, _, _, [-0.2 | _]}, &1))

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

    assert Enum.sort(
             for %{fields: fields, joins: [selected, _]} <- first.entities,
                 Enum.at(fields, 7) == 1.0,
                 do: {List.last(fields), selected}
           ) == [{0.0, 1.0}, {0.125, 0.0}]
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
    for entity <- candidate.entities,
        {{:field, ^field}, tag, _, _} = token <- entity.tokens,
        is_nil(type) or match?({^type, _}, tag),
        do: token
  end
end
