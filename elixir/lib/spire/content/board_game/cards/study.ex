defmodule Spire.Content.BoardGame.Cards.Study do
  @moduledoc "Study and upgrade; Python/imported text reference, printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Study, as: Ability
  def base, do: definition("BGStudy", 2, upgrade: upgraded())
  def upgraded, do: definition("BGStudy+", 1, [])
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
        Quantity.literal(:count, 2)
      ),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
