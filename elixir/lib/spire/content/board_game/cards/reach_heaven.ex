defmodule Spire.Content.BoardGame.Cards.ReachHeaven do
  @moduledoc "Reach Heaven and upgrade; Python/imported Miracle scaling, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGReachHeaven", 1, upgrade: upgraded())
  def upgraded, do: definition("BGReachHeaven+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, multiplier, options) do
    own = Target.relative(:self)

    amount =
      Quantity.add(
        Quantity.literal(:damage, 2),
        Quantity.as(:damage, Quantity.scale(Quantity.resource(own, :miracles), multiplier))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(own, [Target.relative(:target)], [amount]),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
