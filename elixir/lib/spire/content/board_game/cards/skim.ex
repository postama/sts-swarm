defmodule Spire.Content.BoardGame.Cards.Skim do
  @moduledoc false
  alias Spire.{Card, Effect, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGSkim",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 3)),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGSkim+",
        Quantity.literal(:energy, 1),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 4)),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
