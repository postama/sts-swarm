defmodule Spire.Content.BoardGame.Relics.IceCream do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition do
    Relic.new("BGIce Cream", Power.new("BGIce Cream", [], reset_retention: [:energy]))
  end
end
