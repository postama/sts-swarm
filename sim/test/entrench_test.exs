defmodule Spire.EntrenchTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Entrench

  test "56 Python plays compare live Block scaling, cap corrections and upgrade-dependent Exhaust" do
    assert Spire.CatalogFixture.verify(Entrench, "entrench") == 56
  end

  test "doubling precedes Feel No Pain's cleanup grant and later Body Slam reads the actual capped Block" do
    for {card, exhausts} <- [{Entrench.base(), true}, {Entrench.upgraded(), false}],
        block <- [0, 4, 10, 19] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "feel" => "BGFeel No Pain",
          "entrench" => card.key,
          "slam" => "BGBody Slam+"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2, block: block),
          "e" => Actor.new(:enemy, 100, 100, block: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["feel", "entrench", "slam"]))

      {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("feel"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("entrench"))
      doubled = min(20, 2 * block)
      gain = Enum.find(trace, &(&1.op == :gain_block))
      assert {gain.amount, gain.block_gained} == {block, doubled - block}
      assert State.actor!(queued, "p").block == doubled
      assert length(Reactions.available(queued)) == if(exhausts, do: 1, else: 0)

      assert CardPlay.preview(state, catalog, "p", Action.play_card("entrench")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      ready =
        if exhausts do
          [id] = Reactions.available(queued)
          {next, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
          next
        else
          queued
        end

      expected = min(20, doubled + if(exhausts, do: 1, else: 0))
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("slam", "e"))
      hit = Enum.find(trace, &(&1.op == :hit))

      assert {hit.base_amount, hit.block_consumed, hit.hp_lost} ==
               {expected, min(2, expected), max(0, expected - 2)}

      assert State.actor!(done, "e").hp == 100 - max(0, expected - 2)
      assert State.actor!(done, "p").block == expected
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").exhaust == if(exhausts, do: ["entrench"], else: [])
    end
  end

  test "the upgrade removes Exhaust while both versions still need one Energy" do
    for card <- Entrench.definitions() do
      catalog = Catalog.new(Entrench.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, block: 5),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy")
      refute action in CardPlay.legal_actions(state, catalog, "p")
      assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    end
  end
end
