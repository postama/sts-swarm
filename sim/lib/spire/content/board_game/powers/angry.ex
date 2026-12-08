defmodule Spire.Content.BoardGame.Powers.Angry do
  @moduledoc "After a surviving hit costs this enemy HP, it gains one Strength."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    alive = Condition.compare(:gt, Quantity.resource(owner, :hp), Quantity.literal(:hp, 0))
    strength = Effect.gain_strength(owner, Quantity.literal(:strength, 1))

    Power.new(
      "Angry",
      [
        Trigger.new(:hit_hp_lost, strength,
          actor: owner,
          condition: alive,
          resolution_condition: alive
        )
      ],
      max_stacks: 1
    )
  end
end
