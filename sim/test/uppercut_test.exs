defmodule Spire.UppercutTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Uppercut
  @fixtures __DIR__ |> Path.join("fixtures/uppercut.json") |> File.read!() |> :json.decode()
  test "288 Python plays compare hit-before-debuff order and existing Weak/Vulnerable stacks" do
    assert Spire.CatalogFixture.verify(Uppercut, "uppercut") == 288
  end

  test "new Vulnerable affects the later Clash rather than Uppercut's own hit" do
    for {key, vulnerable} <- [{"BGUppercut", 1}, {"BGUppercut+", 2}] do
      catalog = Catalog.new(Cards.definitions(), %{"uppercut" => key, "clash" => "BGClash"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["uppercut", "clash"]))

      {ready, trace} = CardPlay.play(state, catalog, "p", Action.play_card("uppercut", "e"))
      assert State.actor!(ready, "e").hp == 17
      assert State.actor!(ready, "e").vulnerable == vulnerable
      assert State.actor!(ready, "e").weak == 1
      operations = Enum.map(trace, & &1.op)
      hit = Enum.find_index(operations, &(&1 == :hit))
      vuln = Enum.find_index(operations, &(&1 == :apply_vulnerable))
      weak = Enum.find_index(operations, &(&1 == :apply_weak))
      assert hit < vuln and vuln < weak
      {done, _} = CardPlay.play(ready, catalog, "p", Action.play_card("clash", "e"))
      assert State.actor!(done, "e").hp == 11
      assert State.actor!(done, "e").vulnerable == vulnerable - 1
      assert State.actor!(done, "e").weak == 1
    end
  end

  test "defeat clears old tokens and prevents both later debuffs, even when another enemy survives" do
    for c <- Uppercut.definitions(), other <- [false, true] do
      catalog = Catalog.new(Uppercut.definitions(), %{"copy" => c.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 1, 10, weak: 2, vulnerable: 2)
      }

      actors = if other, do: Map.put(actors, "other", Actor.new(:enemy, 10, 10)), else: actors
      state = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy"]))
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert {State.actor!(done, "e").weak, State.actor!(done, "e").vulnerable} == {0, 0}
      assert State.zones!(done, "p").discard == ["copy"]
      raw = Enum.find(@fixtures["terminal_examples"], &(&1["key"] == c.key))
      assert raw["python_weak"] == 1
      assert raw["python_vulnerable"] > 0
    end
  end
end
