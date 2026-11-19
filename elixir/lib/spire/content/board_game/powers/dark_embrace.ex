defmodule Spire.Content.BoardGame.Powers.DarkEmbrace do
  @moduledoc """
  Exhaust-triggered draw: official rulebook v2.30 p.18 FAQ.
  Stack scaling and living-enemy guard: pinned BGDarkEmbracePower.java,
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python powers/dark_embrace.py.
  """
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
