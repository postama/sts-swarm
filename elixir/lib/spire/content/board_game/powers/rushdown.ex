defmodule Spire.Content.BoardGame.Powers.Rushdown do
  @moduledoc """
  Rushdown's once-per-turn Wrath-entry draw; Python powers/rushdown.py and pinned
  powers/BGRushdownPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Delayed Tantrum interaction follows rulebook v2.30 pp.12/18; printed-card checks remain pending.
  """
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
