defmodule Spire.Content.BoardGame.Cards.Eruption do
  @moduledoc """
  Eruption and upgrade; Python cards/eruption.py and pinned BGPurple/BGEruption.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed-card checks pending.
  """
  alias Spire.{Card, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEruption", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEruption+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 2)]),
        StanceChange.new(own, :wrath)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :basic, character: :watcher]
    )
  end
end
