defmodule Spire.Content.BoardGame.Cards.Coolheaded do
  @moduledoc false
  alias Spire.{Card, Effect, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGCoolheaded",
        Quantity.literal(:energy, 1),
        :skill,
        Orbs.channel(Target.relative(:self), :frost),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGCoolheaded+",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Orbs.channel(Target.relative(:self), :frost),
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
        ]),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
