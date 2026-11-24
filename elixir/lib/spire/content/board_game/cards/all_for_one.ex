defmodule Spire.Content.BoardGame.Cards.AllForOne do
  @moduledoc false
  alias Spire.{Card, CardEconomy, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGAllForOne",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          CardEconomy.recover_cost(Target.relative(:self), Quantity.literal(:energy, 0))
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGAllForOne+",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ]),
          CardEconomy.recover_cost(Target.relative(:self), Quantity.literal(:energy, 0))
        ]),
        target: :enemy,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
