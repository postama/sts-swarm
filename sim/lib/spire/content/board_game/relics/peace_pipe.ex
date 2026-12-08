defmodule Spire.Content.BoardGame.Relics.PeacePipe do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGPeace Pipe", Power.new("BGPeace Pipe", []),
      run_hooks: [
        RunItemHook.new(:rest, [RunItemEffect.new(:remove_cards, Quantity.literal(:count, 1))])
      ]
    )
  end
end
