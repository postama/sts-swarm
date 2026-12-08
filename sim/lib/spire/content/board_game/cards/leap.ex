defmodule Spire.Content.BoardGame.Cards.Leap do
  @moduledoc false
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGLeap",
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
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGLeap+",
        Quantity.literal(:energy, 1),
        :skill,
        ChoosePlayer.new(
          Target.relative(:self),
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.literal(:block, 3),
              Quantity.resource(Target.relative(:self), :card_block_bonus)
            )
          )
        ),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
