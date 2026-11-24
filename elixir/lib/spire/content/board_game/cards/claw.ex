defmodule Spire.Content.BoardGame.Cards.Claw do
  @moduledoc false
  alias Spire.{Card, CardEconomy, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGClaw",
        Quantity.literal(:energy, 0),
        :attack,
        CardEconomy.on_top_cost(
          Target.relative(:self),
          Quantity.literal(:energy, 0),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ])
        ),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGClaw+",
        Quantity.literal(:energy, 0),
        :attack,
        CardEconomy.on_top_cost(
          Target.relative(:self),
          Quantity.literal(:energy, 0),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ]),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ])
        ),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
