defmodule Spire.Content.BoardGame.Cards.TURBO do
  @moduledoc false
  alias Spire.{Card, CardSupply, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGTURBO",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 2)),
          CardSupply.new(
            Target.relative(:self),
            Spire.Content.BoardGame.Cards.Dazed.base(),
            Quantity.literal(:count, 1),
            :discard
          )
        ]),
        upgrade: upgraded(),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGTURBO+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 3)),
          CardSupply.new(
            Target.relative(:self),
            Spire.Content.BoardGame.Cards.Dazed.base(),
            Quantity.literal(:count, 1),
            :discard
          )
        ]),
        destination: :exhaust,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
