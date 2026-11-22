defmodule Spire.Content.BoardGame.Cards.Decay do
  @moduledoc "Decay curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Effect, Target, Trigger}

  def base do
    Card.new("BGDecay", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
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
