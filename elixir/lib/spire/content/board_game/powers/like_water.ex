defmodule Spire.Content.BoardGame.Powers.LikeWater do
  @moduledoc """
  Conditional end-turn Block; Python powers/like_water.py and pinned powers/BGLikeWaterPower.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. The 999-stack bound is reference behavior.
  Independent printed-card checks remain pending.
  """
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
