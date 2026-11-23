defmodule Spire.Content.BoardGame.Cards.HandOfGreed do
  @moduledoc "Hand of Greed; Python/imported ten-Gold threshold, fresh printed values pending."
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGHandOfGreed", 3, upgrade: upgraded())
  def upgraded, do: definition("BGHandOfGreed+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)
    rich = Condition.compare(:gte, Quantity.resource(own, :gold), Quantity.literal(:gold, 10))

    extra =
      Quantity.conditional(rich, Quantity.literal(:damage, bonus), Quantity.literal(:damage, 0))

    damage = Quantity.add(Quantity.literal(:damage, 4), extra)
    body = Program.hits(own, [Target.relative(:target)], [damage])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :rare]
    )
  end
end
