defmodule Spire.Content.BoardGame.Powers.Accuracy do
  @moduledoc """
  Passive damage per Shiv token; Python powers/accuracy.py and pinned
  powers/BGAccuracyPower.java plus actions/BGUseShivAction.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9. Independent printed checks remain pending.
  """
  alias Spire.{Condition, HitBonus, Power, Quantity}

  def definition do
    Power.new("BGAccuracy", [],
      hit_bonuses: [
        HitBonus.new(Condition.all([]), Quantity.as(:damage, Quantity.power(:stacks)),
          applies_to: :shiv_token
        )
      ]
    )
  end
end
