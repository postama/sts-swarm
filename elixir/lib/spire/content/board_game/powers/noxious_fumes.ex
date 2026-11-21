defmodule Spire.Content.BoardGame.Powers.NoxiousFumes do
  @moduledoc "Single-target start-of-turn Poison (timing per rulebook v2.30); printed-card verification pending."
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
