defmodule Spire.Content.BoardGame.Relics.BlackBlood do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.heal(owner, Quantity.literal(:hp, 2))
    trigger = Trigger.new(:combat_end, body, actor: owner)
    Relic.new("BGBlack Blood", Power.new("BGBlack Blood", [trigger]))
  end
end
