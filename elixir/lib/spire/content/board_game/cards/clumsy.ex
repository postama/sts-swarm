defmodule Spire.Content.BoardGame.Cards.Clumsy do
  @moduledoc "Clumsy curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity}

  def base do
    Card.new("BGClumsy", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      ethereal: true
    )
  end

  def definitions, do: [base()]
end
