defmodule Spire.Content.BoardGame.Relics.TungstenRod do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 3))
    trigger = Relic.die_trigger(owner, [5], body)
    Relic.new("BGTungstenRod", Power.new("BGTungstenRod", [trigger]))
  end
end
