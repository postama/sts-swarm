defmodule Spire.Content.BoardGame.Cards.WildStrike do
  @moduledoc "Wild Strike and upgrade; Daze shortages take available copies without stopping resolution."
  alias Spire.{Card, CardSupply, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed
  def base, do: definition("BGWild Strike", 3, upgrade: upgraded())
  def upgraded, do: definition("BGWild Strike+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        CardSupply.new(own, Dazed.base(), Quantity.literal(:count, 1))
      ]),
      options ++ [target: :enemy, contains_strike: true, rarity: :common, character: :ironclad]
    )
  end
end
