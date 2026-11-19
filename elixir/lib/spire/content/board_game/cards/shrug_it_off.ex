defmodule Spire.Content.BoardGame.Cards.ShrugItOff do
  @moduledoc """
  Shrug It Off and upgrade; pinned BGRed/BGShrugItOff.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/shrug_it_off.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGShrug It Off", 2, upgrade: upgraded())
  def upgraded, do: definition("BGShrug It Off+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :common, character: :ironclad]
    )
  end
end
