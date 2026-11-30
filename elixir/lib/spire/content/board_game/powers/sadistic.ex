defmodule Spire.Content.BoardGame.Powers.Sadistic do
  @moduledoc "Damage to the recipient per actual added enemy token; Python/imported text reference, printed check pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    recipient = Target.event(:actor)
    living = Condition.compare(:gt, Quantity.resource(recipient, :hp), Quantity.literal(:hp, 0))

    amount =
      Quantity.multiply(
        Quantity.as(:damage, Quantity.power(:stacks)),
        Quantity.event_amount(:count)
      )

    Power.new("BGSadisticPower", [
      Trigger.new(:debuff_applied, Effect.damage_from(Target.relative(:self), recipient, amount),
        actor_role: :enemy,
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
