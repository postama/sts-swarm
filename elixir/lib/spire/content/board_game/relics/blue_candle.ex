defmodule Spire.Content.BoardGame.Relics.BlueCandle do
  @moduledoc false
  alias Spire.{CardMove, CardRef, ChooseCards, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    card = CardRef.relative(:chosen)
    move = CardMove.new(owner, card, :hand, :exhaust)

    body =
      ChooseCards.new(
        owner,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 2),
        move,
        timing: :simultaneous
      )

    activation = Relic.active(body, max_per_combat: 1)
    Relic.new("BGBlue Candle", Power.new("BGBlue Candle", [], active: activation))
  end
end
