defmodule Spire.Content.BoardGame.Relics.Calipers do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    leftover = Quantity.turn_stat(owner, :leftover_block)
    body = Effect.gain_block(owner, Quantity.as(:block, leftover))
    condition = Condition.compare(:gt, leftover, Quantity.literal(:count, 0))
    active = Relic.active(body, max_per_combat: 1, condition: condition)
    Relic.new("BGCalipers", Power.new("BGCalipers", [], active: active))
  end
end
