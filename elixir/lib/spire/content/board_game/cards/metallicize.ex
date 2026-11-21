defmodule Spire.Content.BoardGame.Cards.Metallicize do
  @moduledoc "Metallicize and upgrade; printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Metallicize, as: Ability
  def base, do: definition("BGMetallicize", 1, upgrade: upgraded())
  def upgraded, do: definition("BGMetallicize+", 0, [])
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
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
