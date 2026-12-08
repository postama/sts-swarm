defmodule Spire.Content.BoardGame.Monsters.WrithingMass do
  @moduledoc false
  alias Spire.{EnemyDefinition, EnemyPattern, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed
  alias Spire.Content.BoardGame.Powers.Reactive
  import Spire.Content.BoardGame.Monsters.Actions

  def definitions do
    moves = [
      move([vulnerable(1, :party)], faces: [1], acts_last: true),
      move([status(Dazed.base(), 2, :draw_top, :party)], faces: [2]),
      move([hit([3, 3])], faces: [3]),
      move([hit([5]), block(5)], faces: [4]),
      move([hit([7])], faces: [5]),
      move([hit([4]), weak(1)], faces: [6])
    ]

    setup =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Reactive.definition(),
        Quantity.literal(:count, 1)
      )

    [EnemyDefinition.new("BGWrithingMass", 27, EnemyPattern.new(setup: setup, die_moves: moves))]
  end
end
