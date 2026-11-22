defmodule Spire.Content.BoardGame.Cards.Writhe do
  @moduledoc "Writhe curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity}

  def base do
    Card.new("BGWrithe", Quantity.literal(:energy, 1), :curse, Program.sequence([]),
      rarity: :curse,
      destination: :exhaust
    )
  end

  def definitions, do: [base()]
end
