defmodule Spire.Content.BoardGame.Powers.OrbWalker do
  @moduledoc "The enemy gains the shared Strength portion of either action after the action."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    amount = Quantity.multiply(Quantity.literal(:strength, 1), Quantity.power(:stacks))

    Power.new("BGOrbWalkerPower", [
      Trigger.new(:enemy_turn_end, Effect.gain_strength(owner, amount), actor: owner)
    ])
  end
end
