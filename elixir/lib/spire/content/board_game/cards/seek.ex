defmodule Spire.Content.BoardGame.Cards.Seek do
  @moduledoc false
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Program, Quantity, Shuffle, Target}

  def base,
    do:
      Card.new(
        "BGSeek",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          ChooseCards.new(
            Target.relative(:self),
            :draw,
            Quantity.literal(:count, 1),
            Quantity.literal(:count, 1),
            CardMove.new(Target.relative(:self), CardRef.relative(:chosen), :draw, :hand, :effect)
          ),
          Shuffle.new(Target.relative(:self))
        ]),
        upgrade: upgraded(),
        destination: :exhaust,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGSeek+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          ChooseCards.new(
            Target.relative(:self),
            :draw,
            Quantity.literal(:count, 2),
            Quantity.literal(:count, 2),
            CardMove.new(Target.relative(:self), CardRef.relative(:chosen), :draw, :hand, :effect)
          ),
          Shuffle.new(Target.relative(:self))
        ]),
        destination: :exhaust,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
