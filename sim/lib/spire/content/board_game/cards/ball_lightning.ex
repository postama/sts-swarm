defmodule Spire.Content.BoardGame.Cards.BallLightning do
  @moduledoc false
  alias Spire.{Card, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGBallLightning",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 1)
          ]),
          Orbs.channel(Target.relative(:self), :lightning)
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGBallLightning+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          Orbs.channel(Target.relative(:self), :lightning)
        ]),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
