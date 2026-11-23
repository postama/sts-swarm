defmodule Spire.Content.BoardGame.Cards.GremlinHornDrawACard do
  @moduledoc "GremlinHornDrawACard; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Effect, Target}

  def base do
    Card.new(
      "BGGremlinHornDrawACard",
      Quantity.literal(:energy, 0),
      :status,
      Effect.draw(Target.relative(:self), Quantity.literal(:count, 1)),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
