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

  @prices %{
    "BGAncientPotion" => 2,
    "BGAttackPotion" => 2,
    "BGBlock Potion" => 2,
    "BGBloodPotion" => 3,
    "BGCunningPotion" => 3,
    "BGDistilledChaos" => 3,
    "BGElixirPotion" => 2,
    "BGEnergy Potion" => 2,
    "BGEntropicBrew" => 3,
    "BGExplosive Potion" => 2,
    "BGFairyPotion" => 3,
    "BGFearPotion" => 2,
    "BGFire Potion" => 2,
    "BGGamblersBrew" => 3,
    "BGGhostInAJar" => 4,
    "BGLiquidMemories" => 3,
    "BGSkillPotion" => 2,
    "BGSneckoOil" => 3,
    "BGSteroidPotion" => 2,
    "BGSwift Potion" => 2,
    "BGWeak_Potion" => 2
  }

  @physical_copies [
    "BGBlock Potion",
    "BGEnergy Potion",
    "BGExplosive Potion",
    "BGFire Potion",
    "BGSwift Potion",
    "BGWeak_Potion",
    "BGFearPotion",
    "BGSteroidPotion",
    "BGGamblersBrew",
    "BGBloodPotion",
    "BGGhostInAJar",
    "BGDistilledChaos",
    "BGEntropicBrew",
    "BGFairyPotion",
    "BGAttackPotion",
    "BGSkillPotion",
    "BGAncientPotion",
    "BGBlock Potion",
    "BGEnergy Potion",
    "BGExplosive Potion",
    "BGFire Potion",
    "BGSwift Potion",
    "BGWeak_Potion",
    "BGFearPotion",
    "BGSteroidPotion",
    "BGLiquidMemories",
    "BGSneckoOil",
    "BGElixirPotion",
    "BGCunningPotion"
  ]

  @doc "Builds a separately seeded physical reward deck, omitting supplied owned copies."
  def shuffled_deck(seed, owned \\ []) do
    definitions = all()

    remaining =
      Enum.reduce(owned, @physical_copies, fn %{key: key}, deck ->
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

        {potion.key,
         %{potion | price: Spire.Quantity.literal(:gold, Map.fetch!(@prices, potion.key))}}
      end)

  @doc false
  def physical_copies, do: @physical_copies

  def fetch!(key), do: Map.fetch!(all(), key)
end
