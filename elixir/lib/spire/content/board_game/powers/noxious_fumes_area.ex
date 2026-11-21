defmodule Spire.Content.BoardGame.Powers.NoxiousFumesArea do
  @moduledoc """
  Upgraded Noxious Fumes; Python powers/noxious_fumes_aoe.py and pinned
  powers/BGNoxiousFumesAOEPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Preserves the recorded printed row correction; fresh printed checks remain pending.
  """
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
