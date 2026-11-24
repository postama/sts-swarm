defmodule Spire.Content.BoardGame.Cards.Melter do
  @moduledoc false
  alias Spire.{Card, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGMelter",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Effect.lose_block(
            Target.relative(:target),
            Quantity.resource(Target.relative(:target), :block)
          ),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ])
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGMelter+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Effect.lose_block(
            Target.relative(:target),
            Quantity.resource(Target.relative(:target), :block)
          ),
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ])
        ]),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
