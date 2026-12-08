defmodule Spire.Content.BoardGame.Relics.Toolbox do
  @moduledoc false
  alias Spire.{DieControl, Power, Relic}

  def definition do
    Relic.new("BGToolbox", Power.new("BGToolbox", []),
      die_control: DieControl.new(:adjust, delta: -1)
    )
  end
end
