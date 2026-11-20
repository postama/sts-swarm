defmodule Spire.BludgeonTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards.Bludgeon

  test "96 Python plays verify printed magnitudes, modifiers, payment and physical cleanup" do
    assert Spire.CatalogFixture.verify(Bludgeon, "bludgeon") == 96
  end

  test "cost is required up front and overkill reports bounded HP loss plus token cleanup" do
    for {c, damage} <- [{Bludgeon.base(), 7}, {Bludgeon.upgraded(), 10}] do
      catalog = Catalog.new(Bludgeon.definitions(), %{"copy" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 4, 40, block: 2, strength: 2, weak: 1, vulnerable: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy", "e")
      refute action in CardPlay.legal_actions(initial, catalog, "p")
      assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
      ready = State.put_actor(initial, "p", %{State.actor!(initial, "p") | energy: 3})
      {done, trace} = CardPlay.play(ready, catalog, "p", action)
      hit = Enum.find(trace, &(&1.op == :hit))

      assert {hit.base_amount, hit.amount, hit.block_consumed, hit.hp_lost} ==
               {damage, damage * 2, 2, 4}

      assert hit.tokens_cleared == %{block: 0, strength: 2, weak: 1, vulnerable: 2}
      assert State.actor!(done, "p").energy == 0
      assert State.outcome(done) == :won
      assert State.zones!(done, "p").discard == ["copy"]

      assert CardPlay.preview(ready, catalog, "p", action) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "a fully blocked hit still consumes attack-level Weak and Vulnerable once" do
    for {c, damage} <- [{Bludgeon.base(), 7}, {Bludgeon.upgraded(), 10}] do
      catalog = Catalog.new(Bludgeon.definitions(), %{"copy" => c.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3, weak: 1),
          "e" => Actor.new(:enemy, 40, 40, block: 100, weak: 1, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.block_consumed, hit.hp_lost} == {damage, 0}
      assert State.actor!(next, "e").block == 100 - damage
      assert State.actor!(next, "e").vulnerable == 0
      assert State.actor!(next, "e").weak == 1
      assert State.actor!(next, "p").weak == 0
    end
  end
end
