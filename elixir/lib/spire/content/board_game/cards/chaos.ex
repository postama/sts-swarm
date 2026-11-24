defmodule Spire.Content.BoardGame.Cards.Chaos do
  @moduledoc false
  alias Spire.{Card, Condition, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGChaos",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 1)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 2))
            ]),
            Orbs.channel(Target.relative(:self), :lightning)
          ),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 3)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 4))
            ]),
            Orbs.channel(Target.relative(:self), :frost)
          ),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 5)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 6))
            ]),
            Orbs.channel(Target.relative(:self), :dark)
          )
        ]),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGChaos+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 1)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 2))
            ]),
            Orbs.channel(Target.relative(:self), :lightning)
          ),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 3)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 4))
            ]),
            Orbs.channel(Target.relative(:self), :frost)
          ),
          Program.conditional(
            Condition.all([
              Condition.die_rolled(),
              Condition.compare(:gte, Quantity.shared(:die_face), Quantity.literal(:die_face, 5)),
              Condition.compare(:lte, Quantity.shared(:die_face), Quantity.literal(:die_face, 6))
            ]),
            Orbs.channel(Target.relative(:self), :dark)
          )
        ]),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
