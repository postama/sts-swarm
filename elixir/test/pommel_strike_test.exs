defmodule Spire.PommelStrikeTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, State, Zones}
  alias Spire.Content.BoardGame.Cards.PommelStrike

  test "96 Python catalog plays verify hit modifiers, draw counts and reshuffles" do
    assert Spire.CatalogFixture.verify(PommelStrike, "pommel_strike") == 96
  end

  test "killing the last enemy ends combat before drawing, and blocked draws do not reveal cards" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(PommelStrike.definitions() ++ [idle], %{
        "copy" => "BGPommel Strike+",
        "hidden" => "idle"
      })

    for {enemy_hp, blocked} <- [{1, false}, {10, true}] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, enemy_hp, 10)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["copy"], draw: ["hidden"], draw_blocked: blocked)
        )

      action = Action.play_card("copy", "e")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.zones!(next, "p").draw == ["hidden"]
      assert State.zones!(next, "p").hand == []
      assert State.zones!(next, "p").discard == ["copy"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      if enemy_hp == 1, do: assert(State.outcome(next) == :won)
    end
  end
end
