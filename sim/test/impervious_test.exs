defmodule Spire.ImperviousTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Impervious

  test "16 Python plays compare Block, official cap correction, payment and Exhaust" do
    assert Spire.CatalogFixture.verify(Impervious, "impervious") == 16
  end

  test "actual capped Block drives Body Slam after the cleanup-triggered Dark Embrace draw" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for {key, amount} <- [{"BGImpervious", 6}, {"BGImpervious+", 8}], block <- [0, 19] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "dark" => "BGDark Embrace",
          "impervious" => key,
          "slam" => "BGBody Slam",
          "draw" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 5, block: block),
          "e" => Actor.new(:enemy, 50, 50, block: 2)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "impervious", "slam"], draw: ["draw"], known_top: ["draw"])
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("impervious"))
      expected = min(20, block + amount)
      assert State.actor!(queued, "p").block == expected
      assert State.zones!(queued, "p").exhaust == ["impervious"]
      assert State.zones!(queued, "p").hand == ["slam"]

      assert CardPlay.preview(state, catalog, "p", Action.play_card("impervious")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      [id] = Reactions.available(queued)
      {ready, _} = Reactions.resolve(queued, id)
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("slam", "e"))
      assert State.actor!(done, "p").block == expected
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "e").hp == 52 - expected
      hit = Enum.find(trace, &(&1.op == :hit))
      assert {hit.block_consumed, hit.hp_lost} == {2, expected - 2}
    end
  end
end
