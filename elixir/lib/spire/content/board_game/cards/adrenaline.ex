defmodule Spire.Content.BoardGame.Cards.Adrenaline do
  @moduledoc "Adrenaline and upgrade; printed-card verification pending."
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
