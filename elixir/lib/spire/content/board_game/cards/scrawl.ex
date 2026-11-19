defmodule Spire.Content.BoardGame.Cards.Scrawl do
  @moduledoc """
  Scrawl and upgrade; pinned BGPurple/BGScrawl.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/scrawl.py.
  Independent printed checks remain pending.
  """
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
