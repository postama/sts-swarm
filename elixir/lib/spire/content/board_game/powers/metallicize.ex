defmodule Spire.Content.BoardGame.Powers.Metallicize do
  @moduledoc """
  Player-end-turn Block from Python Metallicize state and pinned BGMetallicize localization.
  External MetallicizePower implementation and independent printed-card checks remain pending.
  Shared timing/cap: official rulebook v2.30 pp.12/24.
  """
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
