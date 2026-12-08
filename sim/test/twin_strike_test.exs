defmodule Spire.TwinStrikeTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards.TwinStrike

  test "96 catalog plays verify grouped hits across modifiers and Block" do
    assert Spire.CatalogFixture.verify(TwinStrike, "twin_strike") == 96
  end

  test "the printed rulebook example deals four total damage and consumes one Vulnerable token" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "cultist" => Actor.new(:enemy, 5, 5, vulnerable: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"]))

    catalog = Catalog.new(TwinStrike.definitions(), %{"copy" => "BGTwin Strike"})
    {next, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "cultist"))
    assert State.actor!(next, "cultist").hp == 1
    assert State.actor!(next, "cultist").vulnerable == 0
    assert State.actor!(next, "p").energy == 0
  end
end
