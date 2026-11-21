defmodule Spire.Content.BoardGame.Cards.Terror do
  @moduledoc "Terror and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGTerror", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGTerror+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.apply_vulnerable(Target.relative(:target), Quantity.literal(:vulnerable, 1)),
      options ++ [target: :enemy, destination: destination, rarity: :uncommon, character: :silent]
    )
  end
end
