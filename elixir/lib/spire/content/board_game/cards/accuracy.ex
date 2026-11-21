defmodule Spire.Content.BoardGame.Cards.Accuracy do
  @moduledoc "Accuracy and upgrade; printed-card verification pending."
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
