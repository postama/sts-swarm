defmodule Spire.Content.BoardGame.Monsters.Snecko do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Confusion
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    moves = [
      move([hit([3])], faces: [1, 2], intent: [confused(2)]),
      move([hit([5])], faces: [3, 4], intent: [confused(1)]),
      move([hit([2])], faces: [5, 6], intent: [confused(3)])
    ]

    [EnemyDefinition.new("BGSnecko", 23, EnemyPattern.new(die_moves: moves))]
  end

  defp confused(cost),
    do:
      PowerChange.new(
        :apply_power,
        Target.relative(:row_player),
        Confusion.definition(),
        Quantity.literal(:count, cost)
      )
end
