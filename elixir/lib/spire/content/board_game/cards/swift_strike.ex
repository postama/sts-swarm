defmodule Spire.Content.BoardGame.Cards.SwiftStrike do
  @moduledoc "SwiftStrike and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGSwift Strike", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSwift Strike+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, amount)
      ]),
      options ++ [target: :enemy, contains_strike: true, rarity: :uncommon]
    )
  end
end
