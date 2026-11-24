defmodule Spire.Content.BoardGame.Powers.Heatsinks do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.power(:stacks))
    Power.new("Heatsink", [Trigger.new(:power_played, body, actor: owner)])
  end
end
