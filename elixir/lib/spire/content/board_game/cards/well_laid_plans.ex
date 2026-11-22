defmodule Spire.Content.BoardGame.Cards.WellLaidPlans do
  @moduledoc "Well-Laid Plans and upgrade; Python/imported Retain capacity, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.RetainCard
  def base, do: definition("BGWellLaidPlans", 1, upgrade: upgraded())
  def upgraded, do: definition("BGWellLaidPlans+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        RetainCard.definition(),
        Quantity.literal(:count, stacks)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :power,
      body,
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
