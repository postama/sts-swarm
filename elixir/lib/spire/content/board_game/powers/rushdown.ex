defmodule Spire.Content.BoardGame.Powers.Rushdown do
  @moduledoc "Once-per-turn Wrath-entry draw (delayed Tantrum order per rulebook v2.30 pp.12, 18); printed-card verification pending."
  alias Spire.{Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BGRushdownPower", [
      Trigger.new(
        :stance_changed,
        Effect.draw(own, Quantity.power(:stacks)),
        actor: own,
        condition: Condition.stance_is(own, :wrath),
        max_per_turn: 1
      )
    ])
  end
end
