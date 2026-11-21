defmodule Spire.Content.BoardGame.Cards.Accuracy do
  @moduledoc """
  Accuracy and upgrade; Python cards/accuracy.py and pinned BGGreen/BGAccuracy.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed-card verification remains pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Accuracy, as: Ability
  def base, do: definition("BGAccuracy", 1, upgrade: upgraded())
  def upgraded, do: definition("BGAccuracy+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      ),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
