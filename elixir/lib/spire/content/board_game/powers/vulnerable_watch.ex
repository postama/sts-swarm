defmodule Spire.Content.BoardGame.Powers.VulnerableWatch do
  @moduledoc "Clears one Vulnerable from the row player before the owner's next attacking action."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    attacking = Condition.compare(:gt, Quantity.intended_hits(owner), Quantity.literal(:count, 0))

    reduce =
      Effect.remove_vulnerable(Target.relative(:row_player), Quantity.literal(:vulnerable, 1))

    trigger = Trigger.new(:enemy_turn_start, reduce, actor: owner, condition: attacking)

    Power.new("BGVulnerableWatchPlayer", [trigger], max_stacks: 1, duration: :enemy_action)
  end
end
