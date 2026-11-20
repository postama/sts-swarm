defmodule Spire.Content.BoardGame.Cards.Inflame do
  @moduledoc """
  Inflame and upgrade; pinned BGRed/BGInflame.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/inflame.py.
  Printed-card verification remains pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGInflame", 2, upgrade: upgraded())
  def upgraded, do: definition("BGInflame+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, cost),
        :power,
        Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, 1)),
        options ++ [rarity: :uncommon, character: :ironclad]
      )
end
