defmodule Spire.DarkShacklesTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "384 actual Python plays verify attacker counts, zero hits, deaths, Dexterity, cap and Exhaust" do
    assert Spire.IntentFixture.verify("dark_shackles", Cards.DarkShackles) == 384
    for card <- Cards.DarkShackles.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "three attackers give three separate card Block facts and deferred Juggernaut reactions" do
    catalog = Catalog.new(Cards.DarkShackles.definitions(), %{"card" => "BGDarkShackles"})

    actors =
      Map.new(["a", "b", "c"], &{&1, Actor.new(:enemy, 100, 100)})
      |> Map.put("p", Actor.new(:player, 10, 10))

    state =
      State.new(actors)
      |> State.put_zones("p", Zones.new(hand: ["card"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Dexterity.definition(),
          Quantity.literal(:count, 2)
        )
      )

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Juggernaut.definition(),
          Quantity.literal(:count, 1)
        )
      )

    rules =
      Map.new(["a", "b", "c"], &{&1, Program.hits(&1, ["p"], [Quantity.literal(:damage, 0)])})

    combat = Combat.new(state, catalog, "p", ["a", "b", "c"], rules, phase: :play, turn: 1)
    {done, trace} = CardPlay.play(combat.state, catalog, "p", Action.play_card("card"))
    assert State.actor!(done, "p").block == 12
    assert Enum.count(trace, &(&1.op == :gain_block)) == 3
    assert length(done.reactions.pending) == 3
    assert State.zones!(done, "p").exhaust == ["card"]
    assert Enum.all?(["a", "b", "c"], &(State.actor!(done, &1).hp == 100))
  end
end
