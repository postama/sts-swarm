defmodule Spire.DashTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards.Dash
  @fixtures __DIR__ |> Path.join("fixtures/dash.json") |> File.read!() |> :json.decode()

  test "96 Python plays verify damage then Block, costs and attack modifiers" do
    assert Spire.CatalogFixture.verify(Dash, "dash") == 96
  end

  test "only killing the last enemy skips later Block; other surviving enemies keep the program running" do
    for c <- Dash.definitions(),
        {hp, other, block} <- [{1, false, 19}, {1, true, 20}, {10, false, 20}] do
      catalog = Catalog.new(Dash.definitions(), %{"copy" => c.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, energy: 2, block: 19, weak: 1),
        "e" => Actor.new(:enemy, hp, 10, vulnerable: 1)
      }

      actors = if other, do: Map.put(actors, "other", Actor.new(:enemy, 10, 10)), else: actors
      initial = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy"]))
      action = Action.play_card("copy", "e")
      {next, trace} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(next, "p").block == block
      assert State.actor!(next, "p").energy == 0
      assert State.zones!(next, "p").discard == ["copy"]
      assert Enum.any?(trace, &(&1.op == :gain_block)) == (block == 20)

      assert CardPlay.preview(initial, catalog, "p", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      if hp == 1 and not other do
        assert State.outcome(next) == :won
        raw = Enum.find(@fixtures["terminal_examples"], &(&1["key"] == c.key))
        assert raw["python_block"] > raw["corrected_block"]
        assert raw["enemy_hp"] == 0
      else
        assert State.outcome(next) == :ongoing
      end
    end
  end
end
