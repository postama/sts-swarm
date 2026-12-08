defmodule Spire.Content.BoardGame.Relics.Shivs do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition do
    Relic.new("BoardGame:BGShivs", Power.new("BoardGame:BGShivs", []), stored_resource: :shivs)
  end
end
