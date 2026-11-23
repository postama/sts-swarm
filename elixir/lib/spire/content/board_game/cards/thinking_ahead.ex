defmodule Spire.Content.BoardGame.Cards.ThinkingAhead do
  @moduledoc "Thinking Ahead and upgrade; imported post-draw text corrects Python pre-draw hand guard; printed check pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGThinking Ahead", 2, upgrade: upgraded())
  def upgraded, do: definition("BGThinking Ahead+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, draw)),
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :draw)
        )
      ]),
      options ++ [destination: :exhaust, rarity: :uncommon]
    )
  end
end
