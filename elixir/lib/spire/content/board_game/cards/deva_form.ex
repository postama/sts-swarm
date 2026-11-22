defmodule Spire.Content.BoardGame.Cards.DevaForm do
  @moduledoc "Deva Form and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DevaForm, as: Ability
  def base, do: definition("BGDevaForm", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDevaForm+", 2, [])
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
      options ++ [rarity: :rare, character: :watcher]
    )
  end
end
