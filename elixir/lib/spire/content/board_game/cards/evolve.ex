defmodule Spire.Content.BoardGame.Cards.Evolve do
  @moduledoc "Evolve and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Evolve, as: Ability
  def base, do: definition("BGEvolve", 1, upgrade: upgraded())
  def upgraded, do: definition("BGEvolve+", 0, [])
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
        Quantity.literal(:count, 1)
      ),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
