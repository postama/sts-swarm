defmodule Spire.Content.BoardGame.Cards.Slimed do
  @moduledoc "Slimed."
  alias Spire.{Card, Quantity, Program}

  def base do
    Card.new("BGSlimed", Quantity.literal(:energy, 1), :status, Program.sequence([]),
      rarity: :common,
      destination: :exhaust,
      exhaust_destination: :supply,
      tags: [:board_game_status]
    )
  end

  def definitions, do: [base()]
end
