defmodule Spire.Content.BoardGame.Powers.OrbEvoke do
  @moduledoc false
  alias Spire.{OrbModifier, Power, Quantity}

  def definition do
    Power.new("BGOrbEvokePower", [],
      orb_modifiers: [OrbModifier.bonus(:all, :evoke, Quantity.power(:stacks))]
    )
  end
end
