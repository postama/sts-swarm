defmodule Spire.Content.BoardGame.Cards.FireBreathing do
  @moduledoc "Fire Breathing and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.FireBreathing, as: Ability
  def base, do: definition("BGFire Breathing", 2, upgrade: upgraded())
  def upgraded, do: definition("BGFire Breathing+", 3, [])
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
