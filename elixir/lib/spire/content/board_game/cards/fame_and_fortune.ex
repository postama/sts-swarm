defmodule Spire.Content.BoardGame.Cards.FameAndFortune do
  @moduledoc "Wish's miracles alternative; Python/imported text, fresh printed check pending."
  alias Spire.{Card, Miracles, Quantity, Target}
  def base, do: definition("BGFameAndFortune", 4, upgrade: upgraded())
  def upgraded, do: definition("BGFameAndFortune+", 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :status,
      Miracles.card_gain(Target.relative(:self), Quantity.literal(:count, amount)),
      options ++ [playable: false, rarity: :special]
    )
  end
end
