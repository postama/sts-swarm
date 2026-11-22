defmodule Spire.Content.BoardGame.Cards.Juggernaut do
  @moduledoc "Juggernaut and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Juggernaut, as: Ability
  def base, do: definition("BGJuggernaut", 1, upgrade: upgraded())
  def upgraded, do: definition("BGJuggernaut+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, stacks)
      ),
      options ++ [rarity: :rare, character: :ironclad]
    )
  end
end
