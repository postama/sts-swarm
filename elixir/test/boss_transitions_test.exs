defmodule Spire.BossTransitionsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Effect,
    Encounter,
    EnemyLayout,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Monsters

  test "the Awakened One reveals its new Boss only at the next round and reads current Powers" do
    enemy = Monsters.fetch!("BGAwakenedOne_a10")
    lineup = Encounter.new("Awakened One", [{enemy, 0}], boss: 0)
    idle = Program.sequence([])
    power = Card.new("held power", Quantity.literal(:energy, 1), :power, idle)
    catalog = Catalog.new([power], %{"first" => power.key, "second" => power.key})

    state =
      State.new(%{"p" => Actor.new(:player, 30, 30)}, 12)
      |> State.put_zones("p", Zones.new(powers: ["first", "second"]))

    combat = Encounter.combat(lineup, state, catalog, "p")
    {started, _} = Combat.start(combat)
    assert PowerChange.sources(started.state, "@enemy/0") |> length() == 2

    {state, _} =
      Program.run(started.state, Effect.damage("@enemy/0", Quantity.literal(:damage, 50)))

    assert PowerChange.sources(state, "@enemy/0") == []
    assert State.outcome(state) == :ongoing
    assert state.summons == %{}
    waiting = %{started | state: state} |> Codec.encode_combat() |> Codec.decode_combat()

    assert %{status: :requires_chance, blocked_effect: %{roster: []}} =
             Combat.preview(waiting, :end_turn)

    {arrived, _} = Combat.step(waiting, :end_turn)

    assert arrived.turn == 2
    assert arrived.state.enemy_layout.boss == "@summon/1"
    assert EnemyLayout.members(arrived.state, 1) == ["@summon/1"]
    assert %{hp: 50, strength: 2} = State.actor!(arrived.state, "@summon/1")
    assert State.actor!(arrived.state, "p").hp == 30
    {attacked, _} = Combat.step(arrived, :end_turn)
    assert State.actor!(attacked.state, "p").hp == 22
  end

  test "Slime Boss reserves Large, Acid and Spike summons in order on defeat" do
    for {key, large_strength} <- [{"BGSlimeBoss", 0}, {"BGSlimeBoss_a10", 2}] do
      enemy = Monsters.fetch!(key)
      lineup = Encounter.new("Slime Boss", [{enemy, 0}], boss: 0)

      state =
        State.new(%{"p" => Actor.new(:player, 30, 30)}, 32) |> State.put_zones("p", Zones.new())

      initial = Encounter.combat(lineup, state, Catalog.new([], %{}), "p")
      {started, _} = Combat.start(initial)

      {state, _} =
        Program.run(started.state, Effect.damage("@enemy/0", Quantity.literal(:damage, 40)))

      assert State.outcome(state) == :ongoing
      assert state.summons == %{}
      waiting = %{started | state: state} |> Codec.encode_combat() |> Codec.decode_combat()
      {split, _} = Combat.step(waiting, :end_turn)
      ids = ["@summon/1", "@summon/2", "@summon/3"]
      assert split.turn == 2
      assert split.enemy_order == ["@enemy/0" | ids]
      assert Enum.map(ids, &State.actor!(split.state, &1).hp) == [12, 5, 5]
      assert Enum.map(ids, &State.actor!(split.state, &1).strength) == [large_strength, 0, 0]
      assert Enum.all?(ids, &(split.enemy_tracks[&1].turns_taken == 0))
    end
  end
end
