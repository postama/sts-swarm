defmodule Spire.Content.BoardGame.Relics.SneckoEye do
  @moduledoc false
  alias Spire.{CardSupply, Effect, Power, Quantity, Relic, Target}
  alias Spire.Content.BoardGame.Cards.Dazed

  def definition do
    owner = Target.relative(:self)
    draw = Effect.draw(owner, Quantity.literal(:count, 2))
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    daze = CardSupply.new(owner, Dazed.base(), Quantity.literal(:count, 1), :draw_top)

    triggers = [
      Relic.die_trigger(owner, [1, 2], draw),
      Relic.die_trigger(owner, [3, 4], energy),
      Relic.die_trigger(owner, [5, 6], daze)
    ]

    Relic.new("BGSnecko Eye", Power.new("BGSnecko Eye", triggers))
  end
end
