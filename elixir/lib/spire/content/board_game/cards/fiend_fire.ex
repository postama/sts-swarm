defmodule Spire.Content.BoardGame.Cards.FiendFire do
  @moduledoc "Fiend Fire and upgrade (grouped-hit rules per rulebook v2.30 p.14); printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGFiend Fire", 1, upgrade: upgraded())
  def upgraded, do: definition("BGFiend Fire+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.snapshot(
        Quantity.resource(own, :hand_count),
        Program.sequence([
          Program.transfer_all(own, :hand, :exhaust),
          Program.hits(
            own,
            [Target.relative(:target)],
            [Quantity.literal(:damage, damage)],
            Quantity.saved(:count)
          )
        ])
      ),
      options ++ [destination: :exhaust, target: :enemy, rarity: :rare, character: :ironclad]
    )
  end
end
