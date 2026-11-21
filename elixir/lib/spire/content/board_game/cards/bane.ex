defmodule Spire.Content.BoardGame.Cards.Bane do
  @moduledoc "Bane and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGBane", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBane+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    poisoned =
      Condition.compare(:gt, Quantity.resource(target, :poison), Quantity.literal(:poison, 0))

    bonus =
      Quantity.conditional(poisoned, Quantity.literal(:damage, 2), Quantity.literal(:damage, 0))

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(own, [target], [Quantity.add(Quantity.literal(:damage, damage), bonus)]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
