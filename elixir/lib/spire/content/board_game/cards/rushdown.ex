defmodule Spire.Content.BoardGame.Cards.Rushdown do
  @moduledoc """
  Rushdown and upgrade; Python cards/rushdown.py and pinned BGPurple/BGRushdown.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed-card checks remain pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Rushdown, as: Ability
  def base, do: definition("BGRushdown", 2, upgrade: upgraded())
  def upgraded, do: definition("BGRushdown+", 3, [])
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
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
