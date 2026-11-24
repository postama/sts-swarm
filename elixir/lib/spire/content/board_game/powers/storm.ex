defmodule Spire.Content.BoardGame.Powers.Storm do
  @moduledoc false
  alias Spire.{Orbs, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Orbs.channel(owner, :lightning, Quantity.power(:stacks))
    Power.new("BGStormPower", [Trigger.new(:turn_start, body, actor: owner)])
  end
end
