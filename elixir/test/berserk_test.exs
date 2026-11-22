defmodule Spire.BerserkTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.Berserk

  test "36 callback cases verify every row/Boss choice and ordinary damage independent of hit tokens" do
    power = Powers.Berserk.definition()
    assert Powers.fetch!(power.key) == power
    assert Spire.RowPowerFixture.verify(power, "berserk_power", :card_exhausted) == 36
  end

  test "16 card plays verify persistent physical placement and base/upgrade stack grants" do
    assert Spire.CatalogFixture.verify(Berserk, "berserk_card") == 16
    for c <- Berserk.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "Fiend Fire finishes grouped hits and self-Exhaust before three fresh Berserk row choices" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "base" => "BGBerserk",
        "up" => "BGBerserk+",
        "fire" => "BGFiend Fire",
        "a" => "idle",
        "b" => "idle"
      })

    actors =
      Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 100, 100, vulnerable: 1)})
      |> Map.put("p", Actor.new(:player, 10, 10, energy: 6, strength: 2, weak: 1))

    initial =
      State.new(actors)
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "fire", "a", "b"]))
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 1)
      |> EnemyLayout.put_boss("e3")

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("fire", "e0"))
    assert State.actor!(queued, "e0").hp == 94
    assert State.actor!(queued, "e0").vulnerable == 0
    assert State.actor!(queued, "p").weak == 0
    assert State.zones!(queued, "p").exhaust == ["a", "b", "fire"]
    assert length(queued.reactions.pending) == 3
    assert length(Reactions.available(queued)) == 2

    done =
      Enum.reduce(["e0", "e2", "e2"], queued, fn target, state ->
        [id | _] = Reactions.available(state)
        {waiting, _} = Reactions.resolve(state, id, combat: true, catalog: catalog)
        assert Choices.available(waiting) == ["e0", "e2"]

        {next, _} =
          Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target, combat: true)

        next
      end)

    assert Enum.map(0..3, &State.actor!(done, "e#{&1}").hp) == [91, 97, 94, 91]
    assert State.actor!(done, "e1").vulnerable == 1
    assert State.actor!(done, "e2").vulnerable == 1
    assert State.zones!(done, "p").powers == ["base", "up"]
  end

  test "queued stack amounts survive later removal and enemy-owner mismatches never trigger" do
    power = Powers.Berserk.definition()

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new())

    {powered, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 2))
      )

    assert Reactions.available(
             Reactions.record(
               powered,
               Event.new(:card_exhausted, "e", Quantity.literal(:count, 1))
             )
           ) == []

    queued =
      Reactions.record(powered, Event.new(:card_exhausted, "p", Quantity.literal(:count, 1)))

    {removed, _} =
      PowerChange.resolve(
        queued,
        PowerChange.new(:remove_power, "p", power, Quantity.literal(:count, 2))
      )

    [id] = Reactions.available(removed)
    {waiting, _} = Reactions.resolve(removed, id, combat: true)
    {done, _} = Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(done, "e").hp == 18
  end
end
