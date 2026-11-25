defmodule Spire.Content.BoardGame.Relics.GamblingChip do
  @moduledoc false
  alias Spire.{DieControl, Power, Relic}

  def definition do
    Relic.new("BGGambling Chip", Power.new("BGGambling Chip", []),
      die_control: DieControl.new(:reroll)
    )
  end
end
