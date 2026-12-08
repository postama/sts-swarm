defmodule Spire.Content.BoardGame.Monsters.ShieldAndSpear do
  @moduledoc false
  alias Spire.{
    DrawControl,
    Effect,
    EnemyDefinition,
    EnemyPattern,
    PowerChange,
    Program,
    Quantity,
    Target
  }

  alias Spire.Content.BoardGame.Cards.{Burn, Dazed}
  alias Spire.Content.BoardGame.Powers.{DifferentRows, Surrounded, ZeroDamage}
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    row_player = Target.relative(:row_player)
    self = Target.relative(:self)
    distinct = power(self, DifferentRows.definition())

    shield_moves = [
      move([block(20)], facing: [Effect.lose_energy(row_player, Quantity.literal(:energy, 1))]),
      move([hit([8], :party)], facing: [DrawControl.new(row_player, true)]),
      move([strength(2, :all_enemies)], facing: [power(row_player, ZeroDamage.definition())])
    ]

    shield_setup = Program.sequence([distinct, power(row_player, Surrounded.definition())])

    spear_facing = [status(Burn.base(), 2, :discard, :row)]

    spear_moves = [
      move([hit([2, 2], :party)], facing: spear_facing),
      move([status(Dazed.base(), 2, :draw_top, :party)], facing: spear_facing),
      move([hit([9], :party)], facing: spear_facing)
    ]

    [
      EnemyDefinition.new(
        "BGSpireShield",
        30,
        EnemyPattern.new(setup: shield_setup, script: shield_moves, loop_start: 0)
      ),
      EnemyDefinition.new(
        "BGSpireSpear",
        42,
        EnemyPattern.new(setup: distinct, script: spear_moves, loop_start: 0)
      )
    ]
  end

  defp power(owner, power),
    do: PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, 1))
end
