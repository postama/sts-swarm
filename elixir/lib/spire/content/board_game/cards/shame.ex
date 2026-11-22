defmodule Spire.Content.BoardGame.Cards.Shame do
  @moduledoc "Shame curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Effect, Target, Trigger}

  def base do
    Card.new("BGShame", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      intrinsic: [
        Trigger.new(
          :card_turn_end,
          Effect.lose_block(Target.relative(:self), Quantity.literal(:block, 1))
        )
      ]
    )
  end

  def definitions, do: [base()]
end
