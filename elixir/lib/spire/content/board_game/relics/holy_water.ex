defmodule Spire.Content.BoardGame.Relics.HolyWater do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    body = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    activation = Relic.active(body, max_per_combat: 2)
    Relic.new("BGHolyWater", Power.new("BGHolyWater", [], active: activation))
  end
end
