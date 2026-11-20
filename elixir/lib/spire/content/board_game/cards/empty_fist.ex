defmodule Spire.Content.BoardGame.Cards.EmptyFist do
  @moduledoc """
  Empty Fist and upgrade; Python cards/empty_fist.py and pinned BGPurple/BGEmptyFist.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed-card checks pending.
  """
  alias Spire.{Card, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEmptyFist", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEmptyFist+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        StanceChange.new(own, :neutral)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :common, character: :watcher]
    )
  end
end
