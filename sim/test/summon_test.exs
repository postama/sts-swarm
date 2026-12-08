defmodule Spire.SummonTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, Combat, Effect, EnemyDefinition, EnemyMove, EnemyPattern}
  alias Spire.{Program, Quantity, State, Summon, Target, Zones}

  test "a new enemy gets its own row, setup, die intent and next enemy turn" do
    self = Target.relative(:self)
    player = Target.relative(:target)
    hit = Program.hits(self, [player], [Quantity.literal(:damage, 2)])

    spawned =
      EnemyDefinition.new(
        "minion",
        5,
        EnemyPattern.new(
          die_moves: [EnemyMove.new(hit, faces: Enum.to_list(1..6))],
          setup: Effect.gain_strength(self, Quantity.literal(:strength, 1))
        )
      )

    extra = Effect.gain_strength(self, Quantity.literal(:strength, 2))
    rule = Summon.new(self, [spawned], count(1), limit: 1, placement: :left, on_arrival: extra)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    state =
      State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 15, 15)}, 42)
      |> State.put_zones("p", Zones.new())
      |> Spire.EnemyLayout.put_row("e", 2)

    combat =
      Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => EnemyPattern.fixed(rule)})

    {combat, _} = Combat.start(combat)
    {after_summon, trace} = Combat.step(combat, :end_turn)
    assert Enum.any?(trace, &match?(%{op: :summon_enemy, enemies: ["@summon/1"]}, &1))
    assert after_summon.enemy_order == ["@summon/1", "e"]
    assert after_summon.state.enemy_layout.rows["@summon/1"] == 2
    assert Spire.EnemyIntent.hit_count(after_summon.state, "@summon/1") == 1
    assert %{hp: 5, strength: 3} = State.actor!(after_summon.state, "@summon/1")
    assert State.actor!(after_summon.state, "e").strength == 0
    assert State.actor!(after_summon.state, "p").hp == 20
    assert after_summon.enemy_tracks["@summon/1"].turns_taken == 0

    restored = after_summon |> Codec.encode_combat() |> Codec.decode_combat()
    assert restored == after_summon
    {next, _} = Combat.step(restored, :end_turn)
    assert State.actor!(next.state, "p").hp == 15
    assert next.enemy_tracks["@summon/1"].turns_taken == 1
    assert next.enemy_order == after_summon.enemy_order
  end

  test "a follow-up in the same program sees a summoned enemy's selected attack" do
    self = Target.relative(:self)
    player = Target.relative(:target)
    attack = Program.hits(self, [player], [Quantity.literal(:damage, 1)])
    roster = [EnemyDefinition.new("minion", 4, attack)]
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
    state = %{state | die: %Spire.Die{initial: 1, face: 1, locked: true}}

    rule =
      Program.sequence([
        Summon.new("e", roster, count(1)),
        Effect.gain_block("p", Quantity.as(:block, Quantity.intended_hits("@summon/1")))
      ])

    {summoned, _} = Program.run(state, rule)
    assert State.actor!(summoned, "p").block == 1
    assert Codec.decode_state(Codec.encode_state(summoned)) == summoned
  end

  test "random summon previews stop before the draw and workers restore the variant pool" do
    state =
      State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 15, 15)}, 42)
      |> State.put_zones("p", Zones.new())

    idle = Program.sequence([])
    roster = [EnemyDefinition.new("first", 5, idle), EnemyDefinition.new("second", 8, idle)]
    summon = Summon.new("e", roster, count(1), pool: "pool")

    assert %{
             status: :requires_chance,
             observation: %{summons: %{}},
             blocked_effect: %{op: :summon_enemy}
           } =
             Program.preview(state, summon)

    {one, _} = Program.run(state, summon)
    assert State.observe(one).summons == %{"@summon/1" => %{owner: "e"}}
    refute Map.has_key?(State.observe(one), :summon_pools)
    restored = one |> Codec.encode_state() |> Codec.decode_state()
    assert restored == one
    {two, _} = Program.run(restored, summon)
    assert Enum.sort(Enum.map(two.summons, fn {_, entry} -> entry.definition.hp end)) == [5, 8]
    assert two.rng == one.rng
  end

  test "a summoned enemy can grant Block to its living summoner independently of identity" do
    state = State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 15, 15)})
    minion = EnemyDefinition.new("any minion", 5, Program.sequence([]))
    {state, _} = Program.run(state, Summon.new("e", [minion], count(1)))

    anchor = "@summon/1"
    selector = Spire.EnemySelection.summoner(anchor)
    grant = Effect.gain_block(selector, Quantity.literal(:block, 3))
    assert Codec.decode_rule(Codec.encode_rule(grant)) == grant
    {next, _} = Program.run(state, grant)
    assert State.actor!(next, "e").block == 3
    assert State.actor!(next, anchor).block == 0
    assert Spire.EnemySelection.resolve(state, Spire.EnemySelection.other(anchor)) == ["e"]

    {dead, _} = Program.run(next, Effect.damage("e", Quantity.literal(:damage, 20)))
    assert Spire.EnemySelection.resolve(dead, selector) == []
    assert {^dead, []} = Program.run(dead, grant)
  end

  test "a branch checks its owner's surviving summons after the action" do
    owner = Target.relative(:self)
    living = Spire.Condition.compare(:gt, Quantity.living_summons(owner), count(0))
    idle = Program.sequence([])

    move = EnemyMove.new(idle, next_index: 0, branches: [{living, 1}])
    pattern = EnemyPattern.new(script: [move, EnemyMove.new(idle)])
    pattern = pattern |> Codec.encode_enemy_pattern() |> Codec.decode_enemy_pattern()
    track = EnemyPattern.select(pattern, %Spire.EnemyTrack{}, 1)

    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 15, 15)})
    minion = EnemyDefinition.new("minion", 1, idle)
    {spawned, _} = Program.run(state, Summon.new("e", [minion], count(1)))
    {dead, _} = Program.run(spawned, Effect.damage("@summon/1", Quantity.literal(:damage, 1)))

    assert EnemyPattern.advance(pattern, track, spawned, %{self: "e"}).forced_index == 1
    assert EnemyPattern.advance(pattern, track, dead, %{self: "e"}).forced_index == 0
  end

  test "a death arrival keeps combat open until the scheduled next round" do
    owner = Target.relative(:self)
    player = Target.relative(:target)
    hit = Program.hits(owner, [player], [Quantity.literal(:damage, 2)])
    roster = [EnemyDefinition.new("a", 6, hit), EnemyDefinition.new("b", 7, hit)]
    arrival = Summon.new(owner, roster, count(1), pool: "death")
    power = Spire.Power.new("reserve successor", [], death_arrival: [arrival])
    setup = Spire.PowerChange.new(:apply_power, owner, power, count(1))
    pattern = EnemyPattern.new(script: [EnemyMove.new(hit)], setup: setup)

    state =
      State.new(%{"p" => Actor.new(:player, 20, 20), "e" => Actor.new(:enemy, 3, 3)}, 4)
      |> State.put_zones("p", Zones.new())

    initial = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => pattern})
    {started, _} = Combat.start(initial)

    {dead, _} =
      Program.run(started.state, Effect.damage("e", Quantity.literal(:damage, 4)), combat: true)

    assert State.outcome(dead) == :ongoing
    assert dead.summons == %{}
    assert dead.powers == %{}
    assert State.observe(dead).death_arrivals == ["e"]
    waiting = %{started | state: dead}
    waiting = waiting |> Codec.encode_combat() |> Codec.decode_combat()

    assert %{status: :requires_chance, observation: %{state: %{summons: %{}}}} =
             Combat.preview(waiting, :end_turn)

    {arrived, _} = Combat.step(waiting, :end_turn)
    assert arrived.turn == 2
    assert arrived.state.death_arrivals == %{}
    assert State.actor!(arrived.state, "p").hp == 20
    assert Spire.EnemyIntent.hit_count(arrived.state, "@summon/1") == 1
    {next, _} = Combat.step(arrived, :end_turn)
    assert State.actor!(next.state, "p").hp == 18
  end

  test "a face-down successor stays hidden before reveal and takes the existing Boss position" do
    state =
      State.new(%{"p" => Actor.new(:player, 20, 20), "former" => Actor.new(:enemy, 0, 10)})
      |> Spire.EnemyLayout.put_boss("former")

    hidden = EnemyDefinition.new("secret", 15, Program.sequence([]))
    summon = Summon.new("former", [hidden], count(1), hidden_roster: true, inherit_boss: true)
    assert Codec.decode_rule(Codec.encode_rule(summon)) == summon

    assert %{status: :requires_chance, blocked_effect: %{roster: []}} =
             Program.preview(state, summon)

    {next, _} = Program.run(state, summon)
    assert State.actor!(next, "@summon/1").hp == 15
    assert next.enemy_layout.bosses == ["@summon/1"]
    assert Spire.EnemyLayout.members(next, 4) == ["@summon/1"]
  end

  defp count(n), do: Quantity.literal(:count, n)
end
