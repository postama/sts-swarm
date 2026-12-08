defmodule Spire.Content.BoardGame.Cards.ColdSnap do
  @moduledoc false
  alias Spire.{Card, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGColdSnap",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 2)
          ]),
          Orbs.channel(Target.relative(:self), :frost)
        ]),
        upgrade: upgraded(),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGColdSnap+",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          Program.hits(Target.relative(:self), [Target.relative(:target)], [
            Quantity.literal(:damage, 3)
          ]),
          Orbs.channel(Target.relative(:self), :frost)
        ]),
        target: :enemy,
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
