defmodule Spire.Content.BoardGame.Cards.Survivor do
  @moduledoc """
  Survivor and upgrade. Secondary source: cards/BGGreen/BGSurvivor.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/survivor.py.
  Independent printed base/upgrade checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGSurvivor", 2, upgrade: upgraded())
  def upgraded, do: definition("BGSurvivor+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard)
        )
      ]),
      options ++ [rarity: :basic, character: :silent]
    )
  end
end
