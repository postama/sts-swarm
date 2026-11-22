defmodule Spire.Content.BoardGame.Cards.TheBomb do
  @moduledoc "The Bomb and upgrade; Python/imported all-enemy countdown; fresh printed check pending."
  alias Spire.{Card, CardMove, CardRef, Quantity, Target, TimedPower}
  alias Spire.Content.BoardGame.Powers.TheBomb
  def base, do: definition("BGThe Bomb", TheBomb.definition(), upgrade: upgraded())
  def upgraded, do: definition("BGThe Bomb+", TheBomb.upgraded(), [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, power, options) do
    own = Target.relative(:self)

    body =
      TimedPower.new(
        own,
        power,
        Quantity.literal(:count, 3),
        CardMove.new(own, CardRef.relative(:source), :powers, :exhaust, :expiry),
        :expiry_only
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :power,
      body,
      options ++ [rarity: :rare]
    )
  end
end
