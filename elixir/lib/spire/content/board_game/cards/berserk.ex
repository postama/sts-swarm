defmodule Spire.Content.BoardGame.Cards.Berserk do
  @moduledoc "Berserk and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Berserk, as: Ability
  def base, do: definition("BGBerserk", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBerserk+", 2, [])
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
