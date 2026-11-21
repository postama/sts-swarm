defmodule Spire.Content.BoardGame.Cards.DeadlyPoison do
  @moduledoc "Deadly Poison and upgrade; printed-card verification pending."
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
