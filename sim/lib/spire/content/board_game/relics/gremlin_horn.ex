defmodule Spire.Content.BoardGame.Relics.GremlinHorn do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    draw = Effect.draw(owner, Quantity.literal(:count, 1))
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    triggers = [Relic.die_trigger(owner, [4], draw), Relic.die_trigger(owner, [5], energy)]
    Relic.new("BGGremlin Horn", Power.new("BGGremlin Horn", triggers))
  end
end
