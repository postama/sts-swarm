defmodule Spire.Content.BoardGame.Cards.DefendBlue do
  @moduledoc false
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDefend_B",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 1)),
        upgrade: upgraded(),
        tags: [:starter_defend],
        rarity: :basic,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGDefend_B+",
        Quantity.literal(:energy, 1),
        :skill,
        ChoosePlayer.new(
          Target.relative(:self),
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.literal(:block, 2),
              Quantity.resource(Target.relative(:self), :card_block_bonus)
            )
          )
        ),
        tags: [:starter_defend],
        rarity: :basic,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
