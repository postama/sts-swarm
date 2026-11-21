defmodule Spire.Content.BoardGame.Powers.InfiniteBlades do
  @moduledoc """
  Turn-start Shiv gain; Python powers/infinite_blades.py and pinned
  powers/BGInfiniteBladesPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Shared turn timing follows the official rulebook; printed-card checks remain pending.
  """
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
