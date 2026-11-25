defmodule Spire.Content.BoardGame.Relics.HornCleat do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 1))
    trigger = Relic.die_trigger(owner, [1, 2], body)
    Relic.new("BGHornCleat", Power.new("BGHornCleat", [trigger]))
  end
end
