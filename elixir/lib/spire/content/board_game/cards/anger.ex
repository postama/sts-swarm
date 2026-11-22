defmodule Spire.Content.BoardGame.Cards.Anger do
  @moduledoc "Anger and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Quantity, Target, Program}
  def base, do: definition("BGAnger", 1, upgrade: upgraded())
  def upgraded, do: definition("BGAnger+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, amount)]),
      options ++ [target: :enemy, destination: :draw, rarity: :common, character: :ironclad]
    )
  end
end
