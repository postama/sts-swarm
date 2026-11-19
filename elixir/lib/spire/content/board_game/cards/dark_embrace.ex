defmodule Spire.Content.BoardGame.Cards.DarkEmbrace do
  @moduledoc """
  Dark Embrace Power card and upgrade. Costs/rarity from pinned
  cards/BGRed/BGDarkEmbrace.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Printed base/upgrade checks remain pending; the p.18 FAQ confirms its Exhaust interaction.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DarkEmbrace, as: Ability
  def base, do: definition("BGDark Embrace", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDark Embrace+", 1, [])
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
