defmodule Spire.Content.BoardGame.Potions.EnergyPotion do
  @moduledoc false
  alias Spire.{Effect, Potion, Quantity, Target}

  def definition do
    Potion.new("BGEnergy Potion",
      body: Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 2))
    )
  end
end
