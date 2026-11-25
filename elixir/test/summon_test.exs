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

    rule = Summon.new(self, [spawned], count(1), limit: 1, placement: :left)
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
    assert %{hp: 5, strength: 1} = State.actor!(after_summon.state, "@summon/1")
    assert State.actor!(after_summon.state, "p").hp == 20
    assert after_summon.enemy_tracks["@summon/1"].turns_taken == 0

    restored = after_summon |> Codec.encode_combat() |> Codec.decode_combat()
    assert restored == after_summon
    {next, _} = Combat.step(restored, :end_turn)
    assert State.actor!(next.state, "p").hp == 17
    assert next.enemy_tracks["@summon/1"].turns_taken == 1
    assert next.enemy_order == after_summon.enemy_order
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

  defp count(n), do: Quantity.literal(:count, n)
end
