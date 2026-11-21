defmodule Spire.Content.BoardGame.Cards.DeadlyPoison do
  @moduledoc """
  Deadly Poison and upgrade; Python cards/deadly_poison.py and pinned
  BGGreen/BGDeadlyPoison.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGDeadlyPoison", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDeadlyPoison+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      Effect.apply_poison(Target.relative(:target), Quantity.literal(:poison, 1)),
      options ++ [target: :enemy, rarity: :common, character: :silent]
    )
  end
end
