defmodule Spire.Content.BoardGame.Relics.DiscardedOldCoin do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition,
    do:
      Relic.new("BGDiscardedOld Coin", Power.new("BGDiscardedOld Coin", []),
        inventory_marker: true
      )
end
