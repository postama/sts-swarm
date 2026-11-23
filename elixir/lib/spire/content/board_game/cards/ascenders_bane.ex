defmodule Spire.Content.BoardGame.Cards.AscendersBane do
  @moduledoc "Ascender's Bane; Python and imported text, fresh printed verification pending."
  alias Spire.{Card, Program, Quantity}

  def base do
    Card.new("BGAscendersBane", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      ethereal: true,
      purgeable: false
    )
  end

  def definitions, do: [base()]
end
