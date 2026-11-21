defmodule Spire.Content.BoardGame.Powers.DemonForm do
  @moduledoc "Start-of-turn Strength gain (timing/cap per rulebook v2.30 pp.12, 24); printed-card verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("Demon Form", [
      Trigger.new(
        :turn_start,
        Effect.gain_strength(own, Quantity.as(:strength, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
