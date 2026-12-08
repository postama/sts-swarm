defmodule Spire.Content.BoardGame.Cards.Injury do
  @moduledoc "Injury curse."
  alias Spire.{Card, Program, Quantity}

  def base do
    Card.new("BGInjury", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false
    )
  end

  def definitions, do: [base()]
end
