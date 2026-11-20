defmodule Spire.RuptureTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    CombatStats,
    Effect,
    Quantity,
    Resolver,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Rupture

  test "80 actual Python plays verify cost upgrade, capped Strength, HP loss and physical cleanup" do
    assert Spire.CatalogFixture.verify(Rupture, "rupture") == 80
  end

  test "Strength resolves first even when losing HP through Block is lethal" do
    for {card, cost} <- [{Rupture.base(), 1}, {Rupture.upgraded(), 0}], strength <- [0, 7, 8] do
      catalog = Catalog.new(Rupture.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 1, 10, energy: cost, block: 20, strength: strength),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy")
      assert action in CardPlay.legal_actions(initial, catalog, "p")
      {done, trace} = CardPlay.play(initial, catalog, "p", action)
      printed = Enum.filter(trace, &(&1.op in [:gain_strength, :lose_hp]))
      assert Enum.map(printed, & &1.op) == [:gain_strength, :lose_hp]
      [gain, loss] = printed
      assert gain.change == min(1, 8 - strength)
      assert loss.hp_lost == 1
      assert State.actor!(done, "p").strength == min(8, strength + 1)
      assert State.actor!(done, "p").block == 20
      assert State.actor!(done, "p").hp == 0
      assert State.outcome(done) == :lost
      assert CombatStats.get(done, "p").hp_lost == 1
      assert State.zones!(done, "p").discard == ["copy"]

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "shared HP history discounts Blood for Blood, raises Masterful Stab cost and survives healing" do
    for {card, cost} <- [{Rupture.base(), 1}, {Rupture.upgraded(), 0}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "rupture" => card.key,
          "blood" => "BGBlood for Blood+",
          "stab" => "BGMasterful Stab+"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 4),
          "e" => Actor.new(:enemy, 20, 20, block: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["rupture", "blood", "stab"]))

      refute Action.play_card("blood", "e") in CardPlay.legal_actions(initial, catalog, "p")
      assert Action.play_card("stab", "e") in CardPlay.legal_actions(initial, catalog, "p")
      {hurt, _} = CardPlay.play(initial, catalog, "p", Action.play_card("rupture"))
      assert {State.actor!(hurt, "p").hp, State.actor!(hurt, "p").block} == {9, 4}
      {healed, _} = Resolver.resolve(hurt, Effect.heal("p", Quantity.literal(:hp, 1)))
      assert State.actor!(healed, "p").hp == 10
      assert CombatStats.get(healed, "p").hp_lost == 1
      assert Action.play_card("blood", "e") in CardPlay.legal_actions(healed, catalog, "p")

      assert Action.play_card("stab", "e") in CardPlay.legal_actions(healed, catalog, "p") ==
               (cost == 0)

      {done, trace} = CardPlay.play(healed, catalog, "p", Action.play_card("blood", "e"))
      hit = Enum.find(trace, &(&1.op == :hit))

      assert {hit.base_amount, hit.strength_bonus, hit.block_consumed, hit.hp_lost} ==
               {4, 1, 2, 3}

      assert State.actor!(done, "e").hp == 17
      assert State.actor!(done, "p").energy == 1 - cost
    end
  end
end
