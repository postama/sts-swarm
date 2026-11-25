defmodule Spire.Content.BoardGame.Relics.Anchor do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.gain_block(owner, Quantity.literal(:block, 2))
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGAnchor", Power.new("BGAnchor", [trigger]))
  end
end
