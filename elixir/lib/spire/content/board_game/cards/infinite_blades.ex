defmodule Spire.Content.BoardGame.Cards.InfiniteBlades do
  @moduledoc """
  Infinite Blades and upgrade; Python cards/infinite_blades.py and pinned
  BGGreen/BGInfiniteBlades.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.InfiniteBlades, as: Ability
  def base, do: definition("BGInfinite Blades", 1, upgrade: upgraded())
  def upgraded, do: definition("BGInfinite Blades+", 2, [])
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
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
