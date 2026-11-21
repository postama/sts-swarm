defmodule Spire.Content.BoardGame.Powers.Envenom do
  @moduledoc "Attack-hit Poison application; printed-card verification pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    target = Target.event(:target)
    living = Condition.compare(:gt, Quantity.resource(target, :hp), Quantity.literal(:hp, 0))

    Power.new("BoardGame:BGEnvenomPower", [
      Trigger.new(
        :hit_dealt,
        Effect.apply_poison(target, Quantity.as(:poison, Quantity.power(:stacks))),
        actor: Target.relative(:self),
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
