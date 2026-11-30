defmodule Spire.Content.BoardGame.Powers.Panache do
  @moduledoc "Live empty-hand condition at end-turn resolution; fresh printed verification pending."
  alias Spire.{
    ChooseEnemy,
    Condition,
    Effect,
    EnemySelection,
    Power,
    Program,
    Quantity,
    Target,
    Trigger
  }

  def definition do
    own = Target.relative(:self)

    empty =
      Condition.compare(:eq, Quantity.resource(own, :hand_count), Quantity.literal(:count, 0))

    damage =
      ChooseEnemy.new(
        own,
        :enemy_row,
        Effect.damage_from(
          own,
          EnemySelection.row(Target.relative(:chosen_enemy)),
          Quantity.as(:damage, Quantity.power(:stacks))
        )
      )

    body = Program.conditional(empty, damage)
    Power.new("BGPanachePower", [Trigger.new(:turn_end, body, actor: own)])
  end
end
