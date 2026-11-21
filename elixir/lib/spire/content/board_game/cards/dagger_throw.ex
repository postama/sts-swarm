defmodule Spire.Content.BoardGame.Cards.DaggerThrow do
  @moduledoc "Dagger Throw and upgrade; printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Effect, Program, Quantity, Target}
  def base, do: definition("BGDaggerThrow", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDaggerThrow+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Effect.draw(own, one),
        ChooseCards.new(
          own,
          :hand,
          one,
          one,
          CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard),
          timing: :simultaneous
        )
      ]),
      options ++ [target: :enemy, rarity: :common, character: :silent]
    )
  end
end
