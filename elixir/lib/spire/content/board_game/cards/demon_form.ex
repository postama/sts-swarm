defmodule Spire.Content.BoardGame.Cards.DemonForm do
  @moduledoc "Demon Form and upgrade; printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DemonForm, as: Ability
  def base, do: definition("BGDemon Form", 3, upgrade: upgraded())
  def upgraded, do: definition("BGDemon Form+", 2, [])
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
