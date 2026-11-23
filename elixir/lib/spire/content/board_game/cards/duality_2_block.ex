defmodule Spire.Content.BoardGame.Cards.Duality2Block do
  @moduledoc "Duality2Block; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Effect, Target}

  def base do
    Card.new(
      "BGDuality2Block",
      Quantity.literal(:energy, 0),
      :status,
      Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2)),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
