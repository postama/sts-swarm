defmodule Spire.Content.BoardGame.Cards.FTL do
  @moduledoc false
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGFTL",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Program.conditional(
            Condition.compare(
              :eq,
              Quantity.turn_stat(Target.relative(:self), :cards_played),
              Quantity.literal(:count, 0)
            ),
            Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
          )
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGFTL+",
        Quantity.literal(:energy, 0),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          Program.conditional(
            Condition.compare(
              :eq,
              Quantity.turn_stat(Target.relative(:self), :cards_played),
              Quantity.literal(:count, 0)
            ),
            Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
          )
        ]),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
