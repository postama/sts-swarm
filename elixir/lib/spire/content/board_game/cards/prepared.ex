defmodule Spire.Content.BoardGame.Cards.Prepared do
  @moduledoc "Prepared and upgrade; printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGPrepared", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPrepared+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    own = Target.relative(:self)
    amount = Quantity.literal(:count, count)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.draw(own, amount),
        ChooseCards.new(
          own,
          :hand,
          amount,
          amount,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard),
          timing: :simultaneous
        )
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
