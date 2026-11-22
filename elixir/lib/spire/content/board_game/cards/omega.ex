defmodule Spire.Content.BoardGame.Cards.Omega do
  @moduledoc "Omega and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Omega, as: Ability
  def base, do: definition("BGOmega", 5, upgrade: upgraded())
  def upgraded, do: definition("BGOmega+", 6, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 3),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, stacks)
      ),
      options ++ [rarity: :rare, character: :watcher]
    )
  end
end
