defmodule Spire.Content.BoardGame.Powers.Storm do
  @moduledoc false
  alias Spire.{Orbs, Power, Quantity, Target, Trigger}

  def definition, do: power("BGStormPower", 1)
  def upgraded, do: power("BGStormPower+", 2)

  defp power(key, amount) do
    owner = Target.relative(:self)
    body = Orbs.channel(owner, :lightning, Quantity.literal(:count, amount))
    Power.new(key, [Trigger.new(:turn_start, body, actor: owner)], trigger_resolution: :per_stack)
  end
end
