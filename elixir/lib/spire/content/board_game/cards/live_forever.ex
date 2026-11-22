defmodule Spire.Content.BoardGame.Cards.LiveForever do
  @moduledoc "Wish's block alternative; Python/imported text, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGLiveForever", 10, upgrade: upgraded())
  def upgraded, do: definition("BGLiveForever+", 15, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :status,
      Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, amount)),
      options ++ [playable: false, rarity: :special]
    )
  end
end
