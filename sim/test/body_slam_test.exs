defmodule Spire.BodySlamTest do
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
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.BodySlam

  test "384 Python plays compare Block-derived damage, Strength, status tokens and costs" do
    assert Spire.CatalogFixture.verify(BodySlam, "body_slam") == 384
  end

  test "Shrug It Off increases later Body Slam damage; damage consuming Block changes the next copy" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "shrug" => "BGShrug It Off",
        "first" => "BGBody Slam+",
        "second" => "BGBody Slam+",
        "draw" => "idle"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1, block: 3, strength: 2, weak: 1),
        "e" => Actor.new(:enemy, 20, 20, block: 2, vulnerable: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["shrug", "first", "second"], draw: ["draw"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("shrug"))
    {first, trace} = CardPlay.play(state, catalog, "p", Action.play_card("first", "e"))
    assert {State.actor!(first, "p").block, State.actor!(first, "e").hp} == {5, 15}
    hit = Enum.find(trace, &(&1.op == :hit))
    assert {hit.base_amount, hit.strength_bonus, hit.block_consumed, hit.hp_lost} == {5, 2, 2, 5}
    {state, _} = Resolver.resolve(first, Effect.damage("p", Quantity.literal(:damage, 2)))
    {second, _} = CardPlay.play(state, catalog, "p", Action.play_card("second", "e"))
    assert {State.actor!(second, "p").block, State.actor!(second, "e").hp} == {3, 10}
  end
end
