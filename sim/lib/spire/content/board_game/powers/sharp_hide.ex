defmodule Spire.Content.BoardGame.Powers.SharpHide do
  @moduledoc "A player who completes an Attack takes damage while the enemy is defending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner_hp = Quantity.resource(Target.relative(:self), :hp)
    alive = Condition.compare(:gt, owner_hp, Quantity.literal(:hp, 0))
    retaliation = Effect.damage(Target.event(:actor), Quantity.literal(:damage, 1))

    Power.new(
      "Sharp Hide",
      [
        Trigger.new(:attack_played, retaliation,
          actor_role: :player,
          condition: alive,
          resolution_condition: alive
        )
      ],
      max_stacks: 1
    )
  end
end
