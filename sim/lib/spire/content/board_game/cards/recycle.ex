defmodule Spire.Content.BoardGame.Cards.Recycle do
  @moduledoc false
  alias Spire.{Card, CardEconomy, CardRef, ChooseCards, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGRecycle",
        Quantity.literal(:energy, 1),
        :skill,
        ChooseCards.new(
          Target.relative(:self),
          :hand,
          Quantity.literal(:count, 1),
          Quantity.literal(:count, 1),
          CardEconomy.recycle(Target.relative(:self), CardRef.relative(:chosen))
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGRecycle+",
        Quantity.literal(:energy, 0),
        :skill,
        ChooseCards.new(
          Target.relative(:self),
          :hand,
          Quantity.literal(:count, 1),
          Quantity.literal(:count, 1),
          CardEconomy.recycle(Target.relative(:self), CardRef.relative(:chosen))
        ),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
