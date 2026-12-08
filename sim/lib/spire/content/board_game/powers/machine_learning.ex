defmodule Spire.Content.BoardGame.Powers.MachineLearning do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Effect.draw(owner, Quantity.power(:stacks))

    Power.new("MachineLearning", [Trigger.new(:turn_start, body, actor: owner)],
      trigger_resolution: :per_stack
    )
  end
end
