defmodule Spire.Content.BoardGame.Cards.Regret do
  @moduledoc "Regret curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity}

  def base do
    Card.new("BGRegret", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      retain: true
    )
  end

  def definitions, do: [base()]
end
