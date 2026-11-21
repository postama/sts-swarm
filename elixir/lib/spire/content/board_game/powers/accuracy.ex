defmodule Spire.Content.BoardGame.Powers.Accuracy do
  @moduledoc "Passive damage bonus per Shiv token; printed-card verification pending."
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
