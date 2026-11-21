defmodule Spire.Content.BoardGame.Powers.InfiniteBlades do
  @moduledoc "Start-of-turn Shiv gain (timing per rulebook v2.30); printed-card verification pending."
  alias Spire.{Condition, Power, Quantity, Shivs, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGInfinite Blades", [
      Trigger.new(
        :turn_start,
        Shivs.gain(own, Quantity.power(:stacks)),
        actor: own,
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
