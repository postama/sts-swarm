defmodule Spire.DisarmTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Disarm

  test "64 actual Python plays verify capped Weak application, payment and Exhaust" do
    assert Spire.CatalogFixture.verify(Disarm, "disarm") == 64
  end

  test "Feel No Pain waits for Exhaust and Weak protects every hit while consuming once per enemy action" do
    for {card, amount, final_hp} <- [{Disarm.base(), 2, 13}, {Disarm.upgraded(), 3, 15}] do
      catalog =
        Catalog.new(Cards.definitions(), %{"feel" => "BGFeel No Pain", "disarm" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 20, 20, energy: 2, weak: 1),
          "e" => Actor.new(:enemy, 40, 40, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["feel", "disarm"]))

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("disarm", "e"))
      assert State.actor!(queued, "e").weak == amount
      assert State.actor!(queued, "e").vulnerable == 1
      assert State.actor!(queued, "p").weak == 1
      assert State.actor!(queued, "p").block == 0
      assert State.zones!(queued, "p").exhaust == ["disarm"]
      refute Enum.any?(trace, &(&1.op == :hit))

      assert CardPlay.preview(state, catalog, "p", Action.play_card("disarm", "e")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      [id] = Reactions.available(queued)
      {ready, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
      assert State.actor!(ready, "p").block == 1

      enemy =
        Program.hits("e", ["p"], [Quantity.literal(:damage, 2)], Quantity.literal(:count, 2))

      done =
        Enum.reduce(1..3, ready, fn action, current ->
          {next, trace} = Program.run(current, enemy, combat: true)
          hits = Enum.filter(trace, &(&1.op == :hit))
          expected = if action <= amount, do: 1, else: 2
          assert Enum.map(hits, & &1.amount) == [expected, expected]
          assert State.actor!(next, "e").weak == max(0, amount - action)
          next
        end)

      assert State.actor!(done, "p").hp == final_hp
      assert State.actor!(done, "p").weak == 1
      assert State.actor!(done, "e").vulnerable == 1
    end
  end

  test "full Weak cap does not prevent Exhaust and invalid or defeated targets remain illegal" do
    for card <- Disarm.definitions() do
      catalog = Catalog.new(Disarm.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 20, 20, weak: 3),
          "dead" => Actor.new(:enemy, 0, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy", "p") in CardPlay.legal_actions(initial, catalog, "p")
      refute Action.play_card("copy", "dead") in CardPlay.legal_actions(initial, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(initial, catalog, "p", Action.play_card("copy", "dead"))
      end

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("copy", "e"))
      debuff = Enum.find(trace, &(&1.op == :apply_weak))
      assert debuff.change == 0
      assert State.actor!(done, "e").weak == 3
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").exhaust == ["copy"]
    end
  end
end
