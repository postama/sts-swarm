defmodule Spire.Content.BoardGame.Powers.Reactive do
  @moduledoc "Rerolls enemy intents after an Attack hit costs the owner HP."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    alive = Condition.compare(:gt, Quantity.resource(owner, :hp), Quantity.literal(:hp, 0))

    trigger =
      Trigger.new(:attack_hit_hp_lost, Effect.reroll_enemy_die(owner),
        actor: owner,
        condition: alive,
        resolution_condition: alive
      )

    Power.new("BGReactivePower", [trigger], max_stacks: 1)
  end
end
