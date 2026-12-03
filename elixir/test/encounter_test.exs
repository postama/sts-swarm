defmodule Spire.EncounterTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Encounter,
    EnemyDefinition,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  test "repeated definitions become independent enemies with public placement and standard combat actions" do
    hit =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 1)
      ])

    enemy = EnemyDefinition.new("same card", 5, hit)
    encounter = Encounter.new("test group", [{enemy, 1}, {enemy, 0}], boss: 1)

    state =
      State.new(%{"p" => Actor.new(:player, 20, 20)}, 321)
      |> State.put_zones("p", Zones.new())

    initial = Encounter.combat(encounter, state, Catalog.new([], %{}), "p")
    assert initial.enemy_order == ["@enemy/0", "@enemy/1"]
    assert initial.state.enemy_layout.rows == %{"@enemy/0" => 1, "@enemy/1" => 0}
    assert initial.state.enemy_layout.bosses == ["@enemy/1"]
    assert map_size(state.actors) == 1

    {started, _} = initial |> Codec.encode_combat() |> Codec.decode_combat() |> Combat.start()
    assert :end_turn in Combat.legal_actions(started)
    {next, trace} = Combat.step(started, :end_turn)
    assert next.state.actors["p"].hp == 18
    assert for(%{op: :hit, source: id} <- trace, do: id) == initial.enemy_order

    assert EnemyDefinition.mechanics(%{enemy | key: "renamed"}) ==
             EnemyDefinition.mechanics(enemy)
  end
end
