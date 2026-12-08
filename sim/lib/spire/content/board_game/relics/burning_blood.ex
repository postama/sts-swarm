defmodule Spire.Content.BoardGame.Relics.BurningBlood do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.heal(owner, Quantity.literal(:hp, 1))
    trigger = Trigger.new(:combat_end, body, actor: owner)
    Relic.new("BoardGame:BurningBlood", Power.new("BoardGame:BurningBlood", [trigger]))
  end
end
