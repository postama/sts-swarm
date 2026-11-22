defmodule Spire.Content.BoardGame.Cards.Barricade do
  @moduledoc "Barricade and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Barricade, as: Ability
  def base, do: definition("BGBarricade", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBarricade+", 1, [])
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
