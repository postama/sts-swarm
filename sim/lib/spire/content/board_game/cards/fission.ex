defmodule Spire.Content.BoardGame.Cards.Fission do
  @moduledoc false
  alias Spire.{Card, Effect, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGFission",
        Quantity.literal(:energy, 0),
        :skill,
        Program.snapshot(
          Quantity.resource(Target.relative(:self), :orb_count),
          Program.sequence([
            Orbs.remove_all(Target.relative(:self)),
            Effect.gain_energy(
              Target.relative(:self),
              Quantity.as(:energy, Quantity.saved(:count))
            ),
            Effect.draw(Target.relative(:self), Quantity.saved(:count))
          ])
        ),
        upgrade: upgraded(),
        destination: :exhaust,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGFission+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.snapshot(
          Quantity.resource(Target.relative(:self), :orb_count),
          Program.sequence([
            Orbs.evoke_all(Target.relative(:self)),
            Effect.gain_energy(
              Target.relative(:self),
              Quantity.as(:energy, Quantity.saved(:count))
            ),
            Effect.draw(Target.relative(:self), Quantity.saved(:count))
          ])
        ),
        destination: :exhaust,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
