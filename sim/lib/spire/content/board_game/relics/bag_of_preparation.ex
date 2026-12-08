defmodule Spire.Content.BoardGame.Relics.BagOfPreparation do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.literal(:count, 2))
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGBag of Preparation", Power.new("BGBag of Preparation", [trigger]))
  end
end
