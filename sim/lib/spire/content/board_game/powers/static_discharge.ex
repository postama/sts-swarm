defmodule Spire.Content.BoardGame.Powers.StaticDischarge do
  @moduledoc false
  alias Spire.{OrbModifier, Power, Quantity}

  def definition do
    Power.new("BGStaticDischargePower", [],
      orb_modifiers: [OrbModifier.bonus(:lightning, :passive, Quantity.power(:stacks))]
    )
  end
end
