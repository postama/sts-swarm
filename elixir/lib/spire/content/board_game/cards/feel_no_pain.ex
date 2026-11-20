defmodule Spire.Content.BoardGame.Cards.FeelNoPain do
  @moduledoc """
  Feel No Pain and upgrade; Python cards/feel_no_pain.py and pinned
  BGRed/BGFeelNoPain.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card verification remains pending.
  """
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
