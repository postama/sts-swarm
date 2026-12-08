defmodule Spire.Content.BoardGame.Potions.Elixir do
  @moduledoc false
  alias Spire.{CardMove, CardRef, ChooseCards, Potion, Quantity, Target}

  def definition do
    self = Target.relative(:self)
    exhaust = CardMove.new(self, CardRef.relative(:chosen), :hand, :exhaust)

    choice =
      ChooseCards.new(
        self,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 3),
        exhaust,
        timing: :simultaneous
      )

    Potion.new("BGElixirPotion", body: choice)
  end
end
