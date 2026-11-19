defmodule Spire.Content.BoardGame.Cards.Acrobatics do
  @moduledoc """
  Acrobatics and upgrade; pinned BGGreen/BGAcrobatics.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/acrobatics.py.
  Independent printed checks remain pending.
  """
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
