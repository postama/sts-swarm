defmodule Spire.Content.BoardGame.Powers.NoxiousFumesArea do
  @moduledoc "Upgraded Noxious Fumes chosen-row start-of-turn Poison; printed-card verification pending."
  alias Spire.{
    ChooseEnemy,
    Condition,
    EnemyEffect,
    EnemySelection,
    Power,
    Quantity,
    Target,
    Trigger
  }

  def definition do
    own = Target.relative(:self)

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGNoxiousFumesAOE", [
      Trigger.new(
        :turn_start,
        ChooseEnemy.new(
          own,
          :enemy_row,
          EnemyEffect.new(
            EnemySelection.row(Target.relative(:chosen_enemy)),
            :apply_poison,
            Quantity.as(:poison, Quantity.power(:stacks))
          )
        ),
        actor: own,
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
