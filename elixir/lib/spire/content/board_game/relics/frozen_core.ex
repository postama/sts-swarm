defmodule Spire.Content.BoardGame.Relics.FrozenCore do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    block = Effect.gain_block(owner, Quantity.literal(:block, 1))
    trigger = Trigger.new(:turn_end, block, actor: owner)
    Relic.new("BGFrozenCore", Power.new("BGFrozenCore", [trigger]))
  end
end
