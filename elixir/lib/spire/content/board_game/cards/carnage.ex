defmodule Spire.Content.BoardGame.Cards.Carnage do
  @moduledoc "Carnage and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGCarnage", 4, upgrade: upgraded())
  def upgraded, do: definition("BGCarnage+", 6, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 2),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, damage)
        ]),
        options ++ [target: :enemy, ethereal: true, rarity: :uncommon, character: :ironclad]
      )
end
