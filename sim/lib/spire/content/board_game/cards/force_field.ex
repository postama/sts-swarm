defmodule Spire.Content.BoardGame.Cards.ForceField do
  @moduledoc false
  alias Spire.{Card, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGForceField",
        Quantity.subtract(
          Quantity.literal(:energy, 3),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :skill,
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 3)),
        upgrade: upgraded(),
        printed_cost: Quantity.literal(:energy, 3),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGForceField+",
        Quantity.subtract(
          Quantity.literal(:energy, 3),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :skill,
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 4)),
        printed_cost: Quantity.literal(:energy, 3),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
