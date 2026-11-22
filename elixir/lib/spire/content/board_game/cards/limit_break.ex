defmodule Spire.Content.BoardGame.Cards.LimitBreak do
  @moduledoc "LimitBreak and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGLimit Break", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGLimit Break+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.gain_strength(
        Target.relative(:self),
        Quantity.resource(Target.relative(:self), :strength)
      ),
      options ++ [destination: amount, rarity: :rare, character: :ironclad]
    )
  end
end
