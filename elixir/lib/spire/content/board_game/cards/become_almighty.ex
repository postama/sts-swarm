defmodule Spire.Content.BoardGame.Cards.BecomeAlmighty do
  @moduledoc "Wish's strength alternative; Python/imported text, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGBecomeAlmighty", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBecomeAlmighty+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :status,
      Effect.gain_strength(Target.relative(:self), Quantity.literal(:strength, amount)),
      options ++ [playable: false, rarity: :special]
    )
  end
end
