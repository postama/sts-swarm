defmodule Spire.Content.BoardGame.Powers.Envenom do
  @moduledoc """
  Attack-hit Poison; Python powers/envenom.py and pinned powers/BGEnvenomPower.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Fresh printed checks remain pending.
  """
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
