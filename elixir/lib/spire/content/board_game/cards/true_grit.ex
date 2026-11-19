defmodule Spire.Content.BoardGame.Cards.TrueGrit do
  @moduledoc """
  Solo True Grit and upgrade; pinned cards/BGRed/BGTrueGrit.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/true_grit.py.
  Both variants choose the exhausted card. Printed checks and multiplayer Block selection remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGTrue Grit", 1, upgrade: upgraded())
  def upgraded, do: definition("BGTrue Grit+", 2, [])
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
          CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust)
        )
      ]),
      options ++ [rarity: :common, character: :ironclad]
    )
  end
end
