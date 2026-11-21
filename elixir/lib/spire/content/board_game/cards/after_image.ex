defmodule Spire.Content.BoardGame.Cards.AfterImage do
  @moduledoc "After Image and upgrade; printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.AfterImage, as: Ability
  def base, do: definition("BGAfterImage", 1, upgrade: upgraded())
  def upgraded, do: definition("BGAfterImage+", 0, [])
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
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
