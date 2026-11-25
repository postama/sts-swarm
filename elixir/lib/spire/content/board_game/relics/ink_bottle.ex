defmodule Spire.Content.BoardGame.Relics.InkBottle do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.literal(:count, 1))
    trigger = Relic.die_trigger(owner, [5, 6], body)
    Relic.new("BGInkBottle", Power.new("BGInkBottle", [trigger]))
  end
end
