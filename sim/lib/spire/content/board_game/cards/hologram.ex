defmodule Spire.Content.BoardGame.Cards.Hologram do
  @moduledoc false
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGHologram",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 1)),
          ChooseCards.new(
            Target.relative(:self),
            :discard,
            Quantity.literal(:count, 1),
            Quantity.literal(:count, 1),
            CardMove.new(
              Target.relative(:self),
              CardRef.relative(:chosen),
              :discard,
              :hand,
              :effect
            )
          )
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect,
        destination: :exhaust
      )

  def upgraded,
    do:
      Card.new(
        "BGHologram+",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 1)),
          ChooseCards.new(
            Target.relative(:self),
            :discard,
            Quantity.literal(:count, 1),
            Quantity.literal(:count, 1),
            CardMove.new(
              Target.relative(:self),
              CardRef.relative(:chosen),
              :discard,
              :hand,
              :effect
            )
          )
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
