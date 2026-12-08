defmodule Spire.Content.BoardGame.Powers.Amplify do
  @moduledoc false
  alias Spire.{OrbModifier, Power, Quantity}

  def definition do
    Power.new("BGAmplifyPower", [],
      orb_modifiers: [OrbModifier.bonus(:dark, :evoke, Quantity.power(:stacks))]
    )
  end
end
