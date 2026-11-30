defmodule Spire.Content.BoardGame.Events do
  @moduledoc "Physical solo Event pools by Act, including Ascension and colorless variants."
  alias Spire.RNG
  alias __MODULE__.{Encounters, Rewards, Services}

  @base %{
    exordium: [
      "BGLiving Wall",
      "BGThe Library",
      "BGGolden Idol",
      "BGGolden Wing",
      "BGBonfire Elementals",
      "BGTransmorgrifier",
      "BGThe Cleric",
      "BGUpgrade Shrine",
      "BGWheel of Change",
      "BGAccursed Blacksmith",
      "BGLab",
      "BGBig Fish"
    ],
    city: [
      "BGWheel of Change",
      "BGGolden Shrine",
      "BGCursed Tome",
      "BGBack to Basics",
      "BGDrug Dealer",
      "BGDesigner",
      "BGThe Woman in Blue",
      "BGBeggar",
      "BGKnowing Skull",
      "BGANoteForYourself",
      "BGColosseum",
      "BGNloth",
      "BGWeMeetAgain",
      "BGTheJoust"
    ],
    beyond: [
      "BGWheel of Change",
      "BGBonfire Elementals",
      "BGPurificationShrine",
      "BGMindBloom",
      "BGTombRedMask",
      "BGFalling",
      "BGSecretPortal",
      "BGWindingHalls",
      "BGANoteForYourself",
      "BGTheMoaiHead",
      "BGFaceTrader"
    ]
  }
  @ascension %{
    exordium: [
      "BGScrap Ooze",
      "BGWorldOfGoop",
      "BGDeadAdventurer",
      "BGHallwayEncounter",
      "BGHallwayEncounter",
      "BGMerchantEncounter"
    ],
    city: [
      "BGTheMausoleum",
      "BGForgottenAltar",
      "BGHallwayEncounter",
      "BGHallwayEncounter",
      "BGMerchantEncounter"
    ],
    beyond: ["BGHallwayEncounter", "BGMerchantEncounter"]
  }

  def all,
    do:
      Map.new(
        Services.definitions() ++ Rewards.definitions() ++ Encounters.definitions(),
        &{&1.key, &1}
      )

  def fetch!(key), do: Map.fetch!(all(), key)

  def pool(region, ascension, colorless_unlocked) do
    base = Map.get(@base, region, [])
    harder = if ascension >= 3, do: Map.get(@ascension, region, []), else: []
    unlocked = if region == :beyond and colorless_unlocked, do: ["BGSensoryStone"], else: []
    catalog = all()
    Enum.filter(base ++ harder ++ unlocked, &Map.has_key?(catalog, &1))
  end

  def deal(region, ascension, colorless_unlocked, rng) do
    RNG.shuffle(rng, pool(region, ascension, colorless_unlocked))
  end
end
