defmodule Spire.Content.BoardGame.Relics.Pocketwatch do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.literal(:count, 3))
    trigger = Relic.die_trigger(owner, [3], body)
    Relic.new("BGPocketwatch", Power.new("BGPocketwatch", [trigger]))
  end
end
