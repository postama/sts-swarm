defmodule Spire.Content.BoardGame.Relics.Lantern do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGLantern", Power.new("BGLantern", [trigger]))
  end
end
