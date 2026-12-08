defmodule Spire.Content.BoardGame.Cards.ChargeBattery do
  @moduledoc false
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGChargeBattery",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2)),
          Program.conditional(
            Condition.compare(
              :gte,
              Quantity.resource(Target.relative(:self), :orb_count),
              Quantity.literal(:count, 3)
            ),
            Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 1))
          )
        ]),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGChargeBattery+",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 3)),
          Program.conditional(
            Condition.compare(
              :gte,
              Quantity.resource(Target.relative(:self), :orb_count),
              Quantity.literal(:count, 3)
            ),
            Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 1))
          )
        ]),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
