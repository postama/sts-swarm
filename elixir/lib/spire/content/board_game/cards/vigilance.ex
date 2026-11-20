defmodule Spire.Content.BoardGame.Cards.Vigilance do
  @moduledoc """
  Solo Vigilance and upgrade; Python cards/vigilance.py and pinned BGPurple/BGVigilance.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Teammate Block selection and printed inspection pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGVigilance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGVigilance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        StanceChange.new(own, :calm)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [rarity: :basic, character: :watcher]
    )
  end
end
