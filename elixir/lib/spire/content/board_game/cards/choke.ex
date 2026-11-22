defmodule Spire.Content.BoardGame.Cards.Choke do
  @moduledoc "Choke and upgrade; Python/imported target-token scaling, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGChoke", 3, upgrade: upgraded())
  def upgraded, do: definition("BGChoke+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, base, options) do
    target = Target.relative(:target)

    amount =
      Quantity.add(
        Quantity.literal(:damage, base),
        Quantity.add(
          Quantity.as(:damage, Quantity.resource(target, :weak)),
          Quantity.as(:damage, Quantity.resource(target, :poison))
        )
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(Target.relative(:self), [target], [amount]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent]
    )
  end
end
