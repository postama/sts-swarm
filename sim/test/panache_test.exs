defmodule Spire.PanacheTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card and 144 row callbacks cover empty/nonempty hands, shields, and modifiers" do
    assert Spire.CatalogFixture.verify(Cards.Panache, "panache_card") == 16

    assert Spire.RowPowerFixture.verify(Powers.Panache.definition(), "panache_power", :turn_end) ==
             144

    assert Powers.fetch!("BGPanachePower") == Powers.Panache.definition()
    for card <- Cards.Panache.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  defp build do
    catalog = Catalog.new(Cards.definitions(), %{"dazed" => "BGDazed"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["dazed"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Panache.definition(),
          Quantity.literal(:count, 3)
        )
      )

    Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
      phase: :play,
      turn: 1,
      hand_size: 1
    )
  end

  defp reaction(combat, power?) do
    Enum.find(combat.state.reactions.pending, fn r ->
      String.starts_with?(r.trigger, "@power/") == power?
    end).id
  end

  test "chosen end-turn order checks the condition when Panache resolves" do
    {ending, _} = Combat.step(build(), :end_turn)
    assert length(Reactions.available(ending.state)) == 2
    {early, _} = Combat.step(ending, {:reaction, reaction(ending, true)})
    assert early.state.pending_choice == nil
    assert State.actor!(early.state, "e").hp == 100
    {next_turn, _} = Combat.step(early, {:reaction, reaction(early, false)})
    assert State.actor!(next_turn.state, "e").hp == 100
    assert State.zones!(next_turn.state, "p").supply == ["dazed"]

    {empty, _} = Combat.step(ending, {:reaction, reaction(ending, false)})
    assert State.zones!(empty.state, "p").hand == []
    {waiting, _} = Combat.step(empty, {:reaction, reaction(empty, true)})
    assert Choices.available(waiting.state) == ["e"]
    {damaged, _} = Combat.step(waiting, {:choose_enemy, "e"})
    assert State.actor!(damaged.state, "e").hp == 97
    assert damaged.phase == :play
  end

  test "zero-cost physical copies combine damage and leave no hand copies after play" do
    catalog = Catalog.new(Cards.definitions(), %{"a" => "BGPanache", "b" => "BGPanache+"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {one, _} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    {ready, _} = CardPlay.play(one, catalog, "p", Action.play_card("b"))
    assert ready.powers["p"]["BGPanachePower"].stacks == 8
    assert State.zones!(ready, "p").hand == []
    assert State.zones!(ready, "p").powers == ["a", "b"]
    assert State.actor!(ready, "p").energy == 0
  end
end
