defmodule Spire.Content.BoardGame.Cards.Foresight do
  @moduledoc """
  Foresight and upgrade; Python cards/foresight.py, imported localization and pinned
  BGPurple/BGForesight.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card inspection remains pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Foresight, as: Ability
  def base, do: definition("BGForesight", 3, upgrade: upgraded())
  def upgraded, do: definition("BGForesight+", 4, [])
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
