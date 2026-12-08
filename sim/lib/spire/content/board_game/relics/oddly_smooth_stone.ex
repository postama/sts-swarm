defmodule Spire.Content.BoardGame.Relics.OddlySmoothStone do
  @moduledoc false
  alias Spire.{ChoosePlayer, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    effect = Effect.gain_block(Target.relative(:chosen_player), Quantity.literal(:block, 2))
    body = ChoosePlayer.new(owner, effect, auto_single: true)
    trigger = Relic.die_trigger(owner, [4], body)
    Relic.new("BGOddly Smooth Stone", Power.new("BGOddly Smooth Stone", [trigger]))
  end
end
