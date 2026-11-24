defmodule Spire.Content.BoardGame.Powers.Distraction do
  @moduledoc "Once-per-turn Block when newly placing enemy tokens; printed-card verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    Power.new("BGDistractionPower", [
      Trigger.new(
        :debuff_applied,
        Effect.gain_block(Target.relative(:self), Quantity.as(:block, Quantity.power(:stacks))),
        actor_role: :enemy,
        max_per_turn: 1
      )
    ])
  end
end
