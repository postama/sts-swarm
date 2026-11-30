defmodule Spire.Content.BoardGame.Powers.Juggernaut do
  @moduledoc "Chosen damage on actual positive Block gain; imported text/official cap correct Python's post-gain threshold."
  alias Spire.{ChooseEnemy, Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGJuggernaut", [
      Trigger.new(
        :block_gained,
        ChooseEnemy.new(
          own,
          :enemy,
          Effect.damage_from(
            own,
            Target.relative(:chosen_enemy),
            Quantity.as(:damage, Quantity.power(:stacks))
          )
        ),
        actor: own,
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
