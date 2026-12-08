defmodule Spire.ScrawlTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Scrawl

  test "16 Python plays compare Scrawl's fixed draw, costs, short supply, reshuffles and Exhaust" do
    assert Spire.CatalogFixture.verify(Scrawl, "scrawl") == 16
  end

  test "the cost upgrade still draws five into a large hand before the Exhaust draw" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    held = Enum.map(1..8, &("held-" <> Integer.to_string(&1)))
    draw = ["a", "b", "c", "d", "e", "f"]

    for {key, cost} <- [{"BGScrawl", 1}, {"BGScrawl+", 0}] do
      catalog =
        Catalog.new(
          Cards.definitions() ++ [idle],
          Map.new(held ++ draw, &{&1, "idle"})
          |> Map.merge(%{"dark" => "BGDark Embrace", "scrawl" => key})
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "scrawl" | held], draw: draw, known_top: Enum.reverse(draw))
        )

      {initial, _} = CardPlay.play(initial, catalog, "p", Action.play_card("dark"))

      assert Action.play_card("scrawl") in CardPlay.legal_actions(initial, catalog, "p") ==
               (cost == 0)

      initial = State.put_actor(initial, "p", %{State.actor!(initial, "p") | energy: cost})
      {queued, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("scrawl"))
      assert State.actor!(queued, "p").energy == 0
      assert State.zones!(queued, "p").hand == held ++ ["f", "e", "d", "c", "b"]
      assert State.zones!(queued, "p").exhaust == ["scrawl"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("scrawl")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      [id] = Reactions.available(queued)
      {done, _} = Reactions.resolve(queued, id)
      assert State.zones!(done, "p").hand == held ++ ["f", "e", "d", "c", "b", "a"]
    end
  end
end
