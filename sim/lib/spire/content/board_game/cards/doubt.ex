defmodule Spire.Content.BoardGame.Cards.Doubt do
  @moduledoc "Doubt curse."
  alias Spire.{Card, Program, Quantity, Effect, Target, Trigger}

  def base do
    Card.new("BGDoubt", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      intrinsic: [
        Trigger.new(
          :card_turn_end,
          Effect.apply_weak(Target.relative(:self), Quantity.literal(:weak, 1))
        )
      ]
    )
  end

  def definitions, do: [base()]
end
