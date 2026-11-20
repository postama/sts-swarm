defmodule Spire.Content.BoardGame.Cards.Terror do
  @moduledoc """
  Terror and upgrade; Python cards/terror.py and pinned BGGreen/BGTerror.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed-card checks pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGTerror", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGTerror+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.apply_vulnerable(Target.relative(:target), Quantity.literal(:vulnerable, 1)),
      options ++ [target: :enemy, destination: destination, rarity: :uncommon, character: :silent]
    )
  end
end
