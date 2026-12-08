defmodule Spire.Content.BoardGame.Cards.Doppelganger do
  @moduledoc "Doppelganger and upgrade; current-cost matching follows the user's rules clarification."
  alias Spire.{Card, CardCost, CardRef, Condition, HistoryCopy, Quantity, Target}
  def base, do: definition("BGDoppelganger", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGDoppelganger+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)
    x = Quantity.played_card(:x_energy)

    Card.new(
      key,
      CardCost.x(),
      :skill,
      HistoryCopy.new(own, x),
      options ++
        [
          destination: destination,
          rarity: :rare,
          character: :silent,
          play_condition: Condition.history_match(own, x, CardRef.relative(:source))
        ]
    )
  end
end
