defmodule Spire.Content.BoardGame.Potions.LiquidMemories do
  @moduledoc false
  alias Spire.{CardCostGrant, CardMove, CardRef, ChooseCards, Potion, Program, Quantity, Target}

  def definition do
    self = Target.relative(:self)
    card = CardRef.relative(:chosen)

    retrieve =
      Program.sequence([
        CardMove.new(self, card, :discard, :hand),
        CardCostGrant.new(self, card)
      ])

    one = Quantity.literal(:count, 1)
    Potion.new("BGLiquidMemories", body: ChooseCards.new(self, :discard, one, one, retrieve))
  end
end
