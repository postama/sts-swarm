defmodule Spire.Content.BoardGame.Relics do
  @moduledoc "Relic definitions from the frozen board-game inventory."
  alias Spire.Content.BoardGame.Relics

  @definitions [
    Relics.Anchor,
    Relics.BagOfPreparation,
    Relics.BirdFacedUrn,
    Relics.BlackBlood,
    Relics.BloodVial,
    Relics.BurningBlood,
    Relics.Lantern,
    Relics.SnakeRing,
    Relics.Orichalcum,
    Relics.RedSkull
  ]

  def all do
    Map.new(@definitions, fn module ->
      relic = module.definition()
      {relic.key, relic}
    end)
  end

  def fetch!(key), do: Map.fetch!(all(), key)
end
