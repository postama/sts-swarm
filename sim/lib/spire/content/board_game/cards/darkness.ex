defmodule Spire.Content.BoardGame.Cards.Darkness do
  @moduledoc false
  alias Spire.{Card, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDarkness",
        Quantity.literal(:energy, 1),
        :skill,
        Orbs.channel(Target.relative(:self), :dark),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGDarkness+",
        Quantity.literal(:energy, 0),
        :skill,
        Orbs.channel(Target.relative(:self), :dark),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
