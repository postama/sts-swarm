defmodule Spire.Content.BoardGame.Cards.Recursion do
  @moduledoc false
  alias Spire.{Card, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGRecursion",
        Quantity.literal(:energy, 1),
        :skill,
        Orbs.recurse(Target.relative(:self)),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGRecursion+",
        Quantity.literal(:energy, 0),
        :skill,
        Orbs.recurse(Target.relative(:self)),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
