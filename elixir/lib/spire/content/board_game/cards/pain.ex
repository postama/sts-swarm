defmodule Spire.Content.BoardGame.Cards.Pain do
  @moduledoc "Pain curse; Python reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Effect, Target, Trigger, Condition}

  def base do
    Card.new("BGPain", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      intrinsic: [
        Trigger.new(
          :card_turn_end,
          Program.conditional(
            Condition.compare(
              :lte,
              Quantity.resource(Target.relative(:self), :hand_count),
              Quantity.literal(:count, 2)
            ),
            Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 1))
          )
        )
      ]
    )
  end

  def definitions, do: [base()]
end
