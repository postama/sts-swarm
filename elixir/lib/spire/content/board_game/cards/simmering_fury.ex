defmodule Spire.Content.BoardGame.Cards.SimmeringFury do
  @moduledoc """
  Simmering Fury and upgrade; Python cards/simmering_fury.py and pinned
  BGPurple/BGSimmeringFury.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.SimmeringFury, as: Ability
  def base, do: definition("BGSimmeringFury", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSimmeringFury+", 2, [])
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
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
