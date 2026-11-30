defmodule Spire.EncounterCatalogTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Catalog, Codec, Combat, Encounter, EnemyLayout, RNG, State, Zones}
  alias Spire.Content.BoardGame.Encounters
  alias Spire.Content.BoardGame.Cards.{Burn, Dazed, Slimed, VoidCard}

  @inventory Path.join(__DIR__, "../../docs/port/python_inventory.json")
             |> File.read!()
             |> :json.decode()
  @fixtures Path.join(__DIR__, "fixtures/encounter_catalog.json")
            |> File.read!()
            |> :json.decode()

  test "all 64 encounters and 252 Ascension combinations match the frozen keys and source data" do
    assert Encounters.keys() == @inventory["catalog"]["encounters"]

    combinations =
      for %{"key" => key, "ascension" => level} <- @inventory["generated_encounters"],
          do: {key, level}

    assert Encounters.generated_combinations() == combinations
    assert for([key, level, _] <- @fixtures["generated"], do: {key, level}) == combinations

    for {key, expected} <- @fixtures["base"] do
      assert projection(Encounters.fetch!(key)) == expected
    end

    for [key, level, expected] <- @fixtures["generated"] do
      assert projection(Encounters.fetch!(key, level)) == expected
    end

    assert Map.new(Encounters.pools(), fn {key, pool} -> {key, pool.variants} end) ==
             @fixtures["pools"]
  end

  test "all Powers referenced by Python enemy definitions are registered natively" do
    native = Spire.Content.BoardGame.Powers.all()
    assert length(@fixtures["enemy_powers"]) == 31
    for key <- @fixtures["enemy_powers"], do: assert(Map.has_key?(native, key), key)
  end

  test "pool choices carry into the next encounter and materialize native combat" do
    key = "BoardGame:Easy Small Slimes"
    rng = RNG.new(17)
    {draw_order, _} = RNG.shuffle(rng, Encounters.pools()["BGExordium.summonAcidSlime"].variants)
    [first, second | _] = draw_order

    {first_lineup, remaining, next_rng} = Encounters.prepare(key, 0, %{}, rng)
    {second_lineup, _, ^next_rng} = Encounters.prepare(key, 0, remaining, next_rng)

    assert Enum.map(first_lineup.members, fn {enemy, _} -> enemy.key end) == [
             "BGSpikeSlime_S",
             first
           ]

    assert Enum.map(second_lineup.members, fn {enemy, _} -> enemy.key end) == [
             "BGSpikeSlime_S",
             second
           ]

    initial =
      State.new(%{"p" => Actor.new(:player, 20, 20)}, 4)
      |> State.put_zones("p", Zones.new())

    catalog = Catalog.new([], %{})

    combat = Encounter.combat(first_lineup, initial, catalog, "p")
    {combat, _} = Combat.start(combat)
    assert EnemyLayout.members(combat.state, 0) == ["@enemy/0", "@enemy/1"]
    assert :end_turn in Combat.legal_actions(combat)
  end

  test "every frozen lineup starts and takes its first enemy round after worker exchange" do
    variants =
      Enum.map(@inventory["catalog"]["encounters"], &{&1, 0}) ++
        Encounters.generated_combinations()

    assert length(variants) == 316
    {initial, catalog} = supplied_player()

    for {key, ascension} <- variants do
      lineup = Encounters.fetch!(key, ascension)
      {encounter, _, _} = Encounters.prepare(key, ascension, %{}, RNG.new(42))
      first = Encounter.combat(encounter, initial, catalog, "p", hand_size: 1)
      assert first.state.enemy_layout.boss == if(lineup.boss, do: "@enemy/#{lineup.boss}")
      assert Codec.decode_combat(Codec.encode_combat(first)) == first

      {started, _} = Combat.start(first)
      ready = settle_round(started)
      assert :end_turn in Combat.legal_actions(ready), inspect({key, ascension})

      {finished, _} =
        ready |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.step(:end_turn)

      finished = settle_round(finished)
      assert finished.turn == 2, inspect({key, ascension})
      assert :end_turn in Combat.legal_actions(finished), inspect({key, ascension})
    end
  end

  test "the Awakened One occupies the Boss slot after its two Cultists" do
    assert Encounters.fetch!("BoardGame:Awakened One", 0).boss == 2
    assert Encounters.fetch!("BoardGame:Awakened One", 10).boss == 2
  end

  test "Shelled Parasite's turn two watcher resolves before the attacking Fungi Beast" do
    {encounter, _, _} =
      Encounters.prepare("BoardGame:A7 Shelled Parasite and Fungi Beast", 7, %{}, RNG.new(0))

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30)}, 0) |> State.put_zones("p", Zones.new())

    {combat, _} =
      encounter |> Encounter.combat(state, Catalog.new([], %{}), "p") |> Combat.start()

    {second, _} = Combat.step(combat, :end_turn)
    assert second.state.die.face == 3
    assert State.actor!(second.state, "p").hp == 25

    {waiting, _} = Combat.step(second, :end_turn)
    assert [{:reaction, reaction}] = Combat.legal_actions(waiting)
    waiting = waiting |> Spire.Codec.encode_combat() |> Spire.Codec.decode_combat()
    {third, _} = Combat.step(waiting, {:reaction, reaction})
    assert %{hp: 19, vulnerable: 0} = State.actor!(third.state, "p")
  end

  defp projection(lineup) do
    %{
      "slots" => Enum.map(lineup.slots, fn {key, row, pool} -> [key, row, pool || :null] end),
      "reward" =>
        Map.new(Map.from_struct(lineup.reward), fn {field, value} ->
          {Atom.to_string(field), value}
        end)
    }
  end

  defp supplied_player do
    cards = [Dazed.base(), Burn.base(), Slimed.base(), VoidCard.base()]
    copies = for card <- cards, index <- 1..20, into: %{}, do: {"#{card.key}/#{index}", card.key}

    state = State.new(%{"p" => Actor.new(:player, 1000, 1000)}, 42)
    state = State.put_zones(state, "p", Zones.new(supply: Enum.sort(Map.keys(copies))))
    {state, Catalog.new(cards, copies)}
  end

  defp settle_round(combat) do
    case Combat.legal_actions(combat) do
      [{kind, _} = action | _] when kind in [:reaction, :discard, :face_row] ->
        {next, _} = Combat.step(combat, action)
        settle_round(next)

      _ ->
        combat
    end
  end
end
