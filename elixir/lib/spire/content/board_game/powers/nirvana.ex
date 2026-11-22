defmodule Spire.Content.BoardGame.Powers.Nirvana do
  @moduledoc "Scry-triggered Block; Python/imported text, fresh printed verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("NirvanaPower", [
      Trigger.new(
        :scry,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
