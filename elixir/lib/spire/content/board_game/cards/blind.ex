defmodule Spire.Content.BoardGame.Cards.Blind do
  @moduledoc "Blind and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGBlind", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBlind+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Effect.apply_weak(Target.relative(:target), Quantity.literal(:weak, amount)),
      options ++ [target: :enemy, destination: :exhaust, rarity: :uncommon]
    )
  end
end
