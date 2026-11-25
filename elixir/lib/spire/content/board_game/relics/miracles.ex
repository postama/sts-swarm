defmodule Spire.Content.BoardGame.Relics.Miracles do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    gain = Effect.gain_miracles(owner, Quantity.literal(:count, 1))
    trigger = Trigger.new(:combat_start, gain, actor: owner)

    Relic.new("BoardGame:BGMiracles", Power.new("BoardGame:BGMiracles", [trigger]),
      stored_resource: :miracles
    )
  end
end
