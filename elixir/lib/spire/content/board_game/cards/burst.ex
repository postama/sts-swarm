defmodule Spire.Content.BoardGame.Cards.Burst do
  @moduledoc "Burst; imported copy prohibition and official p.19 waiting grants correct Python's active-grant gate."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Burst, as: Ability
  def base, do: definition("BGBurst", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBurst+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      )

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      body,
      options ++ [character: :silent, rarity: :rare, copyable: false]
    )
  end
end
