defmodule Spire.Content.BoardGame.Relics.CaptainsWheel do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 3))
    trigger = Relic.die_trigger(owner, [3], body)
    Relic.new("BGCaptainsWheel", Power.new("BGCaptainsWheel", [trigger]))
  end
end
