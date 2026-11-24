defmodule Spire.Content.BoardGame.Cards.Streamline do
  @moduledoc false
  alias Spire.{Card, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGStreamline",
        Quantity.subtract(
          Quantity.literal(:energy, 2),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 3)
        ]),
        upgrade: upgraded(),
        printed_cost: Quantity.literal(:energy, 2),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGStreamline+",
        Quantity.subtract(
          Quantity.literal(:energy, 2),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 4)
        ]),
        printed_cost: Quantity.literal(:energy, 2),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
