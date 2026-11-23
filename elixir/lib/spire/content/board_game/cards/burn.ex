defmodule Spire.Content.BoardGame.Cards.Burn do
  @moduledoc "Burn; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Program, Trigger, Effect, Target}

  def base do
    Card.new("BGBurn", Quantity.literal(:energy, 0), :status, Program.sequence([]),
      rarity: :common,
      playable: false,
      exhaust_destination: :supply,
      tags: [:board_game_status],
      intrinsic: [
        Trigger.new(
          :card_turn_end,
          Effect.damage(Target.relative(:self), Quantity.literal(:damage, 1))
        )
      ]
    )
  end

  def definitions, do: [base()]
end
