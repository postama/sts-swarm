defmodule Spire.Content.BoardGame.Relics.Ectoplasm do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:turn_start, energy, actor: owner)
    Relic.new("BGEctoplasm", Power.new("BGEctoplasm", [trigger], blocked_gains: [:gold]))
  end
end
