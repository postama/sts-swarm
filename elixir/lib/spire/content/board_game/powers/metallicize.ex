defmodule Spire.Content.BoardGame.Powers.Metallicize do
  @moduledoc "End-of-turn Block (timing/cap per rulebook v2.30 pp.12, 24); printed-card verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("Metallicize", [
      Trigger.new(
        :turn_end,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
