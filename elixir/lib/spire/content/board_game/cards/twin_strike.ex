defmodule Spire.Content.BoardGame.Cards.TwinStrike do
  @moduledoc "Twin Strike and upgrade (base printed card per rulebook v2.30 p.14; upgrade verification pending)."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGTwin Strike", 1, upgrade: upgraded())
  def upgraded, do: definition("BGTwin Strike+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, damage)],
        Quantity.literal(:count, 2)
      ),
      options ++ [target: :enemy, rarity: :common, character: :ironclad, contains_strike: true]
    )
  end
end
