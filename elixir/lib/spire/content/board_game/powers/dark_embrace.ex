defmodule Spire.Content.BoardGame.Powers.DarkEmbrace do
  @moduledoc "Exhaust-triggered draw (official rulebook v2.30 p.18 FAQ); printed-card verification pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    Power.new("BGDark Embrace", [
      Trigger.new(
        :card_exhausted,
        Effect.draw(Target.relative(:self), Quantity.power(:stacks)),
        actor: Target.relative(:self),
        condition: living,
        resolution_condition: living
      )
    ])
  end
end
