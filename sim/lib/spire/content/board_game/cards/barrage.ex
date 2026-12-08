defmodule Spire.Content.BoardGame.Cards.Barrage do
  @moduledoc false
  alias Spire.{Card, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGBarrage",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(
          Target.relative(:self),
          [Target.relative(:target)],
          [Quantity.literal(:damage, 1)],
          Quantity.resource(Target.relative(:self), :orb_count)
        ),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGBarrage+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(
          Target.relative(:self),
          [Target.relative(:target)],
          [Quantity.literal(:damage, 1)],
          Quantity.add(
            Quantity.resource(Target.relative(:self), :orb_count),
            Quantity.literal(:count, 1)
          )
        ),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
