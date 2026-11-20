defmodule Spire.Content.BoardGame.Cards.EmptyMind do
  @moduledoc """
  Empty Mind and upgrade; Python cards/empty_mind.py and pinned BGPurple/BGEmptyMind.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed-card inspection remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEmptyMind", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEmptyMind+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, draw)),
        StanceChange.new(own, :neutral)
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
