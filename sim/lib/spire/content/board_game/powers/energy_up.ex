defmodule Spire.Content.BoardGame.Powers.EnergyUp do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_energy(owner, Quantity.as(:energy, Quantity.power(:stacks)))

    Power.new("BGEnergyUpPower", [Trigger.new(:turn_start, body, actor: owner)],
      trigger_resolution: :per_stack
    )
  end
end
