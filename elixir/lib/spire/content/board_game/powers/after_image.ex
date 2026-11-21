defmodule Spire.Content.BoardGame.Powers.AfterImage do
  @moduledoc "Once-per-discard-action Block; printed-card verification pending."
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
