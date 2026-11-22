defmodule Spire.Content.BoardGame.Cards.Setup do
  @moduledoc "Setup and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Quantity, Target, Effect}
  def base, do: definition("BGSetup", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSetup+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Effect.gain_energy(own, Quantity.literal(:energy, amount)),
      options ++ [destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
