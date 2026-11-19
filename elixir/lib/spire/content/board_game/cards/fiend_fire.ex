defmodule Spire.Content.BoardGame.Cards.FiendFire do
  @moduledoc """
  Fiend Fire and upgrade; pinned BGRed/BGFiendFire.java and actions/BGFiendFireAction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/fiend_fire.py.
  Printed card checks remain pending; rulebook p.14 supplies grouped-hit rules.
  """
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
