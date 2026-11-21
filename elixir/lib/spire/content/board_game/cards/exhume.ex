defmodule Spire.Content.BoardGame.Cards.Exhume do
  @moduledoc "Exhume and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, CardMove, CardRef, ChooseCards, Quantity, Target}
  def base, do: definition("BGExhume", 1, upgrade: upgraded())
  def upgraded, do: definition("BGExhume+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      ChooseCards.new(
        own,
        :exhaust,
        one,
        one,
        CardMove.new(own, CardRef.relative(:chosen), :exhaust, :hand),
        filter: CardFilter.flag(:recoverable_from_exhaust)
      ),
      options ++
        [
          destination: :exhaust,
          recoverable_from_exhaust: false,
          rarity: :rare,
          character: :ironclad
        ]
    )
  end
end
