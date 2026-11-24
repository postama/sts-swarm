defmodule Spire.Content.BoardGame.Cards.BeamCell do
  @moduledoc false
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGBeamCell",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 3))
            ]),
            Effect.apply_vulnerable(Target.relative(:target), Quantity.literal(:vulnerable, 1))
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
        "BGBeamCell+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Effect.apply_vulnerable(Target.relative(:target), Quantity.literal(:vulnerable, 1))
        ]),
        target: :enemy,
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
