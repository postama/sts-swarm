defmodule Spire.FireBreathingTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card and 180 callbacks cover Curses/tagged statuses and chosen-row ordinary damage" do
    assert Spire.CatalogFixture.verify(Cards.FireBreathing, "fire_breathing_card") == 16

    assert Spire.DrawPowerFixture.verify(
             Powers.FireBreathing.definition(),
             "fire_breathing_draws"
           ) == 180

    assert Powers.fetch!("Fire Breathing") == Powers.FireBreathing.definition()
    for card <- Cards.FireBreathing.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "printed draws and cleanup finish before row choices, including combined Evolve reactions" do
    copies = %{
      "base" => "BGFire Breathing",
      "up" => "BGFire Breathing+",
      "evolve" => "BGEvolve",
      "parent" => "BGMaster of Strategy",
      "dazed" => "BGDazed",
      "curse" => "BGClumsy",
      "burn" => "BGBurn",
      "last" => "BGStrike_R"
    }

    catalog = Catalog.new(Cards.definitions(), copies)

    actors =
      Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 100, 100, vulnerable: 1)})
      |> Map.put("p", Actor.new(:player, 10, 10, energy: 3, strength: 8, weak: 1))

    initial =
      State.new(actors)
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["base", "up", "evolve", "parent"],
          draw: ["last", "burn", "curse", "dazed"],
          known_top: ["dazed", "curse", "burn", "last"]
        )
      )
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 1)
      |> EnemyLayout.put_boss("e3")

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {two, _} = CardPlay.play(one, catalog, "p", Action.play_card("up"))
    {ready, _} = CardPlay.play(two, catalog, "p", Action.play_card("evolve"))
    {queued, _} = CardPlay.play(ready, catalog, "p", Action.play_card("parent"))
    assert State.zones!(queued, "p").hand == ["dazed", "curse", "burn"]
    assert State.zones!(queued, "p").exhaust == ["parent"]
    assert Enum.map(0..3, &State.actor!(queued, "e#{&1}").hp) == [100, 100, 100, 100]
    assert length(queued.reactions.pending) == 5
    done = drain(queued, catalog)
    assert Enum.map(0..3, &State.actor!(done, "e#{&1}").hp) == [85, 85, 100, 85]
    assert Enum.all?(0..3, &(State.actor!(done, "e#{&1}").vulnerable == 1))
    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").hand == ["dazed", "curse", "burn", "last"]
    assert State.zones!(done, "p").powers == ["base", "up", "evolve"]
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "a queued draw ability skips its row choice after the last enemy dies" do
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 1, 1)})

    {state, _} =
      Spire.PowerChange.resolve(
        state,
        Spire.PowerChange.new(
          :apply_power,
          "p",
          Powers.FireBreathing.definition(),
          Spire.Quantity.literal(:count, 2)
        )
      )

    event =
      Spire.Event.new(:card_drawn, "p", Spire.Quantity.literal(:count, 1), "curse")
      |> Spire.Event.with_card_definition(Cards.Clumsy.base())

    queued = Reactions.record(state, event)
    [id] = Reactions.available(queued)
    dead = State.put_actor(queued, "e", Actor.new(:enemy, 0, 1))
    {done, trace} = Reactions.resolve(dead, id)
    assert done.pending_choice == nil
    assert Enum.any?(trace, &(&1.op == :reaction_skipped))
  end

  defp drain(state, catalog) do
    cond do
      state.pending_choice ->
        {next, _} = Choices.resolve(state, "e0", catalog: catalog, combat: true)
        drain(next, catalog)

      Reactions.available(state) != [] ->
        [id | _] = Reactions.available(state)
        {next, _} = Reactions.resolve(state, id, catalog: catalog, combat: true)
        drain(next, catalog)

      true ->
        state
    end
  end
end
