defmodule Spire.Content.BoardGame.Cards.SadisticNature do
  @moduledoc "Sadistic Nature and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Sadistic, as: Ability
  def base, do: definition("BGSadistic Nature", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSadistic Nature+", 2, [])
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
      options ++ [rarity: :uncommon]
    )
  end
end
