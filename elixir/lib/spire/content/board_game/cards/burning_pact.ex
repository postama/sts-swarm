defmodule Spire.Content.BoardGame.Cards.BurningPact do
  @moduledoc """
  Burning Pact and upgrade; pinned BGRed/BGBurningPact.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/burning_pact.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGBurning Pact", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBurning Pact+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust)
        ),
        Effect.draw(own, Quantity.literal(:count, draw))
      ]),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
