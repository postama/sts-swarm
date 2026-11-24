defmodule Spire.Content.BoardGame.Cards.MeteorStrike do
  @moduledoc false
  alias Spire.{Card, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGMeteorStrike",
        Quantity.subtract(
          Quantity.literal(:energy, 5),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 10)
        ]),
        upgrade: upgraded(),
        printed_cost: Quantity.literal(:energy, 5),
        target: :enemy,
        contains_strike: true,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGMeteorStrike+",
        Quantity.subtract(
          Quantity.literal(:energy, 5),
          Quantity.as(:energy, Quantity.resource(Target.relative(:self), :power_count))
        ),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, 15)
        ]),
        printed_cost: Quantity.literal(:energy, 5),
        target: :enemy,
        contains_strike: true,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
