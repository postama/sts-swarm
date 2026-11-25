defmodule Spire.Content.BoardGame.Relics.DiscardedMerchantEvent do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition,
    do:
      Relic.new("BGDiscardedMerchantEvent", Power.new("BGDiscardedMerchantEvent", []),
        inventory_marker: true
      )
end
