defmodule Spire.Content.BoardGame.Cards.Buffer do
  @moduledoc false
  alias Spire.{Card, CardRef, HpLossGuard, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGBuffer",
        Quantity.literal(:energy, 2),
        :power,
        HpLossGuard.new(
          Target.relative(:self),
          CardRef.relative(:source),
          Quantity.literal(:count, 1)
        ),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGBuffer+",
        Quantity.literal(:energy, 2),
        :power,
        HpLossGuard.new(
          Target.relative(:self),
          CardRef.relative(:source),
          Quantity.literal(:count, 2)
        ),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
