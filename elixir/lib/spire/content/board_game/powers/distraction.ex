defmodule Spire.Content.BoardGame.Powers.Distraction do
  @moduledoc """
  Once-per-turn Block for newly placed enemy tokens. Python powers/distraction.py
  and pinned powers/BGDistractionPower.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9; see catalog notes for source limits.
  """
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    Power.new("BGDistractionPower", [
      Trigger.new(
        :debuff_applied,
        Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2)),
        actor_role: :enemy,
        max_per_turn: 1
      )
    ])
  end
end
