defmodule Spire.Content.BoardGame.Cards.BattleHymn do
  @moduledoc "Battle Hymn and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.BattleHymn, as: Ability
  def base, do: definition("BGBattleHymn", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBattleHymn+", 2, [])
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
