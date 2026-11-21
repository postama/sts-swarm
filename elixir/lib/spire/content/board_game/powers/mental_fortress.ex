defmodule Spire.Content.BoardGame.Powers.MentalFortress do
  @moduledoc "Stance-change Block; printed-card verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("MentalFortressPower", [
      Trigger.new(
        :stance_changed,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
