defmodule Spire.Content.BoardGame.Cards.Reprogram do
  @moduledoc false
  alias Spire.{Card, Effect, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGReprogram",
        Quantity.literal(:energy, 1),
        :skill,
        Program.sequence([
          Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1)),
          Orbs.remove_all(Target.relative(:self))
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGReprogram+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1)),
          Orbs.remove_all(Target.relative(:self))
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
