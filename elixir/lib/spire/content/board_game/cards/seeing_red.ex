defmodule Spire.Content.BoardGame.Cards.SeeingRed do
  @moduledoc "Seeing Red and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGSeeing Red", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSeeing Red+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 2)),
      options ++ [destination: :exhaust, rarity: :common, character: :ironclad]
    )
  end
end
