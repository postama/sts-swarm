defmodule Spire.Content.BoardGame.Cards.Offering do
  @moduledoc """
  Offering and upgrade; pinned BGRed/BGOffering.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/offering.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGOffering", 3, upgrade: upgraded())
  def upgraded, do: definition("BGOffering+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.lose_hp(own, Quantity.literal(:hp, 1)),
        Effect.gain_energy(own, Quantity.literal(:energy, 2)),
        Effect.draw(own, Quantity.literal(:count, draw))
      ]),
      options ++ [destination: :exhaust, rarity: :rare, character: :ironclad]
    )
  end
end
