defmodule Spire.Content.BoardGame.Cards.SneckoEyeDrawTwoCards do
  @moduledoc "Snecko Eye draw-two option body."
  alias Spire.{Card, Effect, Quantity, Target}

  def base do
    Card.new(
      "BGSneckoEyeDrawTwoCards",
      Quantity.literal(:energy, 0),
      :status,
      Effect.draw(Target.relative(:self), Quantity.literal(:count, 2)),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
