defmodule Spire.Content.BoardGame.Cards.Corruption do
  @moduledoc "Corruption and upgrade; Python reference, imported localization absent and fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Corruption, as: Ability
  def base, do: definition("BGCorruption", 3, upgrade: upgraded())
  def upgraded, do: definition("BGCorruption+", 2, [])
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
      options ++ [rarity: :rare, character: :ironclad]
    )
  end
end
