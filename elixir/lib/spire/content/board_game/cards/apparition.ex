defmodule Spire.Content.BoardGame.Cards.Apparition do
  @moduledoc "Apparition and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.InvinciblePlayer, as: Ability
  def base, do: definition("BGGhostly", true, upgrade: upgraded())
  def upgraded, do: definition("BGGhostly+", false, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, ethereal, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      ),
      options ++ [destination: :exhaust, ethereal: ethereal, rarity: :uncommon]
    )
  end
end
