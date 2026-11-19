defmodule Spire.Content.BoardGame.Cards.Finesse do
  @moduledoc """
  Finesse and upgrade; pinned BGColorless/BGFinesse.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/finesse.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGFinesse", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFinesse+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, 1)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [destination: destination, rarity: :uncommon]
    )
  end
end
