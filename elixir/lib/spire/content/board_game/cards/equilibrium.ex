defmodule Spire.Content.BoardGame.Cards.Equilibrium do
  @moduledoc false
  alias Spire.{Card, Effect, PowerChange, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGEquilibrium",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 3)),
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.TemporaryRetainCards.definition(),
            Quantity.literal(:count, 1)
          )
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGEquilibrium+",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 4)),
          PowerChange.new(
            :apply_power,
            Target.relative(:self),
            Spire.Content.BoardGame.Powers.TemporaryRetainCards.definition(),
            Quantity.literal(:count, 2)
          )
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
