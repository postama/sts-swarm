defmodule Spire.Content.BoardGame.Cards.Rainbow do
  @moduledoc false
  alias Spire.{Card, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGRainbow",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          Orbs.channel(Target.relative(:self), :lightning),
          Orbs.channel(Target.relative(:self), :frost),
          Orbs.channel(Target.relative(:self), :dark)
        ]),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect,
        destination: :exhaust
      )

  def upgraded,
    do:
      Card.new(
        "BGRainbow+",
        Quantity.literal(:energy, 2),
        :skill,
        Program.sequence([
          Orbs.channel(Target.relative(:self), :lightning),
          Orbs.channel(Target.relative(:self), :frost),
          Orbs.channel(Target.relative(:self), :dark)
        ]),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
