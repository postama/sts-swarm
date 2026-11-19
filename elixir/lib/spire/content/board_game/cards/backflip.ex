defmodule Spire.Content.BoardGame.Cards.Backflip do
  @moduledoc """
  Backflip and upgrade; pinned BGGreen/BGBackflip.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/backflip.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGBackflip", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBackflip+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Effect.draw(own, Quantity.literal(:count, 2))
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
