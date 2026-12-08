defmodule Spire.Content.BoardGame.Cards.ReinforcedBody do
  @moduledoc false
  alias Spire.{Card, CardCost, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGReinforcedBody",
        CardCost.x(1),
        :skill,
        Effect.gain_card_block(
          Target.relative(:self),
          Quantity.add(
            Quantity.as(:block, Quantity.played_card(:x_energy)),
            Quantity.literal(:block, 1)
          )
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGReinforcedBody+",
        CardCost.x(),
        :skill,
        Program.sequence([
          Effect.gain_card_block(
            Target.relative(:self),
            Quantity.as(:block, Quantity.played_card(:x_energy))
          ),
          Effect.gain_card_block(
            Target.relative(:self),
            Quantity.as(:block, Quantity.played_card(:x_energy))
          )
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
