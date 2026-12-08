defmodule Spire.RowCardBatchTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Choices, EnemyLayout, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{Cleave, Consecrate, DieDieDie, GrandFinale, Shockwave}

  test "shared row fixtures verify every choice, Boss inclusion, modifiers and legality" do
    for {module, name, count} <- [
          {Cleave, "cleave", 288},
          {Consecrate, "consecrate", 288},
          {DieDieDie, "die_die_die", 288},
          {GrandFinale, "grand_finale", 576},
          {Shockwave, "shockwave", 288}
        ] do
      assert Spire.RowCardFixture.verify(module, name) == count
      for c <- module.definitions(), do: assert(Cards.fetch!(c.key) == c)
    end
  end

  test "Shockwave binds one row for both ordered debuffs and respects independent token caps" do
    for c <- Shockwave.definitions() do
      catalog = Catalog.new(Shockwave.definitions(), %{"copy" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "a" => Actor.new(:enemy, 20, 20, weak: 2, vulnerable: 3),
          "b" => Actor.new(:enemy, 20, 20),
          "boss" => Actor.new(:enemy, 20, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> EnemyLayout.put_row("b", 1)
        |> EnemyLayout.put_boss("boss")

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      {done, trace} = Choices.resolve(waiting, "a", combat: true)
      assert State.actor!(done, "a").weak == 3
      assert State.actor!(done, "a").vulnerable == 3
      assert State.actor!(done, "b").weak == 0
      assert State.actor!(done, "b").vulnerable == 0
      assert State.actor!(done, "boss").weak == if(c.key == "BGShockwave", do: 1, else: 2)
      assert State.actor!(done, "boss").vulnerable == 1
      assert State.zones!(done, "p").exhaust == ["copy"]
      ops = Enum.map(trace, & &1.op)

      assert Enum.find_index(ops, &(&1 == :apply_vulnerable)) <
               Enum.find_index(ops, &(&1 == :apply_weak))
    end
  end
end
