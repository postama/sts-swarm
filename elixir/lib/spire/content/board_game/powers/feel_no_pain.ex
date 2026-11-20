defmodule Spire.Content.BoardGame.Powers.FeelNoPain do
  @moduledoc """
  Exhaust-triggered Block from Python cards/feel_no_pain.py and pinned card localization.
  BGFeelNoPain.java delegates to external FeelNoPainPower, which was not inspected.
  Printed-card verification remains pending; ordinary Block cap is rulebook v2.30 p.24.
  """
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
