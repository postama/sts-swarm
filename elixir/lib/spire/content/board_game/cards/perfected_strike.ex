defmodule Spire.Content.BoardGame.Cards.PerfectedStrike do
  @moduledoc "PerfectedStrike and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target, CardFilter}
  def base, do: definition("BGPerfected Strike", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPerfected Strike+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(own, [target], [
        Quantity.add(
          Quantity.literal(:damage, 3),
          Quantity.as(
            :damage,
            Quantity.scale(
              Quantity.card_count(own, :hand, CardFilter.flag(:contains_strike)),
              amount
            )
          )
        )
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :ironclad, contains_strike: true]
    )
  end
end
