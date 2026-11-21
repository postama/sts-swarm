defmodule Spire.Content.BoardGame.Cards.Distraction do
  @moduledoc "Distraction and upgrade; printed-card verification pending."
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
