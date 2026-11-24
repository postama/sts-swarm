defmodule Spire.Content.BoardGame.Potions do
  @moduledoc "Potion definitions from the frozen board-game inventory."
  alias Spire.Content.BoardGame.Potions

  @definitions [
    Potions.AncientPotion,
    Potions.BlockPotion,
    Potions.BloodPotion,
    Potions.EnergyPotion,
    Potions.FearPotion,
    Potions.FirePotion,
    Potions.SwiftPotion,
    Potions.WeakPotion
  ]

  def all,
    do:
      Map.new(@definitions, fn module ->
        potion = module.definition()
        {potion.key, potion}
      end)

  def fetch!(key), do: Map.fetch!(all(), key)
end
