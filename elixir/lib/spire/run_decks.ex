defmodule Spire.RunDecks do
  @moduledoc "Physical reward supplies for a seeded solo run."
  alias Spire.RNG
  alias Spire.Content.BoardGame.{Cards, Potions, Relics}

  @common %{
    ironclad: [
      "BGAnger",
      "BGBody Slam",
      "BGCleave",
      "BGClothesline",
      "BGFlex",
      "BGHavoc",
      "BGHeavy Blade",
      "BGIron Wave",
      "BGPommel Strike",
      "BGSeeing Red",
      "BGShrug It Off",
      "BGTrue Grit",
      "BGTwin Strike",
      "BGWarcry",
      "BGWild Strike"
    ],
    silent: [
      "BGAcrobatics",
      "BGBackflip",
      "BGBladeDance",
      "BGCloakAndDagger",
      "BGDaggerSpray",
      "BGDaggerThrow",
      "BGDeadlyPoison",
      "BGDeflect",
      "BGDodgeAndRoll",
      "BGPoisonedStab",
      "BGPrepared",
      "BGSlice",
      "BGSneakyStrike"
    ],
    defect: [
      "BGBallLightning",
      "BGBarrage",
      "BGChaos",
      "BGChargeBattery",
      "BGClaw",
      "BGColdSnap",
      "BGCompileDriver",
      "BGCoolheaded",
      "BGGoForTheEyes",
      "BGLeap",
      "BGRecursion",
      "BGScrape",
      "BGSkim",
      "BGSteamBarrier",
      "BGSweepingBeam"
    ],
    watcher: [
      "BGCollect",
      "BGConsecrate",
      "BGCrescendo",
      "BGCutThroughFate",
      "BGEmptyBody",
      "BGEmptyFist",
      "BGFlurryOfBlows",
      "BGFlyingSleeves",
      "BGHalt",
      "BGJustLucky",
      "BGProtect",
      "BGThirdEye",
      "BGTranquility"
    ]
  }
  @uncommon %{
    ironclad: [
      "BGBattle Trance",
      "BGBlood for Blood",
      "BGBurning Pact",
      "BGCarnage",
      "BGClash",
      "BGCombust",
      "BGDark Embrace",
      "BGDisarm",
      "BGEntrench",
      "BGEvolve",
      "BGFeel No Pain",
      "BGFire Breathing",
      "BGFlame Barrier",
      "BGGhostly Armor",
      "BGHeadbutt",
      "BGInflame",
      "BGMetallicize",
      "BGPerfected Strike",
      "BGPower Through",
      "BGRage",
      "BGRampage",
      "BGRupture",
      "BGSecond Wind",
      "BGSentinel",
      "BGSever Soul",
      "BGShockwave",
      "BGSpot Weakness",
      "BGWhirlwind"
    ],
    silent: [
      "BGAccuracy",
      "BGAllOutAttack",
      "BGBackstab",
      "BGBane",
      "BGBlur",
      "BGBouncingFlask",
      "BGCalculatedGamble",
      "BGCatalyst",
      "BGChoke",
      "BGConcentrate",
      "BGCripplingCloud",
      "BGDash",
      "BGDistraction",
      "BGEscapePlan",
      "BGExpertise",
      "BGFinisher",
      "BGFlechettes",
      "BGFootwork",
      "BGInfinite Blades",
      "BGLegSweep",
      "BGMasterful Stab",
      "BGNoxiousFumes",
      "BGOutmaneuver",
      "BGPiercingWail",
      "BGPredator",
      "BGReflex",
      "BGRiddleWithHoles",
      "BGSetup",
      "BGSkewer",
      "BGTactician",
      "BGTerror",
      "BGWellLaidPlans"
    ],
    defect: [
      "BGBeamCell",
      "BGBlizzard",
      "BGCapacitor",
      "BGConsume",
      "BGDarkness",
      "BGDoomAndGloom",
      "BGDoubleEnergy",
      "BGEquilibrium",
      "BGFTL",
      "BGForceField",
      "BGFusion",
      "BGGlacier",
      "BGHeatsinks",
      "BGHologram",
      "BGLoop",
      "BGMachineLearning",
      "BGMelter",
      "BGOverclock",
      "BGRecycle",
      "BGReinforcedBody",
      "BGReprogram",
      "BGStack",
      "BGStorm",
      "BGStreamline",
      "BGSunder",
      "BGTURBO",
      "BGTempest"
    ],
    watcher: [
      "BGBattleHymn",
      "BGCarveReality",
      "BGConclude",
      "BGCrushJoints",
      "BGEmptyMind",
      "BGFearNoEvil",
      "BGForeignInfluence",
      "BGForesight",
      "BGIndignation",
      "BGInnerPeace",
      "BGLikeWater",
      "BGMeditate",
      "BGMentalFortress",
      "BGNirvana",
      "BGPerseverance",
      "BGPray",
      "BGProstrate",
      "BGReachHeaven",
      "BGRushdown",
      "BGSandsOfTime",
      "BGSashWhip",
      "BGSignatureMove",
      "BGSimmeringFury",
      "BGStudy",
      "BGSwivel",
      "BGTalkToTheHand",
      "BGTantrum",
      "BGWallop",
      "BGWeave",
      "BGWindmillStrike",
      "BGWorship",
      "BGWreathOfFlame"
    ]
  }
  @rare %{
    ironclad: [
      "BGExhume",
      "BGBerserk",
      "BGDouble Tap",
      "BGUppercut",
      "BGFiend Fire",
      "BGBludgeon",
      "BGImmolate",
      "BGBarricade",
      "BGLimit Break",
      "BGImpervious",
      "BGOffering",
      "BGCorruption",
      "BGFeed",
      "BGDemon Form",
      "BGJuggernaut"
    ],
    silent: [
      "BGStormOfSteel",
      "BGAdrenaline",
      "BGDoppelganger",
      "BGGrandFinale",
      "BGBulletTime",
      "BGEnvenom",
      "BGUnload",
      "BGAfterImage",
      "BGBurst",
      "BGAThousandCuts",
      "BGDieDieDie",
      "BGToolsOfTheTrade",
      "BGCorpseExplosion",
      "BGWraithForm",
      "BGMalaise"
    ],
    defect: [
      "BGAmplify",
      "BGSeek",
      "BGMeteorStrike",
      "BGElectrodynamics",
      "BGBuffer",
      "BGStaticDischarge",
      "BGThunderStrike",
      "BGEchoForm",
      "BGFission",
      "BGHyperbeam",
      "BGMultiCast",
      "BGAllForOne",
      "BGDefragment",
      "BGCoreSurge",
      "BGRainbow"
    ],
    watcher: [
      "BGBrilliance",
      "BGRagnarok",
      "BGOmniscience",
      "BGDevotion",
      "BGBlasphemy",
      "BGScrawl",
      "BGVault",
      "BGConjureBlade",
      "BGWish",
      "BGJudgment",
      "BGDeusExMachina",
      "BGOmega",
      "BGEstablishment",
      "BGDevaForm",
      "BGSpiritShield"
    ]
  }
  @colorless [
    "BGApotheosis",
    "BGBlind",
    "BGDarkShackles",
    "BGDramatic Entrance",
    "BGFinesse",
    "BGFlash of Steel",
    "BGGhostly",
    "BGGood Instincts",
    "BGHandOfGreed",
    "BGImpatience",
    "BGMadness",
    "BGMaster of Strategy",
    "BGMayhem",
    "BGMind Blast",
    "BGPanacea",
    "BGPanache",
    "BGPurity",
    "BGSadistic Nature",
    "BGSwift Strike",
    "BGThe Bomb",
    "BGThinking Ahead",
    "BGTrip"
  ]
  @curse [
    "BGInjury",
    "BGInjury",
    "BGClumsy",
    "BGClumsy",
    "BGParasite",
    "BGParasite",
    "BGRegret",
    "BGRegret",
    "BGWrithe",
    "BGDoubt",
    "BGPain",
    "BGShame",
    "BGDecay"
  ]

  @doc "Builds the private physical deck maps. Ordered fixtures can be supplied directly to RunItems."
  def deal(character, seed, options \\ []) when is_map_key(@common, character) do
    claw = Keyword.get(options, :claw_pack_count, 0)
    unless claw in [0 | Enum.to_list(2..8)], do: raise(ArgumentError, "invalid Claw pack size")

    commons = Map.fetch!(@common, character)

    {commons, extras} =
      if character == :defect and claw > 0,
        do: {List.delete(commons, "BGClaw"), List.duplicate("BGClaw2", claw)},
        else: {commons, []}

    normal =
      [:golden_ticket, :golden_ticket] ++
        Enum.flat_map(commons, &[&1, &1]) ++
        Map.fetch!(@uncommon, character) ++ extras

    colorless = if Keyword.get(options, :colorless_unlocked, false), do: @colorless, else: []
    definitions = Cards.all()

    {decks, rng} =
      Enum.map_reduce(
        [normal: normal, rare: Map.fetch!(@rare, character), curse: @curse, colorless: colorless],
        RNG.new(seed),
        fn {kind, keys}, rng ->
          {shuffled, rng} = RNG.shuffle(rng, keys)

          cards =
            Enum.map(shuffled, fn
              :golden_ticket -> :golden_ticket
              key -> Map.fetch!(definitions, key)
            end)

          {{kind, cards}, rng}
        end
      )

    {relic_seed, rng} = RNG.next53(rng)
    {boss_seed, rng} = RNG.next53(rng)
    {potion_seed, _rng} = RNG.next53(rng)
    decks = Map.new(decks)
    owned_relics = Keyword.get(options, :owned_relics, [])
    owned_potions = Keyword.get(options, :owned_potions, [])
    decks = Map.put(decks, :relic, Relics.shuffled_deck(:shared, relic_seed, owned_relics))
    decks = Map.put(decks, :boss, Relics.shuffled_deck(:boss, boss_seed, owned_relics))

    {decks, Potions.shuffled_deck(potion_seed, owned_potions)}
  end

  def shuffle_normal(decks, rng) do
    {normal, rng} = RNG.shuffle(rng, Map.get(decks, :normal, []))
    {Map.put(decks, :normal, normal), rng}
  end

  def ensure_colorless(items, rng) do
    if Map.get(items.decks, :colorless, []) == [] do
      {keys, rng} = RNG.shuffle(rng, @colorless)
      cards = Cards.all()
      {put_in(items.decks[:colorless], Enum.map(keys, &Map.fetch!(cards, &1))), rng}
    else
      {items, rng}
    end
  end

  def add_foreign(decks, character, rng) do
    Enum.reduce(Map.keys(@common) |> Enum.sort(), {decks, rng}, fn
      ^character, acc ->
        acc

      other, {decks, rng} ->
        {normal, rare} = Spire.RunItems.foreign_decks(other)

        if Map.has_key?(decks, normal) and Map.has_key?(decks, rare) do
          {decks, rng}
        else
          {seed, rng} = RNG.next53(rng)
          {foreign, _potions} = deal(other, seed)
          {decks |> Map.put_new(normal, foreign.normal) |> Map.put_new(rare, foreign.rare), rng}
        end
    end)
  end
end
