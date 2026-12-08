defmodule Spire.Content.BoardGame.Powers.Electro do
  @moduledoc false
  alias Spire.{OrbModifier, Power}

  def definition do
    Power.new("BGElectroPower", [],
      max_stacks: 1,
      orb_modifiers: [OrbModifier.chosen_row(:lightning)]
    )
  end
end
