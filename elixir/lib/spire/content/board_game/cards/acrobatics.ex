defmodule Spire.Content.BoardGame.Cards.Acrobatics do
  @moduledoc "Acrobatics and upgrade; printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGAcrobatics", 3, upgrade: upgraded())
  def upgraded, do: definition("BGAcrobatics+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, draw)),
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard),
          timing: :simultaneous
        )
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
