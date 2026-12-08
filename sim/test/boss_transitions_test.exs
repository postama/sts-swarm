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

  test "Regrow revives a defeated cohort member at round start only while an ally survives" do
    power = Spire.Content.BoardGame.Powers.Regrow.definition()
    self = Spire.Target.relative(:self)
    setup = PowerChange.new(:apply_power, self, power, Quantity.literal(:count, 1))
    idle = Program.sequence([])

    pattern =
      Spire.EnemyPattern.new(script: [Spire.EnemyMove.new(idle)], setup: setup)

    state =
      State.new(%{
        "p" => Actor.new(:player, 15, 15),
        "a" => Actor.new(:enemy, 8, 8, strength: 2),
        "b" => Actor.new(:enemy, 8, 8),
        "other" => Actor.new(:enemy, 5, 5)
      })
      |> State.put_zones("p", Zones.new())

    initial =
      Combat.new(state, Catalog.new([], %{}), "p", ["a", "b", "other"], %{
        "a" => pattern,
        "b" => pattern,
        "other" => idle
      })

    {started, _} = Combat.start(initial)
    lethal = Quantity.literal(:damage, 8)
    {defeated, _} = Program.run(started.state, Effect.damage("a", lethal))
    assert State.observe(defeated).regrowing == ["a"]
    waiting = %{started | state: defeated} |> Codec.encode_combat() |> Codec.decode_combat()
    {restored, _} = Combat.step(waiting, :end_turn)
    assert %{hp: 4, strength: 0} = State.actor!(restored.state, "a")
    assert restored.enemy_tracks["a"].turns_taken == 0

    {dead, _} = Program.run(restored.state, Effect.damage("a", lethal))
    {dead, _} = Program.run(dead, Effect.damage("b", lethal))
    assert State.observe(dead).regrowing == []
    {later, _} = Combat.step(%{restored | state: dead}, :end_turn)
    assert Enum.map(["a", "b", "other"], &State.actor!(later.state, &1).hp) == [0, 0, 5]
  end

  test "a one-use recovery changes the same enemy's selected action before the next decision" do
    owner = Spire.Target.relative(:self)
    victim = Spire.Target.relative(:target)

    recover =
      Spire.EnemyRecovery.new(Quantity.literal(:hp, 8),
        next_index: 1,
        strength: Quantity.literal(:strength, 1),
        clear: [:vulnerable, :weak]
      )

    phase = Spire.Power.new("phase change", [], max_stacks: 1, enemy_recovery: recover)
    setup = PowerChange.new(:apply_power, owner, phase, Quantity.literal(:count, 1))
    idle = Spire.EnemyMove.new(Program.sequence([]))
    retaliation = Program.hits(owner, [victim], [Quantity.literal(:damage, 3)])

    pattern =
      Spire.EnemyPattern.new(script: [idle, Spire.EnemyMove.new(retaliation)], setup: setup)

    strike = Program.hits(owner, [victim], [Quantity.literal(:damage, 9)])
    card = Card.new("phase hit", Quantity.literal(:energy, 0), :attack, strike, target: :enemy)
    catalog = Catalog.new([card], %{"hit" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 15, 15), "e" => Actor.new(:enemy, 5, 10, weak: 1)})
      |> State.put_zones("p", Zones.new(draw: ["hit"]))

    initial = Combat.new(state, catalog, "p", ["e"], %{"e" => pattern})
    {started, _} = initial |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
    assert Spire.EnemyIntent.hit_count(started.state, "e") == 0
    {recovered, trace} = Combat.step(started, {:play, Spire.Action.play_card("hit", "e")})

    assert Enum.any?(
             trace,
             &match?(%{op: :hit, defeated: false, enemy_recovery: %{restored_hp: 8}}, &1)
           )

    assert Spire.EnemyIntent.hit_count(recovered.state, "e") == 1
    assert %{hp: 8, strength: 1, weak: 0} = State.actor!(recovered.state, "e")
    assert PowerChange.sources(recovered.state, "e") == []
    assert recovered.phase == :play

    {next, _} = Combat.step(recovered, :end_turn)
    assert State.actor!(next.state, "p").hp == 11
    {dead, _} = Program.run(next.state, Effect.lose_hp("e", Quantity.literal(:hp, 8)))
    assert State.outcome(dead) == :won
  end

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
    assert arrived.state.enemy_layout.bosses == ["@summon/1"]
    assert EnemyLayout.members(arrived.state, 1) == ["@summon/1"]
    assert %{hp: 50, strength: 2} = State.actor!(arrived.state, "@summon/1")
    assert State.actor!(arrived.state, "p").hp == 30
    {attacked, _} = Combat.step(arrived, :end_turn)
    assert State.actor!(attacked.state, "p").hp == 22
  end

  test "Slime Boss reserves Large, Acid and Spike summons in order on defeat" do
    for {key, large_strength} <- [{"BGSlimeBoss", 0}, {"BGSlimeBoss_a10", 1}] do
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

  test "The Champ heals 40 HP per player on A0 and 45 HP per player on A10 on first defeat" do
    for {key, expected_heal} <- [{"BGChamp", 40}, {"BGChamp_a10", 45}] do
      enemy = Monsters.fetch!(key)
      lineup = Encounter.new("The Champ", [{enemy, 0}], boss: 0)

      state =
        State.new(%{"p" => Actor.new(:player, 50, 50)}, 1) |> State.put_zones("p", Zones.new())

      initial = Encounter.combat(lineup, state, Catalog.new([], %{}), "p")
      {started, _} = Combat.start(initial)

      {recovered, _} =
        Program.run(started.state, Effect.damage("@enemy/0", Quantity.literal(:damage, 100)))

      assert State.actor!(recovered, "@enemy/0").hp == expected_heal
    end
  end

  test "Corrupt Heart A0 and A11 deal three hits of 2 on Move 3" do
    for key <- ["BGCorruptHeart", "BGCorruptHeart_a11"] do
      enemy = Monsters.fetch!(key)
      move3 = Enum.at(enemy.pattern.script, 2)
      assert [%{op: :hits, arguments: [_, target, hits, _, _]}] = move3.body.arguments
      assert length(hits) == 3
      assert target == [binding: :all_players]
    end
  end

  test "The Collector curse and Time Eater Slimed moves target all players" do
    party = Spire.Target.relative(:all_players)

    for key <- ["BGTheCollector", "BGTheCollector_a10"] do
      [weak, dazed, burn] =
        Monsters.fetch!(key).pattern.script |> Enum.at(3) |> then(& &1.body.arguments)

      assert weak.target == party
      assert dazed.owner == party
      assert burn.owner == party
    end

    for key <- ["BGTimeEater", "BGTimeEater_a10"] do
      [slimed | _] =
        Monsters.fetch!(key).pattern.script |> Enum.at(1) |> then(& &1.body.arguments)

      assert slimed.owner == party
    end
  end
end
