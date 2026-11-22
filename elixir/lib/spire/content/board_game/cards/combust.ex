defmodule Spire.Content.BoardGame.Cards.Combust do
  @moduledoc "Combust and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Combust, as: Ability
  def base, do: definition("BGCombust", 1, upgrade: upgraded())
  def upgraded, do: definition("BGCombust+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, stacks)
      ),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
