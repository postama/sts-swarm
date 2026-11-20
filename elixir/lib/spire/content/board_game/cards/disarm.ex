defmodule Spire.Content.BoardGame.Cards.Disarm do
  @moduledoc """
  Disarm and upgrade; Python cards/disarm.py and pinned BGRed/BGDisarm.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed-card checks pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGDisarm", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDisarm+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, weak, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, weak)),
      options ++ [target: :enemy, destination: :exhaust, rarity: :uncommon, character: :ironclad]
    )
  end
end
