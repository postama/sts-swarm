defmodule Spire.Content.BoardGame.Cards.BladeDance do
  @moduledoc """
  Blade Dance and upgrade; Python cards/blade_dance.py and pinned BGGreen/BGBladeDance.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed-card verification remains pending.
  """
  alias Spire.{Card, Quantity, Shivs, Target}
  def base, do: definition("BGBladeDance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBladeDance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, tokens, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Shivs.gain(Target.relative(:self), Quantity.literal(:count, tokens)),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
