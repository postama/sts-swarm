defmodule Spire.Content.BoardGame.Potions.GamblersBrew do
  @moduledoc false
  alias Spire.{DieControl, Potion}

  def definition,
    do: Potion.new("BGGamblersBrew", die_control: DieControl.new(:select), outside_combat: true)
end
