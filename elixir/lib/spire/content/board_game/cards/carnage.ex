defmodule Spire.Content.BoardGame.Cards.Carnage do
  @moduledoc """
  Carnage and upgrade; pinned BGRed/BGCarnage.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/carnage.py.
  Independent printed-card checks remain pending.
  """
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
