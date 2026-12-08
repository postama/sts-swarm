defmodule Spire.Content.BoardGame.Cards.Overclock do
  @moduledoc false
  alias Spire.{Card, CardSupply, Effect, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGOverclock",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 2)),
          CardSupply.new(
            Target.relative(:self),
            Spire.Content.BoardGame.Cards.Dazed.base(),
            Quantity.literal(:count, 1),
            :discard
          )
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGOverclock+",
        Quantity.literal(:energy, 0),
        :skill,
        Program.sequence([
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 3)),
          CardSupply.new(
            Target.relative(:self),
            Spire.Content.BoardGame.Cards.Dazed.base(),
            Quantity.literal(:count, 1),
            :discard
          )
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
