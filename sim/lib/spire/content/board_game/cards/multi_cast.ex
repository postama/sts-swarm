defmodule Spire.Content.BoardGame.Cards.MultiCast do
  @moduledoc false
  alias Spire.{Card, CardCost, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGMultiCast",
        CardCost.x(),
        :skill,
        Orbs.evoke(Target.relative(:self), Quantity.as(:count, Quantity.played_card(:x_energy))),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGMultiCast+",
        CardCost.x(),
        :skill,
        Orbs.evoke(
          Target.relative(:self),
          Quantity.add(
            Quantity.as(:count, Quantity.played_card(:x_energy)),
            Quantity.literal(:count, 1)
          )
        ),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
