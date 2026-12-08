defmodule Spire.ConditionalAttackBatchTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards

  alias Spire.Content.BoardGame.Cards.{
    Backstab,
    PerfectedStrike,
    ForeignInfluence,
    Predator,
    DodgeAndRoll
  }

  test "shared Python fixtures verify the five base/upgrade pairs" do
    for {module, name, count} <- [
          {Backstab, "backstab", 192},
          {ForeignInfluence, "foreign_influence", 96},
          {Predator, "predator", 96},
          {DodgeAndRoll, "dodge_and_roll", 16}
        ] do
      assert Spire.CatalogFixture.verify(module, name) == count
      for c <- module.definitions(), do: assert(Cards.fetch!(c.key) == c)
    end

    assert Spire.HandAttackFixture.verify(PerfectedStrike, "perfected_strike") == 128
    for c <- PerfectedStrike.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "Predator's final-enemy hit stops before its draw" do
    for c <- Predator.definitions() do
      catalog = Catalog.new(Cards.definitions(), %{"c" => c.key, "hidden" => "BGStrike_R"})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 1, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"], draw: ["hidden"]))

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("c", "e"))
      assert State.outcome(done) == :won
      assert State.zones!(done, "p").hand == []
      assert State.zones!(done, "p").draw == ["hidden"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("c", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "Dodge and Roll retains separate capped Block gain events" do
    for c <- DodgeAndRoll.definitions() do
      catalog = Catalog.new(DodgeAndRoll.definitions(), %{"c" => c.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 19),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("c"))
      grants = Enum.filter(trace, &(&1.op == :gain_block))
      assert length(grants) == if(c.key == "BGDodgeAndRoll", do: 2, else: 3)

      assert Enum.map(grants, & &1.block_gained) ==
               if(c.key == "BGDodgeAndRoll", do: [1, 0], else: [1, 0, 0])

      assert State.actor!(done, "p").block == 20
    end
  end
end
