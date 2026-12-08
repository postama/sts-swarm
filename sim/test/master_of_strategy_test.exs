defmodule Spire.MasterOfStrategyTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.MasterOfStrategy

  test "16 Python plays compare base/upgrade draws, reshuffles, blocked draws and Exhaust" do
    assert Spire.CatalogFixture.verify(MasterOfStrategy, "master_of_strategy") == 16
  end

  test "full printed draws finish before the cleanup Exhaust triggers Dark Embrace" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    draw = ["a", "b", "c", "d", "e", "f"]

    for {key, count} <- [{"BGMaster of Strategy", 3}, {"BGMaster of Strategy+", 4}] do
      catalog =
        Catalog.new(
          Cards.definitions() ++ [idle],
          Map.new(draw, &{&1, "idle"})
          |> Map.merge(%{"dark" => "BGDark Embrace", "master" => key})
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "master"], draw: draw, known_top: Enum.reverse(draw))
        )

      {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))
      {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("master"))
      assert State.actor!(queued, "p").energy == 0
      assert State.zones!(queued, "p").hand == Enum.take(Enum.reverse(draw), count)
      assert State.zones!(queued, "p").exhaust == ["master"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("master")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      [id] = Reactions.available(queued)
      {next, _} = Reactions.resolve(queued, id)
      assert State.zones!(next, "p").hand == Enum.take(Enum.reverse(draw), count + 1)
    end
  end
end
