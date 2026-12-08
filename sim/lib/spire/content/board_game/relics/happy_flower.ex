defmodule Spire.Content.BoardGame.Relics.HappyFlower do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Relic.die_trigger(owner, [3, 4], body)
    Relic.new("BGHappy Flower", Power.new("BGHappy Flower", [trigger]))
  end
end
