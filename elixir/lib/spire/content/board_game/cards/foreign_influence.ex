defmodule Spire.Content.BoardGame.Cards.ForeignInfluence do
  @moduledoc "ForeignInfluence and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGForeignInfluence", 3, upgrade: upgraded())
  def upgraded, do: definition("BGForeignInfluence+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(own, [target], [Quantity.literal(:damage, amount)]),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
