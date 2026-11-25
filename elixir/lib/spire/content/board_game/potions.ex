defmodule Spire.Content.BoardGame.Potions do
  @moduledoc "Potion definitions from the frozen board-game inventory."
  alias Spire.Content.BoardGame.Potions

  @definitions [
    Potions.AncientPotion,
    Potions.BlockPotion,
    Potions.BloodPotion,
    Potions.CunningPotion,
    Potions.DistilledChaos,
    Potions.EnergyPotion,
    Potions.EntropicBrew,
    Potions.FearPotion,
    Potions.FirePotion,
    Potions.GamblersBrew,
    Potions.SwiftPotion,
    Potions.SteroidPotion,
    Potions.AttackPotion,
    Potions.SkillPotion,
    Potions.FairyPotion,
    Potions.GhostInAJar,
    Potions.Elixir,
    Potions.ExplosivePotion,
    Potions.LiquidMemories,
    Potions.SneckoOil,
    Potions.WeakPotion
  ]

  @two_copies [
    "BGBlock Potion",
    "BGEnergy Potion",
    "BGExplosive Potion",
    "BGFire Potion",
    "BGSwift Potion",
    "BGWeak_Potion",
    "BGFearPotion",
    "BGSteroidPotion"
  ]

  @doc "Builds a separately seeded physical reward deck, omitting supplied owned copies."
  def shuffled_deck(seed, owned \\ []) do
    definitions = all()
    copies = Enum.sort(Map.keys(definitions)) ++ @two_copies

    remaining =
      Enum.reduce(owned, copies, fn %{key: key}, deck ->
        unless key in deck, do: raise(ArgumentError, "owned potions exceed physical supply")
        List.delete(deck, key)
      end)

    {shuffled, _} = Spire.RNG.shuffle(Spire.RNG.new(seed), remaining)
    Enum.map(shuffled, &Map.fetch!(definitions, &1))
  end

  def all,
    do:
      Map.new(@definitions, fn module ->
        potion = module.definition()
        {potion.key, potion}
      end)

  def fetch!(key), do: Map.fetch!(all(), key)
end
