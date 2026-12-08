defmodule Spire.Content.BoardGame.Powers.Enraged do
  @moduledoc "After a player plays a Skill, that player takes ordinary blockable damage."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    player = Target.event(:actor)
    alive = Condition.compare(:gt, Quantity.resource(owner, :hp), Quantity.literal(:hp, 0))
    damage = Quantity.multiply(Quantity.literal(:damage, 1), Quantity.power(:stacks))

    Power.new("BGAnger", [
      Trigger.new(:skill_played, Effect.damage(player, damage),
        actor_role: :player,
        condition: alive,
        resolution_condition: alive
      )
    ])
  end
end
