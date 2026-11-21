defmodule Spire.Content.BoardGame.Cards.DarkEmbrace do
  @moduledoc "Dark Embrace and upgrade (Exhaust FAQ per rulebook v2.30 p.18); printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.DarkEmbrace, as: Ability
  def base, do: definition("BGDark Embrace", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDark Embrace+", 1, [])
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
