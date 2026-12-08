defmodule Spire.Content.BoardGame.Monsters.Centurion do
  @moduledoc false
  alias Spire.{
    Condition,
    Effect,
    EnemyDefinition,
    EnemyPattern,
    EnemySelection,
    Power,
    PowerChange,
    Program,
    Quantity,
    Target,
    Trigger
  }

  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    owner = Target.relative(:self)
    guarded_ally = EnemySelection.ally_in_row(owner, :guarded_ally)
    ally_defeated = Condition.defeated_ally(guarded_ally)
    rest = Effect.gain_block(guarded_ally, Quantity.literal(:block, 3))
    attack = hit([3])
    actions = %{?3 => [attack], ?B => [Program.conditional(ally_defeated, attack, rest)]}
    fury = fury(owner, ally_defeated)
    setup = PowerChange.new(:apply_power, owner, fury, Quantity.literal(:count, 1))

    for pattern <- ["B3", "3B"] do
      EnemyDefinition.new(
        "BGCenturion_" <> pattern,
        15,
        EnemyPattern.new(setup: setup, die_moves: die_moves(pattern, actions))
      )
    end
  end

  defp fury(owner, ally_defeated) do
    alive = Condition.compare(:gt, Quantity.resource(owner, :hp), Quantity.literal(:hp, 0))

    trigger =
      Trigger.new(:actor_defeated, strength(1),
        actor_role: :enemy,
        condition: Condition.all([alive, ally_defeated]),
        resolution_condition: alive,
        max_per_combat: 1
      )

    Power.new("Centurion Fury", [trigger], max_stacks: 1)
  end
end
