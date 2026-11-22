defmodule Spire.Content.BoardGame.Cards.Trip do
  @moduledoc "Trip and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGTrip", 2, upgrade: upgraded())
  def upgraded, do: definition("BGTrip+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Effect.apply_vulnerable(Target.relative(:target), Quantity.literal(:vulnerable, amount)),
      options ++ [target: :enemy, destination: :exhaust, rarity: :uncommon]
    )
  end
end
