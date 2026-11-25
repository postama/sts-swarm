defmodule Spire.Content.BoardGame.Relics.DiscardedHallwayEvent do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition,
    do:
      Relic.new("BGDiscardedHallwayEvent", Power.new("BGDiscardedHallwayEvent", []),
        inventory_marker: true
      )
end
