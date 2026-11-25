defmodule Spire.Content.BoardGame.Relics.BloodVial do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.heal(owner, Quantity.literal(:hp, 1))
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGBlood Vial", Power.new("BGBlood Vial", [trigger]))
  end
end
