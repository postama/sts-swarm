defmodule Spire.Content.BoardGame.Cards.Adrenaline do
  @moduledoc """
  Adrenaline and upgrade; Python cards/adrenaline.py and pinned
  BGGreen/BGAdrenaline.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card verification remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGAdrenaline", 1, upgrade: upgraded())
  def upgraded, do: definition("BGAdrenaline+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, energy, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_energy(own, Quantity.literal(:energy, energy)),
        Effect.draw(own, Quantity.literal(:count, 2))
      ]),
      options ++ [destination: :exhaust, rarity: :rare, character: :silent]
    )
  end
end
