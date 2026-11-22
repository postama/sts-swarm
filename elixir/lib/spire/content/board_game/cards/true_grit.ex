defmodule Spire.Content.BoardGame.Cards.TrueGrit do
  @moduledoc "Solo True Grit and upgrade (multiplayer Block selection unported); printed-card verification pending."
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
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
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
