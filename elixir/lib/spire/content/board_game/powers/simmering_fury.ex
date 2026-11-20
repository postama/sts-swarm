defmodule Spire.Content.BoardGame.Powers.SimmeringFury do
  @moduledoc """
  Simmering Fury's passive Wrath hit bonus; Python powers/simmering_fury.py and pinned
  powers/BGSimmeringFuryPower.java plus stances/BGWrathStance.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed checks remain pending.
  """
  alias Spire.{Condition, HitBonus, Power, Quantity, Target}

  def definition do
    Power.new("BGSimmeringFuryPower", [],
      hit_bonuses: [
        HitBonus.new(
          Condition.stance_is(Target.relative(:self), :wrath),
          Quantity.as(:damage, Quantity.power(:stacks))
        )
      ]
    )
  end
end
