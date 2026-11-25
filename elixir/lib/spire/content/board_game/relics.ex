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
    Relics.RedSkull,
    Relics.CaptainsWheel,
    Relics.HornCleat,
    Relics.InkBottle,
    Relics.OddlySmoothStone,
    Relics.PenNib,
    Relics.Pocketwatch,
    Relics.RedMask,
    Relics.Sundial,
    Relics.TheBoot,
    Relics.MercuryHourglass,
    Relics.StoneCalendar,
    Relics.TungstenRod,
    Relics.Vajra,
    Relics.HappyFlower,
    Relics.Duality,
    Relics.GremlinHorn,
    Relics.IncenseBurner,
    Relics.Necronomicon,
    Relics.SneckoEye,
    Relics.BlueCandle,
    Relics.CentennialPuzzle,
    Relics.DeadBranch,
    Relics.GoldenEye,
    Relics.HolyWater,
    Relics.MummifiedHand,
    Relics.NinjaScroll,
    Relics.RunicPyramid,
    Relics.SelfFormingClay,
    Relics.IceCream,
    Relics.CrackedCore,
    Relics.FrozenCore,
    Relics.DuVuDoll,
    Relics.MutagenicStrength,
    Relics.MeatOnTheBone,
    Relics.TheAbacus,
    Relics.Toolbox,
    Relics.GamblingChip,
    Relics.StrikeDummy,
    Relics.WhiteBeast,
    Relics.LoadedDie,
    Relics.DollysMirror,
    Relics.NilrysCodex,
    Relics.CharonsAshes,
    Relics.Akabeko,
    Relics.Calipers,
    Relics.GoldenIdol,
    Relics.RingOfTheSerpent,
    Relics.Miracles,
    Relics.Shivs,
    Relics.PrismaticShard,
    Relics.CoffeeDripper,
    Relics.CursedKey,
    Relics.Ectoplasm,
    Relics.FusionHammer,
    Relics.MarkOfPain,
    Relics.Sozu,
    Relics.DiscardedHallwayEvent,
    Relics.DiscardedMerchantEvent,
    Relics.DiscardedOldCoin
  ]

  def all do
    Map.new(@definitions, fn module ->
      relic = module.definition()
      {relic.key, relic}
    end)
  end

  def fetch!(key), do: Map.fetch!(all(), key)
end
