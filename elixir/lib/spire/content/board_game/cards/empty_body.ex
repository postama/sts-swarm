defmodule Spire.Content.BoardGame.Cards.EmptyBody do
  @moduledoc """
  Empty Body and upgrade; Python cards/empty_body.py and pinned BGPurple/BGEmptyBody.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed-card inspection remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGEmptyBody", 2, upgrade: upgraded())
  def upgraded, do: definition("BGEmptyBody+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        StanceChange.new(own, :neutral)
      ]),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
