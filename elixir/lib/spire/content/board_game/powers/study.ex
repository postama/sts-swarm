defmodule Spire.Content.BoardGame.Powers.Study do
  @moduledoc "Fixed two-card Calm turn-start draw; Python/imported text reference, printed check pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BGStudyPower", [
      Trigger.new(:turn_start, Effect.draw(own, Quantity.literal(:count, 2)),
        actor: own,
        condition: Condition.stance_is(own, :calm)
      )
    ])
  end
end
