defmodule Spire.Content.BoardGame.Powers.SimmeringFury do
  @moduledoc "Passive Wrath hit damage bonus; printed-card verification pending."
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
