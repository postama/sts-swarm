defmodule Spire.Content.BoardGame.Cards.Madness do
  @moduledoc "Madness and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.FreeCard, as: Ability
  def base, do: definition("BGMadness", false, upgrade: upgraded())
  def upgraded, do: definition("BGMadness+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, retain, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      ),
      options ++ [retain: retain, destination: :exhaust, rarity: :uncommon]
    )
  end
end
