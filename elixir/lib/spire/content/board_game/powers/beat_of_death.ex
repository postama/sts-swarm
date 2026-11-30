defmodule Spire.Content.BoardGame.Powers.BeatOfDeath do
  @moduledoc "At the end of the player turn, the living Heart deals blockable damage."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition(cap \\ 3) when cap in [3, 5] do
    heart = Target.relative(:self)
    player = Target.event(:actor)
    alive = Condition.compare(:gt, Quantity.resource(heart, :hp), Quantity.literal(:hp, 0))
    damage = Quantity.multiply(Quantity.literal(:damage, 1), Quantity.power(:stacks))

    Power.new(
      "BGBeatOfDeathPower",
      [
        Trigger.new(:turn_end, Effect.damage(player, damage),
          actor_role: :player,
          condition: alive,
          resolution_condition: alive
        )
      ],
      max_stacks: cap
    )
  end
end
