defmodule Spire.Content.BoardGame.Relics.Sozu do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:turn_start, energy, actor: owner)
    Relic.new("BGSozu", Power.new("BGSozu", [trigger], blocked_gains: [:potions]))
  end
end
