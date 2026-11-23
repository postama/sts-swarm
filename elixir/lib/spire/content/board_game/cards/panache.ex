defmodule Spire.Content.BoardGame.Cards.Panache do
  @moduledoc "Panache and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Panache, as: Ability
  def base, do: definition("BGPanache", 3, upgrade: upgraded())
  def upgraded, do: definition("BGPanache+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, stacks)
      ),
      options ++ [rarity: :uncommon]
    )
  end
end
