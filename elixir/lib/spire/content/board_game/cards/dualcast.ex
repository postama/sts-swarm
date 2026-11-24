defmodule Spire.Content.BoardGame.Cards.Dualcast do
  @moduledoc false
  alias Spire.{Card, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDualcast",
        Quantity.literal(:energy, 1),
        :skill,
        Orbs.evoke(Target.relative(:self), Quantity.literal(:count, 2)),
        upgrade: upgraded(),
        rarity: :basic,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGDualcast+",
        Quantity.literal(:energy, 0),
        :skill,
        Orbs.evoke(Target.relative(:self), Quantity.literal(:count, 2)),
        rarity: :basic,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
