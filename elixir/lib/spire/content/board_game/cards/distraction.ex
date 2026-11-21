defmodule Spire.Content.BoardGame.Cards.Distraction do
  @moduledoc """
  Distraction and upgrade; Python cards/distraction.py and pinned BGGreen/BGDistraction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed-card verification remains pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Distraction, as: Ability
  def base, do: definition("BGDistraction", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDistraction+", 1, [])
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
        Quantity.literal(:count, 2)
      ),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
