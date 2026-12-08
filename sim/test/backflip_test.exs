defmodule Spire.BackflipTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, State, Zones}
  alias Spire.Content.BoardGame.Cards.Backflip

  test "16 Python plays verify Block before draw, reshuffles, blocked draws and the official cap" do
    assert Spire.CatalogFixture.verify(Backflip, "backflip") == 16
  end

  test "large hands draw both cards; previews gain capped Block before stopping at an unknown draw" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    hand = Enum.map(1..11, &("held-" <> Integer.to_string(&1)))

    for c <- Backflip.definitions(), known <- [[], ["b", "a"]] do
      catalog =
        Catalog.new(
          Backflip.definitions() ++ [idle],
          Map.new(hand ++ ["a", "b"], &{&1, "idle"}) |> Map.put("copy", c.key)
        )

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 19),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy" | hand], draw: ["a", "b"], known_top: known)
        )

      action = Action.play_card("copy")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.zones!(next, "p").hand == hand ++ ["b", "a"]
      assert State.actor!(next, "p").block == 20
      preview = CardPlay.preview(initial, catalog, "p", action)

      if known == [] do
        assert preview.status == :requires_chance
        assert preview.observation.actors["p"].block == 20
        assert preview.observation.zones["p"].hand == hand
        assert preview.observation.zones["p"].playing == ["copy"]
      else
        assert preview == %{observation: State.observe(next), trace: trace}
      end
    end
  end
end
