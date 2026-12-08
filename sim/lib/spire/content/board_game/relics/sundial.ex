defmodule Spire.Content.BoardGame.Relics.Sundial do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_energy(owner, Quantity.literal(:energy, 2))
    trigger = Relic.die_trigger(owner, [2], body)
    Relic.new("BGSundial", Power.new("BGSundial", [trigger]))
  end
end
