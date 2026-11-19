defmodule Spire.FinesseTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Effect,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Finesse

  test "16 Python plays compare Block-before-draw and the upgrade's removal of Exhaust" do
    assert Spire.CatalogFixture.verify(Finesse, "finesse") == 16
  end

  test "the played copy cannot draw itself; the upgrade becomes recoverable only after cleanup" do
    for c <- Finesse.definitions() do
      catalog = Catalog.new(Finesse.definitions(), %{"copy" => c.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: 19),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert State.zones!(next, "p").hand == []
      assert State.actor!(next, "p").block == 20
      assert Enum.find(trace, &(&1.op == :draw)).drawn == 0
      {drawn, _} = Resolver.resolve(next, Effect.draw("p", Quantity.literal(:count, 1)))

      if c.destination == :discard do
        assert State.zones!(drawn, "p").hand == ["copy"]
        {again, trace} = CardPlay.play(drawn, catalog, "p", Action.play_card("copy"))
        assert Enum.find(trace, &(&1.op == :gain_block)).block_gained == 0
        assert State.actor!(again, "p").energy == 0
        assert State.zones!(again, "p").discard == ["copy"]
      else
        assert State.zones!(drawn, "p").hand == []
        assert State.zones!(drawn, "p").exhaust == ["copy"]
      end
    end
  end

  test "only the base version queues Dark Embrace after its printed draw" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for c <- Finesse.definitions() do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "dark" => "BGDark Embrace",
          "copy" => c.key,
          "a" => "idle",
          "b" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "copy"], draw: ["a", "b"], known_top: ["b", "a"])
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      assert State.zones!(next, "p").hand == ["b"]

      assert CardPlay.preview(state, catalog, "p", Action.play_card("copy")) == %{
               observation: State.observe(next),
               trace: trace
             }

      if c.destination == :exhaust do
        [id] = Reactions.available(next)
        {done, _} = Reactions.resolve(next, id)
        assert State.zones!(done, "p").hand == ["b", "a"]
      else
        assert Reactions.available(next) == []
      end
    end
  end
end
