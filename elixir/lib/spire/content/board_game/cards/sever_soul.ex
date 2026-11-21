defmodule Spire.Content.BoardGame.Cards.SeverSoul do
  @moduledoc "Sever Soul and upgrade; printed-card verification pending."
  alias Spire.{Card, CardMove, CardRef, ChooseCards, Program, Quantity, Target}
  def base, do: definition("BGSever Soul", 3, 1, upgrade: upgraded())
  def upgraded, do: definition("BGSever Soul+", 4, 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, maximum, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        ChooseCards.new(
          own,
          :hand,
          Quantity.literal(:count, 1),
          Quantity.literal(:count, maximum),
          CardMove.new(own, CardRef.relative(:chosen), :hand, :exhaust),
          timing: :simultaneous
        )
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :ironclad]
    )
  end
end
