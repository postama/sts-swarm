defmodule Spire.Content.BoardGame.Relics.TheAbacus do
  @moduledoc false
  alias Spire.{DieControl, Power, Relic}

  def definition do
    Relic.new("BGTheAbacus", Power.new("BGTheAbacus", []),
      die_control: DieControl.new(:adjust, delta: 1)
    )
  end
end
