defmodule Spire.Content.BoardGame.Relics.Orichalcum do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 1))
    empty = Condition.compare(:eq, Quantity.resource(owner, :block), Quantity.literal(:block, 0))
    trigger = Trigger.new(:turn_end, body, actor: owner, resolution_condition: empty)
    Relic.new("BGOrichalcum", Power.new("BGOrichalcum", [trigger]))
  end
end
