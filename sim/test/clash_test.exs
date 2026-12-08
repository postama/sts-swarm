defmodule Spire.ClashTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Choices, Program, Quantity, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Clash

  test "128 Python plays verify every other-hand kind, affordability and modified hits" do
    assert Spire.HandAttackFixture.verify(Clash, "clash") == 128
  end

  test "Survivor's completion removes the Skill blocker before Clash becomes legal at zero Energy" do
    attack = Card.new("attack", Quantity.literal(:energy, 0), :attack, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [attack], %{
        "survivor" => "BGSurvivor",
        "clash" => "BGClash",
        "other" => "attack"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new(hand: ["survivor", "clash", "other"]))

    refute Action.play_card("clash", "e") in CardPlay.legal_actions(state, catalog, "p")
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("survivor"))
    {ready, _} = Choices.resolve(waiting, ["other"])
    assert State.actor!(ready, "p").energy == 0
    assert Action.play_card("clash", "e") in CardPlay.legal_actions(ready, catalog, "p")
    {done, _} = CardPlay.play(ready, catalog, "p", Action.play_card("clash", "e"))
    assert State.actor!(done, "e").hp == 17
    assert State.zones!(done, "p").discard == ["other", "survivor", "clash"]
  end
end
