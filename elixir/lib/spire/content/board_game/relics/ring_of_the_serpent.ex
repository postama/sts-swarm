defmodule Spire.Content.BoardGame.Relics.RingOfTheSerpent do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic}

  def definition do
    Relic.new(
      "BGRing of the Serpent",
      Power.new("BGRing of the Serpent", [], turn_bonuses: [Quantity.literal(:count, 1)])
    )
  end
end
