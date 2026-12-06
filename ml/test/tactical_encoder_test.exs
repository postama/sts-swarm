defmodule SpireML.TacticalEncoderTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Choices,
    ChooseCards,
    ChooseOption,
    Effect,
    Program,
    Quantity,
    Reactions,
    EnemyLayout,
    Power,
    PowerChange,
    Trigger
  }

  alias SpireML.{Encoder, Scenario}
  alias SpireML.Tactical.Position

  test "row attacks join every affected enemy and preserve direct per-actor hit summaries" do
    for {character, card} <- [{"ironclad", "BGCleave"}, {"silent", "BGDaggerSpray"}] do
      combat = combat(character, [card], "BoardGame:2 Louse")
      state = Enum.reduce(combat.enemy_order, combat.state, &EnemyLayout.put_row(&2, &1, 0))
      combat = %{combat | state: state}
      {play, _} = play_preview(Position.frame(combat))
      frame = combat |> Position.step(play) |> Position.frame()
      [{:choose_enemy, _} = reference | _] = frame.actions
      preview = hd(frame.previews)
      prepared = encode(frame, reference, preview)

      assert %{actions: [%{joins: [source, target, _], deltas: deltas, affected: affected}]} =
               prepared

      assert source == %{}
      assert map_size(target) == 2
      assert Enum.all?(Map.values(target), &(&1 == 0.5))

      for {id, index} <- Enum.with_index(frame.observation.enemy_order.items, 1) do
        summary = preview.targets[id]
        assert target[Enum.at(prepared.actors, index)] == 0.5
        assert Enum.at(affected, index) == 1.0
        assert Enum.at(Enum.at(deltas, index), 12) == summary.effective_damage / 8
        assert Enum.at(Enum.at(deltas, index), 13) == summary.hit_count / 8
      end

      refute Enum.any?(hd(prepared.actions).tokens, &match?({{:field, :events}, _, _, _}, &1))
    end
  end

  test "installed powers share the owner's ordered position in multi-enemy encounters" do
    for encounter <- ["BoardGame:2 Louse", "BoardGame:3 Sentries"] do
      combat = combat("ironclad", ["BGStrike_R"], encounter)

      state =
        Enum.reduce(combat.enemy_order, combat.state, fn id, state ->
          change = PowerChange.new(:apply_power, id, Power.new("fixture", []), count(1))
          {state, _} = PowerChange.resolve(state, change)
          state
        end)

      frame = Position.frame(%{combat | state: state})
      {action, preview} = play_preview(frame)
      prepared = encode(frame, action, preview)
      powers = Enum.filter(prepared.entities, &(Enum.at(&1.fields, 5) == 1.0))

      for {id, index} <- Enum.with_index(frame.observation.enemy_order.items) do
        owned = frame.observation.state.powers[id]
        assert owned && map_size(owned.multiplicities) > 0
        fields = Enum.at(prepared.entities, Enum.at(prepared.actors, index + 1)).fields
        assert Enum.take(fields, -2) == [1.0, index / 8]
        assert Enum.any?(powers, &(Enum.take(&1.fields, -2) == [1.0, index / 8]))
      end
    end
  end

  test "choose_cards splits selected cards and remaining candidates into distinct normalized channels" do
    combat = combat("ironclad", ["BGStrike_R", "BGDefend_R", "BGBash"])
    spec = ChooseCards.new(combat.player, :hand, count(2), count(2), Program.sequence([]))
    {state, _} = Choices.suspend(combat.state, spec)
    frame = Position.frame(%{combat | state: state})

    {reference, preview} =
      Enum.find(
        Enum.zip(frame.actions, frame.previews),
        fn {action, _} -> match?({:choose_cards, [_, _]}, action) end
      )

    assert %{actions: [%{joins: [selected, %{}, candidates]}]} = encode(frame, reference, preview)
    assert Map.values(selected) == [0.5, 0.5]
    assert Map.values(candidates) == [1.0]
    assert MapSet.disjoint?(MapSet.new(Map.keys(selected)), MapSet.new(Map.keys(candidates)))
  end

  test "X-cost has a presence bit and a scaled energy amount" do
    frame = "ironclad" |> combat(["BGWhirlwind"]) |> Position.frame()
    {{:play, play} = action, preview} = play_preview(frame)
    assert is_integer(play.x_energy)
    assert %{actions: [%{scalars: scalars}]} = encode(frame, action, preview)
    assert Enum.slice(scalars, 8, 3) == [1.0, 1.0, play.x_energy / 6]
  end

  test "choose_option and reaction preserve the selected mechanics in action_source" do
    combat = combat("ironclad", ["BGDefend_R"])
    gain_block = Effect.gain_block(combat.player, Quantity.literal(:block, 2))

    choice =
      ChooseOption.new(combat.player, [
        gain_block,
        Effect.heal(combat.player, Quantity.literal(:hp, 1))
      ])

    {state, _} = Choices.suspend(combat.state, choice)
    frame = Position.frame(%{combat | state: state})
    assert_source(frame, :choose_option)

    state = Reactions.register(combat.state, "end", Trigger.new(:turn_end, gain_block))
    frame = %{combat | state: state} |> Position.step(:end_turn) |> Position.frame()
    assert_source(frame, :reaction)
  end

  defp assert_source(frame, kind) do
    {action, preview} =
      Enum.find(
        Enum.zip(frame.actions, frame.previews),
        fn {action, _} -> is_tuple(action) and elem(action, 0) == kind end
      )

    assert %{actions: [%{tokens: tokens}]} = encode(frame, action, preview)
    assert Enum.any?(tokens, &match?({{:field, :action_source}, _, _, _}, &1))
    refute Enum.any?(tokens, &match?({{:field, :slot}, _, _, _}, &1))
  end

  defp count(n), do: Quantity.literal(:count, n)

  defp play_preview(frame) do
    Enum.find(Enum.zip(frame.actions, frame.previews), fn {action, _} ->
      match?({:play, _}, action)
    end)
  end

  defp encode(frame, action, preview),
    do: Encoder.prepare_tactical_frame(frame.observation, [action], [preview])

  defp combat(character, cards, encounter \\ "BGCultist") do
    {combat, _} =
      Scenario.build(
        %{
          "mode" => "combat",
          "character" => character,
          "encounter" => encounter,
          "start" => "play",
          "cards" => cards,
          "relics" => []
        },
        42
      )

    combat
  end
end
