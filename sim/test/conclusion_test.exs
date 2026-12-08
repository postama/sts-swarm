defmodule Spire.ConclusionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.Conclusion

  @fixtures __DIR__
            |> Path.join("fixtures/conclusion_power.json")
            |> File.read!()
            |> :json.decode()

  defp snapshot(state, catalog, expected) do
    assert (get_in(state.powers, ["p", "BGConclusionPower", :stacks]) || 0) == expected["stacks"]
    assert State.actor!(state, "p").energy == expected["energy"]

    assert Enum.map(CardPlay.legal_actions(state, catalog, "p"), & &1.copy) ==
             expected["playable"]

    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "12 actual Python Conclusion sequences agree on cap, removal, blocked plays and end-turn release" do
    power = Conclusion.definition()
    assert Powers.fetch!(power.key) == power
    assert power.max_stacks == 1
    assert power.restriction == Spire.PowerRestriction.block_card_play()
    assert power.duration == :end_turn
    assert Power.mechanics(%{power | key: "renamed"}) == Power.mechanics(power)

    cards =
      for {key, cost} <- [{"free", 0}, {"paid", 1}],
          do:
            Card.new(key, Quantity.literal(:energy, cost), :skill, Program.sequence([]),
              retain: true
            )

    catalog = Catalog.new(cards, %{"free" => "free", "paid" => "paid"})

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 20, 20)},
          42
        )
        |> State.put_zones("p", Zones.new(hand: ["free", "paid"]))

      apply = fn count ->
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, count))
      end

      {state, _} =
        Program.run(
          state,
          Program.sequence([apply.(example["initial"]), apply.(example["addition"])])
        )

      snapshot(state, catalog, example["applied"])

      {state, _} =
        Program.run(
          state,
          PowerChange.new(
            :remove_power,
            "p",
            power,
            Quantity.literal(:count, if(example["removal"], do: 1, else: 0))
          )
        )

      snapshot(state, catalog, example["removed"])

      state =
        Reactions.register(
          state,
          "boundary",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      state = %{state | die: %Die{initial: 3, face: 3, locked: true}}

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1
        )

      {done, _} = Combat.step(combat, :end_turn)
      assert Codec.decode_combat(Codec.encode_combat(done)) == done
      state = %{done.state | reactions: %{done.state.reactions | pending: []}}
      snapshot(state, catalog, example["ended"])
      assert State.zones!(state, "p").hand == ["free", "paid"]
      assert State.zones!(state, "p").retained == ["free", "paid"]
    end
  end
end
