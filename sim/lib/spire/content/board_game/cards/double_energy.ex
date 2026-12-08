defmodule Spire.Content.BoardGame.Cards.DoubleEnergy do
  @moduledoc false
  alias Spire.{Card, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDoubleEnergy",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.gain_energy(
          Target.relative(:self),
          Quantity.resource(Target.relative(:self), :energy)
        ),
        upgrade: upgraded(),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGDoubleEnergy+",
        Quantity.literal(:energy, 0),
        :skill,
        Effect.gain_energy(
          Target.relative(:self),
          Quantity.resource(Target.relative(:self), :energy)
        ),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
