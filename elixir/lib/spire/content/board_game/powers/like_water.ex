defmodule Spire.Content.BoardGame.Powers.LikeWater do
  @moduledoc "Conditional end-turn Block while in Calm; printed-card verification pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new(
      "BGLikeWaterPower",
      [
        Trigger.new(
          :turn_end,
          Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
          actor: own,
          condition: Condition.stance_is(own, :calm)
        )
      ],
      max_stacks: 999
    )
  end
end
