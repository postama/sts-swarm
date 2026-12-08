defmodule Spire.Content.BoardGame.Relics.MummifiedHand do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    body = Effect.gain_energy(owner, Quantity.literal(:energy, 2))

    condition =
      Condition.compare(
        :gt,
        Quantity.turn_stat(owner, :powers_played),
        Quantity.literal(:count, 0)
      )

    activation = Relic.active(body, max_per_combat: 1, condition: condition)
    Relic.new("BGMummified Hand", Power.new("BGMummified Hand", [], active: activation))
  end
end
