defmodule Spire.Content.BoardGame.Cards.Zap do
  @moduledoc false
  alias Spire.{Card, Orbs, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGZap",
        Quantity.literal(:energy, 1),
        :skill,
        Orbs.channel(Target.relative(:self), :lightning),
        upgrade: upgraded(),
        rarity: :basic,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGZap+",
        Quantity.literal(:energy, 0),
        :skill,
        Orbs.channel(Target.relative(:self), :lightning),
        rarity: :basic,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
