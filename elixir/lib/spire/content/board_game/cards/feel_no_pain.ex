defmodule Spire.Content.BoardGame.Cards.FeelNoPain do
  @moduledoc "Feel no Pain and upgrade; printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.FeelNoPain, as: Ability
  def base, do: definition("BGFeel No Pain", 1, upgrade: upgraded())
  def upgraded, do: definition("BGFeel No Pain+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options),
    do:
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
