defmodule Spire.Content.BoardGame.Cards.Bludgeon do
  @moduledoc "Bludgeon and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGBludgeon", 7, upgrade: upgraded())
  def upgraded, do: definition("BGBludgeon+", 10, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 3),
        :attack,
        Program.hits(Target.relative(:self), [Target.relative(:target)], [
          Quantity.literal(:damage, damage)
        ]),
        options ++ [target: :enemy, rarity: :rare, character: :ironclad]
      )
end
