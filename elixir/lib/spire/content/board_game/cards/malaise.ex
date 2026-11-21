defmodule Spire.Content.BoardGame.Cards.Malaise do
  @moduledoc """
  Malaise and upgrade; Python cards/malaise.py and pinned card/action Java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Fresh printed checks remain pending.
  """
  alias Spire.{Card, CardCost, Effect, Program, Quantity, Target}
  def base, do: definition("BGMalaise", 0, upgrade: upgraded())
  def upgraded, do: definition("BGMalaise+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    amount = Quantity.add(Quantity.played_card(:x_energy), Quantity.literal(:energy, bonus))

    Card.new(
      key,
      CardCost.x(),
      :skill,
      Program.sequence([
        Effect.apply_weak(Target.relative(:target), Quantity.as(:weak, amount)),
        Effect.apply_poison(Target.relative(:target), Quantity.as(:poison, amount))
      ]),
      options ++ [target: :enemy, destination: :exhaust, rarity: :rare, character: :silent]
    )
  end
end
