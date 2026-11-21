defmodule Spire.Content.BoardGame.Cards.Catalyst do
  @moduledoc "Catalyst and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGCatalyst", 1, upgrade: upgraded())
  def upgraded, do: definition("BGCatalyst+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, additional_multiplier, options) do
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.apply_poison(
        target,
        Quantity.scale(Quantity.resource(target, :poison), additional_multiplier)
      ),
      options ++ [target: :enemy, destination: :exhaust, rarity: :uncommon, character: :silent]
    )
  end
end
