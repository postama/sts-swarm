defmodule Spire.Content.BoardGame.Powers.OrbEndOfTurn do
  @moduledoc false
  alias Spire.{OrbModifier, Power, Quantity}

  def definition do
    Power.new("BGOrbEndOfTurnPower", [],
      orb_modifiers: [OrbModifier.bonus(:all, :passive, Quantity.power(:stacks))]
    )
  end
end
