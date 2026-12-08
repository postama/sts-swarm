defmodule Spire.Content.BoardGame.Powers.Heatsinks do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition, do: power("Heatsink", 2)
  def upgraded, do: power("Heatsink+", 3)

  defp power(key, amount) do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.literal(:count, amount))

    Power.new(key, [Trigger.new(:power_played, body, actor: owner)],
      trigger_resolution: :per_stack
    )
  end
end
