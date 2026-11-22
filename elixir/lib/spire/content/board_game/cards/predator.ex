defmodule Spire.Content.BoardGame.Cards.Predator do
  @moduledoc "Predator and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target, Effect}
  def base, do: definition("BGPredator", 3, upgrade: upgraded())
  def upgraded, do: definition("BGPredator+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(own, [target], [Quantity.literal(:damage, amount)]),
        Effect.draw(own, Quantity.literal(:count, 2))
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
