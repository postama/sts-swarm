defmodule Spire.Content.BoardGame.Cards.Impervious do
  @moduledoc """
  Impervious and upgrade; pinned BGRed/BGImpervious.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/impervious.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGImpervious", 6, upgrade: upgraded())
  def upgraded, do: definition("BGImpervious+", 8, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 2),
        :skill,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, block)),
        options ++ [destination: :exhaust, rarity: :rare, character: :ironclad]
      )
end
