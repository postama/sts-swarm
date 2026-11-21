defmodule Spire.Content.BoardGame.Powers.NoxiousFumes do
  @moduledoc """
  Single-target Noxious Fumes; Python powers/noxious_fumes.py and pinned
  powers/BGNoxiousFumesPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Ordinary turn timing follows the official rulebook; printed-card checks remain pending.
  """
  alias Spire.{ChooseEnemy, Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGNoxiousFumes", [
      Trigger.new(
        :turn_start,
        ChooseEnemy.new(
          own,
          :enemy,
          Effect.apply_poison(
            Target.relative(:chosen_enemy),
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
