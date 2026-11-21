defmodule Spire.Content.BoardGame.Cards.Scrawl do
  @moduledoc "Scrawl and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGScrawl", 1, upgrade: upgraded())
  def upgraded, do: definition("BGScrawl+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, cost),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, 5)),
        options ++ [destination: :exhaust, rarity: :rare, character: :watcher]
      )
end
