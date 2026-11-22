defmodule Spire.EvolveTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Reactions, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual cards and 180 callbacks distinguish tagged statuses, Curses, options, and ordinary cards" do
    assert Spire.CatalogFixture.verify(Cards.Evolve, "evolve_card") == 16
    assert Spire.DrawPowerFixture.verify(Powers.Evolve.definition(), "evolve_draws") == 180
    assert Powers.fetch!("Evolve") == Powers.Evolve.definition()
    for card <- Cards.Evolve.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "stacked physical copies wait until printed draws and parent Exhaust finish" do
    copies = %{
      "base" => "BGEvolve",
      "up" => "BGEvolve+",
      "parent" => "BGMaster of Strategy",
      "dazed" => "BGDazed",
      "burn" => "BGBurn",
      "a" => "BGStrike_R",
      "b" => "BGStrike_R",
      "last" => "BGStrike_R"
    }

    catalog = Catalog.new(Cards.definitions(), copies)
    draw = ["last", "b", "burn", "a", "dazed"]

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(hand: ["base", "up", "parent"], draw: draw, known_top: Enum.reverse(draw))
      )

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {ready, _} = CardPlay.play(one, catalog, "p", Action.play_card("up"))
    assert State.zones!(ready, "p").powers == ["base", "up"]
    {queued, _} = CardPlay.play(ready, catalog, "p", Action.play_card("parent"))
    assert State.zones!(queued, "p").hand == ["dazed", "a", "burn"]
    assert State.zones!(queued, "p").exhaust == ["parent"]
    assert length(queued.reactions.pending) == 2
    done = drain(queued, catalog)
    assert State.zones!(done, "p").hand == ["dazed", "a", "burn", "b", "last"]
    assert State.zones!(done, "p").draw == []
    assert State.zones!(done, "p").exhaust == ["parent"]
    assert done.powers["p"]["Evolve"].stacks == 2
    assert State.actor!(done, "p").energy == 0
  end

  test "an additional eligible draw queues a further draw without replaying either Status" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "evolve" => "BGEvolve",
        "finesse" => "BGFinesse",
        "dazed" => "BGDazed",
        "burn" => "BGBurn",
        "last" => "BGStrike_R"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["evolve", "finesse"],
          draw: ["last", "burn", "dazed"],
          known_top: ["dazed", "burn", "last"]
        )
      )

    {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("evolve"))
    {queued, _} = CardPlay.play(ready, catalog, "p", Action.play_card("finesse"))
    done = drain(queued, catalog)
    assert State.zones!(done, "p").hand == ["dazed", "burn", "last"]
    assert State.zones!(done, "p").exhaust == ["finesse"]
    assert State.actor!(done, "p").block == 1
    assert State.actor!(done, "p").hp == 10
  end

  defp drain(state, catalog) do
    case Reactions.available(state) do
      [] ->
        state

      [id | _] ->
        state
        |> Reactions.resolve(id, catalog: catalog, combat: true)
        |> elem(0)
        |> drain(catalog)
    end
  end
end
