defmodule Spire.Content.BoardGame.Cards.GremlinHornGainEnergy do
  @moduledoc "GremlinHornGainEnergy; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Effect, Target}

  def base do
    Card.new(
      "BGGremlinHornGainEnergy",
      Quantity.literal(:energy, 0),
      :status,
      Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 1)),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
