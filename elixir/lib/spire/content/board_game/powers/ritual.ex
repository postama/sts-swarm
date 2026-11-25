defmodule Spire.Content.BoardGame.Powers.Ritual do
  @moduledoc "One Strength after the enemy's action, including the opening action."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    strength = Quantity.multiply(Quantity.literal(:strength, 1), Quantity.power(:stacks))

    Power.new("Ritual", [
      Trigger.new(:enemy_turn_end, Effect.gain_strength(owner, strength), actor: owner)
    ])
  end
end
