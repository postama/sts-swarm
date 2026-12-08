defmodule Spire.Content.BoardGame.Cards.StrikeBlue do
  @moduledoc false
  alias Spire.{Card, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGStrike_B",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 1)
        ]),
        upgrade: upgraded(),
        target: :enemy,
        contains_strike: true,
        tags: [:starter_strike],
        rarity: :basic,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGStrike_B+",
        Quantity.literal(:energy, 0),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 1)
        ]),
        target: :enemy,
        contains_strike: true,
        tags: [:starter_strike],
        rarity: :basic,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
