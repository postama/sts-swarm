defmodule Spire.Content.BoardGame.Cards.Dazed do
  @moduledoc "Dazed."
  alias Spire.{Card, Quantity, Program}

  def base do
    Card.new("BGDazed", Quantity.literal(:energy, 0), :status, Program.sequence([]),
      rarity: :common,
      playable: false,
      ethereal: true,
      exhaust_destination: :supply,
      tags: [:board_game_status]
    )
  end

  def definitions, do: [base()]
end
