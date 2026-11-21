defmodule Spire.Content.BoardGame.Cards.Catalyst do
  @moduledoc """
  Catalyst and upgrade; Python cards/catalyst.py and pinned BGGreen/BGCatalyst.java
  plus BGDoublePoisonAction.java/BGTriplePoisonAction.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed checks remain pending.
  """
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
