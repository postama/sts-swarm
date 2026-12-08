defmodule Spire.Content.BoardGame.Powers.ClawScaling do
  @moduledoc false
  alias Spire.{CardBonus, CardFilter, Power, Quantity}

  def definition do
    Power.new("ClawDamage", [],
      card_bonuses: [
        CardBonus.new(CardFilter.tag(:claw_2), Quantity.as(:damage, Quantity.power(:stacks)))
      ]
    )
  end
end
