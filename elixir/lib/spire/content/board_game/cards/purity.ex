defmodule Spire.Content.BoardGame.Cards.Purity do
  @moduledoc "Purity and upgrade; printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Quantity, Target}
  def base, do: definition("BGPurity", 3, upgrade: upgraded())
  def upgraded, do: definition("BGPurity+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, maximum, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, maximum),
        CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust),
        timing: :simultaneous
      ),
      options ++ [destination: :exhaust, rarity: :uncommon]
    )
  end
end
