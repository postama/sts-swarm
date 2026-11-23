defmodule Spire.Content.BoardGame.Cards.Mayhem do
  @moduledoc "Mayhem and upgrade; Python/imported once-per-turn text, fresh printed values pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Mayhem, as: Ability
  def base, do: definition("BGMayhem", 2, upgrade: upgraded())
  def upgraded, do: definition("BGMayhem+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      )

    Card.new(key, Quantity.literal(:energy, cost), :power, body, options ++ [rarity: :rare])
  end
end
