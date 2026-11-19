defmodule Spire.Content.BoardGame.Powers.AfterImage do
  @moduledoc """
  Once-per-discard-action Block; Python powers/after_image.py and pinned
  BGAfterImagePower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed verification remains pending.
  """
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BoardGame:BGAfterImagePower", [
      Trigger.new(
        :discard_action,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
