defmodule Spire.Content.BoardGame.Powers.FeelNoPain do
  @moduledoc "Exhaust-triggered Block (Block cap per rulebook v2.30 p.24); printed-card verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("Feel No Pain", [
      Trigger.new(
        :card_exhausted,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
