# Printed check audit & audit log

This document tracks verification of Elixir simulator definitions against official
printed *Slay the Spire: The Board Game* sources (physical cards/components,
official rulebook v2.30 + errata, or Contention Games' official *Slay the Spire:
TBG Companion* app).

Detailed behavioral test coverage, rule corrections, and open rulings live in
[docs/catalog.md](catalog.md). Do not duplicate audit status in Elixir `@moduledoc`
strings; update this file instead.

## Status legend

- `verified` — checked against a primary official printed source (record exact source/printing).
- `partial` — partially checked (e.g., rulebook FAQ/example or Japanese transcription only; full English printed face still pending).
- `pending` — not yet checked against a primary official printed source.
- `discrepancy` — checked against an official printed source and differs from the simulator definition (note fix needed or commit that resolved it).
- `n/a` — non-printed internal helper, surrogate, or historical codec marker (verify under its parent card/relic where applicable).

## Summary

| Category | Entries | Verified | Partial | Pending | Discrepancy | N/A |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Ironclad cards (base + upgrade faces) | 63 cards | 121 | 0 | 0 | 1 | 4 |
| Silent cards (base + upgrade faces) | 64 cards | 0 | 0 | 128 | 0 | 0 |
| Defect cards (base + upgrade faces) | 62 cards | 0 | 0 | 124 | 0 | 0 |
| Watcher cards (base + upgrade faces) | 64 cards | 0 | 0 | 128 | 0 | 0 |
| Colorless, curses, statuses & internal cards | 46 cards | 0 | 0 | 58 | 0 | 34 |
| Relics | 89 relics | 0 | 0 | 88 | 0 | 1 |
| Potions | 21 potions | 0 | 0 | 21 | 0 | 0 |
| Monsters | 140 monsters | 0 | 0 | 140 | 0 | 0 |
| Encounters | 64 encounters | 0 | 0 | 64 | 0 | 0 |
| Events | 41 events | 0 | 6 | 35 | 0 | 0 |
| Neow blessings | 20 blessings | 0 | 0 | 20 | 0 | 0 |
| Powers | 98 powers | 0 | 1 | 97 | 0 | 0 |

## Audit log

Record each verification session here (newest first).

| Date | Scope | Source | Summary |
| --- | --- | --- | --- |
| 2026-12-02 | Ironclad cards (61 cards / 122 faces) | compendium card images (`rustywolf.github.io/sts/`) | Visual workflow audit: 121 faces verified, 1 minor discrepancy (`BGDouble Tap+` omits non-replayable restriction), `BGUppercut+` resolved (2 Vuln, 1 Weak), 3 solo-mode `to any player` notes (`BGDefend_R+`, `BGSpot Weakness`, `BGTrue Grit`). |
| 2026-12-02 | Initial baseline | Registered Elixir catalog + `docs/catalog.md` | Seeded complete catalog inventory (299 base / 277 upgrade cards, 89 relics, 21 potions, 140 monsters, 64 encounters, 41 events, 20 Neow blessings, 98 powers), carrying over existing rulebook v2.30 inspections (`Heavy Blade`, `Twin Strike`, `Dark Embrace` FAQ) and open-ruling flags. |

---

## Ironclad cards (63)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAnger` | verified | verified | compendium card images |  |
| `BGBarricade` | verified | verified | compendium card images |  |
| `BGBash` | verified | verified | compendium card images |  |
| `BGBattle Trance` | verified | verified | compendium card images |  |
| `BGBerserk` | verified | verified | compendium card images |  |
| `BGBlood for Blood` | verified | verified | compendium card images |  |
| `BGBludgeon` | verified | verified | compendium card images |  |
| `BGBody Slam` | verified | verified | compendium card images |  |
| `BGBurning Pact` | verified | verified | compendium card images |  |
| `BGCarnage` | verified | verified | compendium card images |  |
| `BGClash` | verified | verified | compendium card images |  |
| `BGCleave` | verified | verified | compendium card images |  |
| `BGClothesline` | verified | verified | compendium card images |  |
| `BGCombust` | verified | verified | compendium card images |  |
| `BGCorruption` | verified | verified | compendium card images |  |
| `BGDark Embrace` | verified | verified | compendium card images |  |
| `BGDefend_R` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGDemon Form` | verified | verified | compendium card images |  |
| `BGDisarm` | verified | verified | compendium card images |  |
| `BGDouble Tap` | verified | discrepancy | compendium card images | Minor: upgrade card omits non-replayable restriction; simulator sets `replayable: false` |
| `BGEntrench` | verified | verified | compendium card images |  |
| `BGEvolve` | verified | verified | compendium card images |  |
| `BGExhume` | verified | verified | compendium card images |  |
| `BGFeed` | verified | verified | compendium card images |  |
| `BGFeel No Pain` | verified | verified | compendium card images |  |
| `BGFiend Fire` | verified | verified | compendium card images |  |
| `BGFire Breathing` | verified | verified | compendium card images |  |
| `BGFlame Barrier` | verified | verified | compendium card images |  |
| `BGFlex` | verified | verified | compendium card images |  |
| `BGGhostly Armor` | verified | verified | compendium card images |  |
| `BGHavoc` | verified | verified | compendium card images |  |
| `BGHeadbutt` | verified | verified | compendium card images |  |
| `BGHeavy Blade` | verified | verified | rulebook v2.30 p.7 + compendium card images | Base and upgrade verified |
| `BGImmolate` | verified | verified | compendium card images |  |
| `BGImpervious` | verified | verified | compendium card images |  |
| `BGInflame` | verified | verified | compendium card images |  |
| `BGIron Wave` | verified | verified | compendium card images |  |
| `BGIronWaveShield` | n/a | n/a | — | Internal choice option; verify under `BGIron Wave` / Shield & Spear |
| `BGIronWaveSpear` | n/a | n/a | — | Internal choice option; verify under `BGIron Wave` / Shield & Spear |
| `BGJuggernaut` | verified | verified | compendium card images |  |
| `BGLimit Break` | verified | verified | compendium card images |  |
| `BGMetallicize` | verified | verified | compendium card images |  |
| `BGOffering` | verified | verified | compendium card images |  |
| `BGPerfected Strike` | verified | verified | compendium card images |  |
| `BGPommel Strike` | verified | verified | compendium card images |  |
| `BGPower Through` | verified | verified | compendium card images |  |
| `BGRage` | verified | verified | compendium card images |  |
| `BGRampage` | verified | verified | compendium card images |  |
| `BGRupture` | verified | verified | compendium card images |  |
| `BGSecond Wind` | verified | verified | compendium card images |  |
| `BGSeeing Red` | verified | verified | compendium card images |  |
| `BGSentinel` | verified | verified | compendium card images |  |
| `BGSever Soul` | verified | verified | compendium card images |  |
| `BGShockwave` | verified | verified | compendium card images |  |
| `BGShrug It Off` | verified | verified | compendium card images |  |
| `BGSpot Weakness` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGStrike_R` | verified | verified | compendium card images |  |
| `BGTrue Grit` | verified | verified | compendium card images | Solo note: card says 'to any player'; simulator currently targets `:self` |
| `BGTwin Strike` | verified | verified | rulebook v2.30 p.14 + compendium card images | Base and upgrade verified |
| `BGUppercut` | verified | verified | compendium card images | Upgrade confirmed: 2 Energy, 3 Hit, 2 Vulnerable, 1 Weak |
| `BGWarcry` | verified | verified | compendium card images |  |
| `BGWhirlwind` | verified | verified | compendium card images |  |
| `BGWild Strike` | verified | verified | compendium card images |  |

## Silent cards (64)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAThousandCuts` | pending | pending | — |  |
| `BGAccuracy` | pending | pending | — |  |
| `BGAcrobatics` | pending | pending | — |  |
| `BGAdrenaline` | pending | pending | — |  |
| `BGAfterImage` | pending | pending | — |  |
| `BGAllOutAttack` | pending | pending | — |  |
| `BGBackflip` | pending | pending | — |  |
| `BGBackstab` | pending | pending | — |  |
| `BGBane` | pending | pending | — |  |
| `BGBladeDance` | pending | pending | — |  |
| `BGBlur` | pending | pending | — |  |
| `BGBouncingFlask` | pending | pending | — |  |
| `BGBulletTime` | pending | pending | — |  |
| `BGBurst` | pending | pending | — |  |
| `BGCalculatedGamble` | pending | pending | — |  |
| `BGCatalyst` | pending | pending | — |  |
| `BGChoke` | pending | pending | — |  |
| `BGCloakAndDagger` | pending | pending | — |  |
| `BGConcentrate` | pending | pending | — |  |
| `BGCorpseExplosion` | pending | pending | — |  |
| `BGCripplingCloud` | pending | pending | — |  |
| `BGDaggerSpray` | pending | pending | — |  |
| `BGDaggerThrow` | pending | pending | — |  |
| `BGDash` | pending | pending | — |  |
| `BGDeadlyPoison` | pending | pending | — |  |
| `BGDefend_G` | pending | pending | — |  |
| `BGDeflect` | pending | pending | — |  |
| `BGDieDieDie` | pending | pending | — |  |
| `BGDistraction` | pending | pending | — |  |
| `BGDodgeAndRoll` | pending | pending | — |  |
| `BGDoppelganger` | pending | pending | — |  |
| `BGEnvenom` | pending | pending | — |  |
| `BGEscapePlan` | pending | pending | — |  |
| `BGExpertise` | pending | pending | — |  |
| `BGFinisher` | pending | pending | — |  |
| `BGFlechettes` | pending | pending | — |  |
| `BGFootwork` | pending | pending | — |  |
| `BGGrandFinale` | pending | pending | — |  |
| `BGInfinite Blades` | pending | pending | — |  |
| `BGLegSweep` | pending | pending | — |  |
| `BGMalaise` | pending | pending | — |  |
| `BGMasterful Stab` | pending | pending | — |  |
| `BGNeutralize` | pending | pending | — |  |
| `BGNoxiousFumes` | pending | pending | — |  |
| `BGOutmaneuver` | pending | pending | — |  |
| `BGPiercingWail` | pending | pending | — |  |
| `BGPoisonedStab` | pending | pending | — |  |
| `BGPredator` | pending | pending | — |  |
| `BGPrepared` | pending | pending | — |  |
| `BGReflex` | pending | pending | — |  |
| `BGRiddleWithHoles` | pending | pending | — |  |
| `BGSetup` | pending | pending | — |  |
| `BGSkewer` | pending | pending | — |  |
| `BGSlice` | pending | pending | — |  |
| `BGSneakyStrike` | pending | pending | — |  |
| `BGStormOfSteel` | pending | pending | — |  |
| `BGStrike_G` | pending | pending | — |  |
| `BGSurvivor` | pending | pending | — |  |
| `BGTactician` | pending | pending | — |  |
| `BGTerror` | pending | pending | — |  |
| `BGToolsOfTheTrade` | pending | pending | — |  |
| `BGUnload` | pending | pending | — |  |
| `BGWellLaidPlans` | pending | pending | — |  |
| `BGWraithForm` | pending | pending | — |  |

## Defect cards (62)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAllForOne` | pending | pending | — |  |
| `BGAmplify` | pending | pending | — |  |
| `BGBallLightning` | pending | pending | — |  |
| `BGBarrage` | pending | pending | — |  |
| `BGBeamCell` | pending | pending | — |  |
| `BGBlizzard` | pending | pending | — |  |
| `BGBuffer` | pending | pending | — |  |
| `BGCapacitor` | pending | pending | — |  |
| `BGChaos` | pending | pending | — |  |
| `BGChargeBattery` | pending | pending | — |  |
| `BGClaw` | pending | pending | — |  |
| `BGClaw2` | pending | pending | — |  |
| `BGColdSnap` | pending | pending | — |  |
| `BGCompileDriver` | pending | pending | — |  |
| `BGConsume` | pending | pending | — |  |
| `BGCoolheaded` | pending | pending | — |  |
| `BGCoreSurge` | pending | pending | — |  |
| `BGDarkness` | pending | pending | — |  |
| `BGDefend_B` | pending | pending | — |  |
| `BGDefragment` | pending | pending | — |  |
| `BGDoomAndGloom` | pending | pending | — |  |
| `BGDoubleEnergy` | pending | pending | — |  |
| `BGDualcast` | pending | pending | — |  |
| `BGEchoForm` | pending | pending | — |  |
| `BGElectrodynamics` | pending | pending | — |  |
| `BGEquilibrium` | pending | pending | — |  |
| `BGFTL` | pending | pending | — |  |
| `BGFission` | pending | pending | — |  |
| `BGForceField` | pending | pending | — |  |
| `BGFusion` | pending | pending | — |  |
| `BGGlacier` | pending | pending | — |  |
| `BGGoForTheEyes` | pending | pending | — |  |
| `BGHeatsinks` | pending | pending | — |  |
| `BGHologram` | pending | pending | — |  |
| `BGHyperbeam` | pending | pending | — |  |
| `BGLeap` | pending | pending | — |  |
| `BGLoop` | pending | pending | — |  |
| `BGMachineLearning` | pending | pending | — |  |
| `BGMelter` | pending | pending | — |  |
| `BGMeteorStrike` | pending | pending | — |  |
| `BGMultiCast` | pending | pending | — |  |
| `BGOverclock` | pending | pending | — |  |
| `BGRainbow` | pending | pending | — |  |
| `BGRecursion` | pending | pending | — |  |
| `BGRecycle` | pending | pending | — |  |
| `BGReinforcedBody` | pending | pending | — |  |
| `BGReprogram` | pending | pending | — |  |
| `BGScrape` | pending | pending | — |  |
| `BGSeek` | pending | pending | — |  |
| `BGSkim` | pending | pending | — |  |
| `BGStack` | pending | pending | — |  |
| `BGStaticDischarge` | pending | pending | — |  |
| `BGSteamBarrier` | pending | pending | — |  |
| `BGStorm` | pending | pending | — |  |
| `BGStreamline` | pending | pending | — |  |
| `BGStrike_B` | pending | pending | — |  |
| `BGSunder` | pending | pending | — |  |
| `BGSweepingBeam` | pending | pending | — |  |
| `BGTURBO` | pending | pending | — |  |
| `BGTempest` | pending | pending | — |  |
| `BGThunderStrike` | pending | pending | — |  |
| `BGZap` | pending | pending | — |  |

## Watcher cards (64)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGBattleHymn` | pending | pending | — |  |
| `BGBlasphemy` | pending | pending | — |  |
| `BGBrilliance` | pending | pending | — |  |
| `BGCarveReality` | pending | pending | — |  |
| `BGCollect` | pending | pending | — |  |
| `BGConclude` | pending | pending | — |  |
| `BGConjureBlade` | pending | pending | — |  |
| `BGConsecrate` | pending | pending | — |  |
| `BGCrescendo` | pending | pending | — |  |
| `BGCrushJoints` | pending | pending | — |  |
| `BGCutThroughFate` | pending | pending | — |  |
| `BGDefend_W` | pending | pending | — |  |
| `BGDeusExMachina` | pending | pending | — |  |
| `BGDevaForm` | pending | pending | — |  |
| `BGDevotion` | pending | pending | — |  |
| `BGEmptyBody` | pending | pending | — |  |
| `BGEmptyFist` | pending | pending | — |  |
| `BGEmptyMind` | pending | pending | — |  |
| `BGEruption` | pending | pending | — |  |
| `BGEstablishment` | pending | pending | — |  |
| `BGFearNoEvil` | pending | pending | — |  |
| `BGFlurryOfBlows` | pending | pending | — |  |
| `BGFlyingSleeves` | pending | pending | — |  |
| `BGForeignInfluence` | pending | pending | — |  |
| `BGForesight` | pending | pending | — |  |
| `BGHalt` | pending | pending | — |  |
| `BGIndignation` | pending | pending | — |  |
| `BGInnerPeace` | pending | pending | — |  |
| `BGJudgment` | pending | pending | — |  |
| `BGJustLucky` | pending | pending | — |  |
| `BGLikeWater` | pending | pending | — |  |
| `BGMeditate` | pending | pending | — |  |
| `BGMentalFortress` | pending | pending | — |  |
| `BGNirvana` | pending | pending | — |  |
| `BGOmega` | pending | pending | — |  |
| `BGOmniscience` | pending | pending | — | Open ruling: unplayable Skill search/skip needs printed wording check |
| `BGPerseverance` | pending | pending | — |  |
| `BGPray` | pending | pending | — |  |
| `BGProstrate` | pending | pending | — |  |
| `BGProtect` | pending | pending | — |  |
| `BGRagnarok` | pending | pending | — |  |
| `BGReachHeaven` | pending | pending | — |  |
| `BGRushdown` | pending | pending | — |  |
| `BGSandsOfTime` | pending | pending | — |  |
| `BGSashWhip` | pending | pending | — |  |
| `BGScrawl` | pending | pending | — |  |
| `BGSignatureMove` | pending | pending | — |  |
| `BGSimmeringFury` | pending | pending | — |  |
| `BGSpiritShield` | pending | pending | — |  |
| `BGStrike_W` | pending | pending | — |  |
| `BGStudy` | pending | pending | — |  |
| `BGSwivel` | pending | pending | — |  |
| `BGTalkToTheHand` | pending | pending | — |  |
| `BGTantrum` | pending | pending | — |  |
| `BGThirdEye` | pending | pending | — |  |
| `BGTranquility` | pending | pending | — |  |
| `BGVault` | pending | pending | — |  |
| `BGVigilance` | pending | pending | — |  |
| `BGWallop` | pending | pending | — |  |
| `BGWeave` | pending | pending | — |  |
| `BGWindmillStrike` | pending | pending | — |  |
| `BGWish` | pending | pending | — |  |
| `BGWorship` | pending | pending | — |  |
| `BGWreathOfFlame` | pending | pending | — |  |

## Colorless, curses, statuses & internal cards (46)

| Key | Kind | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- | --- |
| `BGBurn` | status | pending | n/a | — |  |
| `BGDazed` | status | pending | n/a | — |  |
| `BGSlimed` | status | pending | n/a | — |  |
| `BGVoidCard` | status | pending | n/a | — | Check printed face and physical Status supply convention |
| `BGAscendersBane` | curse | pending | n/a | — |  |
| `BGClumsy` | curse | pending | n/a | — |  |
| `BGDecay` | curse | pending | n/a | — |  |
| `BGDoubt` | curse | pending | n/a | — |  |
| `BGInjury` | curse | pending | n/a | — |  |
| `BGPain` | curse | pending | n/a | — |  |
| `BGParasite` | curse | pending | n/a | — |  |
| `BGRegret` | curse | pending | n/a | — |  |
| `BGShame` | curse | pending | n/a | — |  |
| `BGWrithe` | curse | pending | n/a | — |  |
| `BGHandOfGreed` | attack | pending | pending | — |  |
| `BGApotheosis` | power | pending | pending | — |  |
| `BGMayhem` | power | pending | pending | — |  |
| `BGThe Bomb` | power | pending | pending | — |  |
| `BGMaster of Strategy` | skill | pending | pending | — |  |
| `BGDramatic Entrance` | attack | pending | pending | — |  |
| `BGFlash of Steel` | attack | pending | pending | — |  |
| `BGMind Blast` | attack | pending | pending | — |  |
| `BGSwift Strike` | attack | pending | pending | — |  |
| `BGPanache` | power | pending | pending | — |  |
| `BGSadistic Nature` | power | pending | pending | — |  |
| `BGBlind` | skill | pending | pending | — |  |
| `BGDarkShackles` | skill | pending | pending | — |  |
| `BGFinesse` | skill | pending | pending | — |  |
| `BGGhostly` | skill | pending | pending | — |  |
| `BGGood Instincts` | skill | pending | pending | — |  |
| `BGImpatience` | skill | pending | pending | — |  |
| `BGMadness` | skill | pending | pending | — |  |
| `BGPanacea` | skill | pending | pending | — |  |
| `BGPurity` | skill | pending | pending | — |  |
| `BGThinking Ahead` | skill | pending | pending | — |  |
| `BGTrip` | skill | pending | pending | — |  |
| `BGShivSurrogate` | attack | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGBecomeAlmighty` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGDuality2Block` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGDuality2Damage` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGFameAndFortune` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGGremlinHornDrawACard` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGGremlinHornGainEnergy` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGLiveForever` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGSneckoEyeDrawTwoCards` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |
| `BGSneckoEyeGainDazed` | status | n/a | n/a | — | Internal choice/surrogate definition; verify under parent card/relic |

## Relics (89)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAkabeko` | pending | — |  |
| `BGAnchor` | pending | — |  |
| `BGAstrolabe` | pending | — |  |
| `BGBag of Preparation` | pending | — |  |
| `BGBird Faced Urn` | pending | — |  |
| `BGBlack Blood` | pending | — |  |
| `BGBlood Vial` | pending | — |  |
| `BGBlue Candle` | pending | — |  |
| `BGCalipers` | pending | — |  |
| `BGCalling Bell` | pending | — |  |
| `BGCaptainsWheel` | pending | — |  |
| `BGCentennialPuzzle` | pending | — |  |
| `BGCharonsAshes` | pending | — |  |
| `BGCoffee Dripper` | pending | — |  |
| `BGCrackedCore` | pending | — |  |
| `BGCursed Key` | pending | — |  |
| `BGDead Branch` | pending | — |  |
| `BGDiscardedHallwayEvent` | pending | — |  |
| `BGDiscardedMerchantEvent` | pending | — |  |
| `BGDiscardedOld Coin` | pending | — |  |
| `BGDollysMirror` | pending | — |  |
| `BGDu-Vu Doll` | pending | — |  |
| `BGDuality` | pending | — |  |
| `BGEctoplasm` | pending | — |  |
| `BGEmpty Cage` | pending | — |  |
| `BGEnchiridion` | pending | — |  |
| `BGFrozenCore` | pending | — |  |
| `BGFusion Hammer` | pending | — |  |
| `BGGambling Chip` | pending | — |  |
| `BGGolden Idol` | pending | — |  |
| `BGGoldenEye` | pending | — |  |
| `BGGremlin Horn` | pending | — |  |
| `BGHappy Flower` | pending | — |  |
| `BGHolyWater` | pending | — |  |
| `BGHornCleat` | pending | — |  |
| `BGIce Cream` | pending | — |  |
| `BGIncense Burner` | pending | — |  |
| `BGInkBottle` | pending | — |  |
| `BGLantern` | pending | — |  |
| `BGMarkOfPain` | pending | — |  |
| `BGMeat on the Bone` | pending | — |  |
| `BGMercury Hourglass` | pending | — |  |
| `BGMolten Egg 2` | pending | — |  |
| `BGMummified Hand` | pending | — |  |
| `BGMutagenicStrength` | pending | — |  |
| `BGNecronomicon` | pending | — |  |
| `BGNilry's Codex` | pending | — |  |
| `BGNinjaScroll` | pending | — |  |
| `BGOddly Smooth Stone` | pending | — |  |
| `BGOld Coin` | n/a | — | Historical codec marker; absent from playable supplies |
| `BGOmamori` | pending | — |  |
| `BGOrichalcum` | pending | — |  |
| `BGOrrery` | pending | — |  |
| `BGPandora's Box` | pending | — |  |
| `BGPeace Pipe` | pending | — |  |
| `BGPen Nib` | pending | — |  |
| `BGPocketwatch` | pending | — |  |
| `BGPrismaticShard` | pending | — |  |
| `BGRed Skull` | pending | — |  |
| `BGRedMask` | pending | — |  |
| `BGRegal Pillow` | pending | — |  |
| `BGRing of the Serpent` | pending | — |  |
| `BGRing of the Snake` | pending | — |  |
| `BGRunic Pyramid` | pending | — |  |
| `BGSecretPortalRelic` | pending | — |  |
| `BGSelf Forming Clay` | pending | — |  |
| `BGSnecko Eye` | pending | — |  |
| `BGSozu` | pending | — |  |
| `BGSsserpentHead` | pending | — |  |
| `BGStoneCalendar` | pending | — |  |
| `BGStrikeDummy` | pending | — |  |
| `BGSundial` | pending | — |  |
| `BGTheAbacus` | pending | — |  |
| `BGTheBoot` | pending | — |  |
| `BGTheCourier` | pending | — |  |
| `BGTiny House` | pending | — |  |
| `BGToolbox` | pending | — |  |
| `BGToxic Egg 2` | pending | — |  |
| `BGTungstenRod` | pending | — |  |
| `BGVajra` | pending | — |  |
| `BGWar Paint` | pending | — |  |
| `BGWhetstone` | pending | — |  |
| `BGWhite Beast Statue` | pending | — |  |
| `BGWingedGreaves` | pending | — |  |
| `BGWristBlade` | pending | — |  |
| `BoardGame:BGMiracles` | pending | — |  |
| `BoardGame:BGShivs` | pending | — |  |
| `BoardGame:BGTheDieRelic` | pending | — |  |
| `BoardGame:BurningBlood` | pending | — |  |

## Potions (21)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAncientPotion` | pending | — |  |
| `BGAttackPotion` | pending | — |  |
| `BGBlock Potion` | pending | — |  |
| `BGBloodPotion` | pending | — |  |
| `BGCunningPotion` | pending | — |  |
| `BGDistilledChaos` | pending | — |  |
| `BGElixirPotion` | pending | — |  |
| `BGEnergy Potion` | pending | — |  |
| `BGEntropicBrew` | pending | — |  |
| `BGExplosive Potion` | pending | — |  |
| `BGFairyPotion` | pending | — |  |
| `BGFearPotion` | pending | — |  |
| `BGFire Potion` | pending | — |  |
| `BGGamblersBrew` | pending | — |  |
| `BGGhostInAJar` | pending | — |  |
| `BGLiquidMemories` | pending | — |  |
| `BGSkillPotion` | pending | — |  |
| `BGSneckoOil` | pending | — |  |
| `BGSteroidPotion` | pending | — |  |
| `BGSwift Potion` | pending | — |  |
| `BGWeak_Potion` | pending | — |  |

## Monsters (140)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAcidSlime_L` | pending | — |  |
| `BGAcidSlime_L_a7` | pending | — |  |
| `BGAcidSlime_L_hard_4SW` | pending | — |  |
| `BGAcidSlime_L_hard_4SW_a10` | pending | — |  |
| `BGAcidSlime_L_hard_SW4` | pending | — |  |
| `BGAcidSlime_L_hard_SW4_a10` | pending | — |  |
| `BGAcidSlime_L_hard_W4S` | pending | — |  |
| `BGAcidSlime_L_hard_W4S_a10` | pending | — |  |
| `BGAcidSlime_M_ALC` | pending | — |  |
| `BGAcidSlime_M_CAL` | pending | — |  |
| `BGAcidSlime_M_LAC` | pending | — |  |
| `BGAcidSlime_M_LCA` | pending | — |  |
| `BGAwakenedOne` | pending | — |  |
| `BGAwakenedOne2` | pending | — |  |
| `BGAwakenedOne2_a10` | pending | — |  |
| `BGAwakenedOne_a10` | pending | — |  |
| `BGBlueSlaver_W2d` | pending | — |  |
| `BGBlueSlaver_W3D` | pending | — |  |
| `BGBookOfStabbing` | pending | — |  |
| `BGBookOfStabbing_a1` | pending | — |  |
| `BGBookOfStabbing_a12` | pending | — |  |
| `BGBronzeAutomaton` | pending | — |  |
| `BGBronzeAutomaton_a10` | pending | — |  |
| `BGBronzeOrb_3BD` | pending | — |  |
| `BGBronzeOrb_3DB` | pending | — |  |
| `BGBronzeOrb_B3D` | pending | — |  |
| `BGBronzeOrb_DB3` | pending | — |  |
| `BGByrd_1S3_5` | pending | — |  |
| `BGByrd_31S_4` | pending | — |  |
| `BGByrd_S13_4` | pending | — |  |
| `BGByrd_S31_4` | pending | — |  |
| `BGCenturion_3B` | pending | — |  |
| `BGCenturion_B3` | pending | — |  |
| `BGChamp` | pending | — |  |
| `BGChamp_a10` | pending | — |  |
| `BGChosen` | pending | — |  |
| `BGChosen_hp16` | pending | — |  |
| `BGCorruptHeart` | pending | — |  |
| `BGCorruptHeart_a11` | pending | — |  |
| `BGCultist` | pending | — |  |
| `BGDarkling_----` | pending | — |  |
| `BGDarkling_2S3` | pending | — |  |
| `BGDarkling_32S` | pending | — |  |
| `BGDarkling_S32` | pending | — |  |
| `BGDeca` | pending | — |  |
| `BGDeca_a10` | pending | — |  |
| `BGDonu` | pending | — |  |
| `BGDonu_a10` | pending | — |  |
| `BGExploder` | pending | — |  |
| `BGFungiBeast_21S` | pending | — |  |
| `BGFungiBeast_S21` | pending | — |  |
| `BGFungiBeast_s2!` | pending | — |  |
| `BGGiantHead` | pending | — |  |
| `BGGiantHead_a1` | pending | — |  |
| `BGGiantHead_a12` | pending | — |  |
| `BGGreenLouse_1W2` | pending | — |  |
| `BGGreenLouse_21W` | pending | — |  |
| `BGGremlinAngry` | pending | — |  |
| `BGGremlinAngry_leader` | pending | — |  |
| `BGGremlinFat` | pending | — |  |
| `BGGremlinLeader` | pending | — |  |
| `BGGremlinLeader_a1` | pending | — |  |
| `BGGremlinLeader_a12` | pending | — |  |
| `BGGremlinNob` | pending | — |  |
| `BGGremlinNob_a1` | pending | — |  |
| `BGGremlinNob_a12` | pending | — |  |
| `BGGremlinSneaky` | pending | — |  |
| `BGGremlinSneaky_leader` | pending | — |  |
| `BGGremlinWizard` | pending | — |  |
| `BGHealer_2SH` | pending | — |  |
| `BGHealer_H2S` | pending | — |  |
| `BGHexaghost` | pending | — |  |
| `BGHexaghost_a10` | pending | — |  |
| `BGJawWorm` | pending | — |  |
| `BGJawWorm_d1` | pending | — |  |
| `BGJawWorm_d2_ASD` | pending | — |  |
| `BGJawWorm_d2_DAS` | pending | — |  |
| `BGJawWorm_d2_SDA` | pending | — |  |
| `BGJawWorm_d3` | pending | — |  |
| `BGLagavulin` | pending | — |  |
| `BGLagavulin_a1` | pending | — |  |
| `BGLagavulin_a12` | pending | — |  |
| `BGLooter` | pending | — |  |
| `BGLooter_a7` | pending | — |  |
| `BGLooter_hard` | pending | — |  |
| `BGMaw` | pending | — |  |
| `BGMaw_a7` | pending | — |  |
| `BGMugger` | pending | — |  |
| `BGNemesis` | pending | — |  |
| `BGNemesis_a1` | pending | — |  |
| `BGNemesis_a12` | pending | — |  |
| `BGOrb Walker_23` | pending | — |  |
| `BGOrb Walker_32` | pending | — |  |
| `BGRedLouse_21S` | pending | — |  |
| `BGRedLouse_S21` | pending | — |  |
| `BGRedLouse_hard_S22` | pending | — |  |
| `BGRedSlaver` | pending | — |  |
| `BGReptomancer` | pending | — |  |
| `BGReptomancer_a1` | pending | — |  |
| `BGReptomancer_a12` | pending | — |  |
| `BGRepulsor_3D` | pending | — |  |
| `BGRepulsor_D3` | pending | — |  |
| `BGSentry_2D` | pending | — |  |
| `BGSentry_2D_a1` | pending | — |  |
| `BGSentry_2D_a12` | pending | — |  |
| `BGSentry_3D` | pending | — |  |
| `BGSentry_D3` | pending | — |  |
| `BGSerpent` | pending | — |  |
| `BGShelledParasite` | pending | — |  |
| `BGShelledParasite_a7` | pending | — |  |
| `BGSlaverBoss` | pending | — |  |
| `BGSlaverBoss_a1` | pending | — |  |
| `BGSlaverBoss_a12` | pending | — |  |
| `BGSlimeBoss` | pending | — |  |
| `BGSlimeBoss_a10` | pending | — |  |
| `BGSnakeDagger` | pending | — |  |
| `BGSnakePlant` | pending | — |  |
| `BGSnakePlant_A7` | pending | — |  |
| `BGSnecko` | pending | — |  |
| `BGSphericGuardian` | pending | — |  |
| `BGSpikeSlime_M_2DV` | pending | — |  |
| `BGSpikeSlime_M_DV2` | pending | — |  |
| `BGSpikeSlime_M_V2D` | pending | — |  |
| `BGSpikeSlime_M_VD2` | pending | — |  |
| `BGSpikeSlime_S` | pending | — |  |
| `BGSpiker_2T` | pending | — |  |
| `BGSpiker_T2` | pending | — |  |
| `BGSpireShield` | pending | — |  |
| `BGSpireSpear` | pending | — |  |
| `BGTestLouse_1W2` | pending | — |  |
| `BGTestLouse_21W` | pending | — |  |
| `BGTheCollector` | pending | — |  |
| `BGTheCollector_a10` | pending | — |  |
| `BGTheGuardian` | pending | — |  |
| `BGTheGuardian_a10` | pending | — |  |
| `BGTimeEater` | pending | — |  |
| `BGTimeEater_a10` | pending | — |  |
| `BGTorchHead` | pending | — |  |
| `BGTransient` | pending | — |  |
| `BGWrithingMass` | pending | — |  |

## Encounters (64)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGCultist` | pending | — |  |
| `BoardGame:2 Louse` | pending | — |  |
| `BoardGame:3 Byrds` | pending | — |  |
| `BoardGame:3 Cultists` | pending | — |  |
| `BoardGame:3 Darklings` | pending | — |  |
| `BoardGame:3 Louse (Hard)` | pending | — |  |
| `BoardGame:3 Sentries` | pending | — |  |
| `BoardGame:A7 Exploder and Friends` | pending | — |  |
| `BoardGame:A7 Jaw Worm and Spike Slime` | pending | — |  |
| `BoardGame:A7 Looter and Acid Slime` | pending | — |  |
| `BoardGame:A7 Repulsor and Friends` | pending | — |  |
| `BoardGame:A7 Shelled Parasite and Fungi Beast` | pending | — |  |
| `BoardGame:A7 Spheric Guardian and Sentry A` | pending | — |  |
| `BoardGame:Angry Gremlin Team` | pending | — |  |
| `BoardGame:Another Looter (Hard)` | pending | — |  |
| `BoardGame:Automaton` | pending | — |  |
| `BoardGame:Awakened One` | pending | — |  |
| `BoardGame:Blue Slaver` | pending | — |  |
| `BoardGame:Book of Stabbing` | pending | — |  |
| `BoardGame:Centurion A` | pending | — |  |
| `BoardGame:Centurion B` | pending | — |  |
| `BoardGame:Champ` | pending | — |  |
| `BoardGame:Chosen and Byrd` | pending | — |  |
| `BoardGame:Chosen and Cultist` | pending | — |  |
| `BoardGame:Collector` | pending | — |  |
| `BoardGame:Cultist and Louse` | pending | — |  |
| `BoardGame:Cultist and SpikeSlime` | pending | — |  |
| `BoardGame:Donu and Deca` | pending | — |  |
| `BoardGame:Easy Small Slimes` | pending | — |  |
| `BoardGame:Exploder and Friends` | pending | — |  |
| `BoardGame:Fungi Beasts` | pending | — |  |
| `BoardGame:Giant Head` | pending | — |  |
| `BoardGame:Gremlin Leader` | pending | — |  |
| `BoardGame:Gremlin Nob` | pending | — |  |
| `BoardGame:Hexaghost` | pending | — |  |
| `BoardGame:Jaw Worm (Easy)` | pending | — |  |
| `BoardGame:Jaw Worm (Medium)` | pending | — |  |
| `BoardGame:Jaw Worms (Hard)` | pending | — |  |
| `BoardGame:Lagavulin` | pending | — |  |
| `BoardGame:Large Slime` | pending | — |  |
| `BoardGame:Looter` | pending | — |  |
| `BoardGame:Looter (Hard)` | pending | — |  |
| `BoardGame:Maw` | pending | — |  |
| `BoardGame:Nemesis` | pending | — |  |
| `BoardGame:Orb Walker v2.3` | pending | — |  |
| `BoardGame:Orb Walker v3.2` | pending | — |  |
| `BoardGame:Red Slaver` | pending | — |  |
| `BoardGame:Reptomancer` | pending | — |  |
| `BoardGame:Repulsor and Friends` | pending | — |  |
| `BoardGame:Shelled Parasite` | pending | — |  |
| `BoardGame:Shield and Spear` | pending | — |  |
| `BoardGame:Slime Trio` | pending | — |  |
| `BoardGame:SlimeBoss` | pending | — |  |
| `BoardGame:SnakePlant` | pending | — |  |
| `BoardGame:Sneaky Gremlin Team` | pending | — |  |
| `BoardGame:Snecko` | pending | — |  |
| `BoardGame:SphericGuardian` | pending | — |  |
| `BoardGame:Spire Growth` | pending | — |  |
| `BoardGame:Taskmaster` | pending | — |  |
| `BoardGame:The Heart` | pending | — |  |
| `BoardGame:TheGuardian` | pending | — |  |
| `BoardGame:Time Eater` | pending | — |  |
| `BoardGame:Transient` | pending | — |  |
| `BoardGame:Writhing Mass` | pending | — |  |

## Events (41)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGANoteForYourself` | pending | — |  |
| `BGAccursed Blacksmith` | pending | — |  |
| `BGBack to Basics` | pending | — |  |
| `BGBeggar` | pending | — |  |
| `BGBig Fish` | pending | — |  |
| `BGBonfire Elementals` | pending | — |  |
| `BGColosseum` | pending | — | Open ruling: incidental potion beyond printed enemy rewards unconfirmed |
| `BGCursed Tome` | pending | — |  |
| `BGDeadAdventurer` | pending | — |  |
| `BGDesigner` | pending | — |  |
| `BGDrug Dealer` | pending | — |  |
| `BGFaceTrader` | pending | — |  |
| `BGFalling` | pending | — |  |
| `BGForgottenAltar` | pending | — | HP loss wording follows imported text; English printed face pending |
| `BGGolden Idol` | pending | — | Open ruling: damage vs direct HP loss wording needs edition check |
| `BGGolden Shrine` | pending | — |  |
| `BGGolden Wing` | partial | Japanese transcription | HP loss amounts corroborated in Japanese; English printed face pending |
| `BGHallwayEncounter` | pending | — |  |
| `BGKnowing Skull` | partial | Japanese transcription | Options corroborated in Japanese; English printed face pending |
| `BGLab` | pending | — |  |
| `BGLiving Wall` | pending | — |  |
| `BGMerchantEncounter` | pending | — |  |
| `BGMindBloom` | partial | Japanese transcription | Option order corroborated in Japanese; English printed face pending |
| `BGNloth` | pending | — |  |
| `BGPurificationShrine` | pending | — |  |
| `BGScrap Ooze` | partial | Japanese transcription | HP loss amounts corroborated in Japanese; English printed face pending |
| `BGSecretPortal` | pending | — |  |
| `BGSensoryStone` | partial | Japanese transcription | Options corroborated in Japanese; English printed face pending |
| `BGThe Cleric` | pending | — |  |
| `BGThe Library` | pending | — | Open ruling: Sleep interaction with Rest relics needs printed wording check |
| `BGThe Woman in Blue` | pending | — | Open ruling: option list and purchase costs need English printed face |
| `BGTheJoust` | pending | — |  |
| `BGTheMausoleum` | pending | — |  |
| `BGTheMoaiHead` | pending | — | HP loss wording follows imported text; English printed face pending |
| `BGTombRedMask` | pending | — |  |
| `BGTransmorgrifier` | pending | — |  |
| `BGUpgrade Shrine` | pending | — |  |
| `BGWeMeetAgain` | pending | — |  |
| `BGWheel of Change` | pending | — |  |
| `BGWindingHalls` | pending | — |  |
| `BGWorldOfGoop` | partial | Japanese transcription | HP loss amounts corroborated in Japanese; English printed face pending |

## Neow blessings (20)

| Blessing | Status | Source | Notes |
| --- | --- | --- | --- |
| Neow #1: `-= -t DX` | pending | — |  |
| Neow #2: `-u -r DX` | pending | — |  |
| Neow #3: `-u -? CX` | pending | — |  |
| Neow #4: `-= -r D!` | pending | — |  |
| Neow #5: `-u -P C!` | pending | — |  |
| Neow #6: `-5 -? G!` | pending | — |  |
| Neow #7: `-= -? G%` | pending | — |  |
| Neow #8: `-u -5 C%` | pending | — |  |
| Neow #9: `-P -c G%` | pending | — |  |
| Neow #10: `-r -t D%` | pending | — |  |
| Neow #11: `-= -u GR` | pending | — |  |
| Neow #12: `-t -5 GR` | pending | — |  |
| Neow #13: `-? -c DR` | pending | — |  |
| Neow #14: `-? -t CU` | pending | — |  |
| Neow #15: `-r -5 GU` | pending | — |  |
| Neow #16: `-u -P DU` | pending | — |  |
| Neow #17: `-= -P CT` | pending | — |  |
| Neow #18: `-r -t 3T` | pending | — |  |
| Neow #19: `-t -5 C)` | pending | — |  |
| Neow #20: `-r -P CW` | pending | — |  |

## Powers (98)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `Angry` | pending | — |  |
| `BGAccuracy` | pending | — |  |
| `BGAmplifyPower` | pending | — |  |
| `BGAnger` | pending | — |  |
| `BGApotheosisPower` | pending | — |  |
| `BGBattleHymnPower` | pending | — |  |
| `BGBeatOfDeathPower` | pending | — |  |
| `BGBerserk` | pending | — |  |
| `BGChampPhase2WarningPower` | pending | — |  |
| `BGCombust` | pending | — |  |
| `BGConclusionPower` | pending | — |  |
| `BGConfusion` | pending | — |  |
| `BGConjureBladePower` | pending | — |  |
| `BGCorruptionPower` | pending | — |  |
| `BGCuriosityPower` | pending | — |  |
| `BGCurl Up` | pending | — |  |
| `BGDark Embrace` | partial | rulebook v2.30 p.18 FAQ | Exhaust-draw FAQ confirmed; printed card face pending |
| `BGDevaFormPower` | pending | — |  |
| `BGDevotionPower` | pending | — |  |
| `BGDexterity` | pending | — |  |
| `BGDifferentRowsPower` | pending | — |  |
| `BGDistractionPower` | pending | — |  |
| `BGDouble Attack` | pending | — |  |
| `BGElectroPower` | pending | — |  |
| `BGEnergyUpPower` | pending | — |  |
| `BGEstablishmentPower` | pending | — |  |
| `BGFlight` | pending | — |  |
| `BGForesightPower` | pending | — |  |
| `BGFreeAttackPower` | pending | — |  |
| `BGFreeCardPower` | pending | — |  |
| `BGInfinite Blades` | pending | — |  |
| `BGIntangible` | pending | — |  |
| `BGIntangibleEnemy` | pending | — |  |
| `BGInvinciblePower` | pending | — |  |
| `BGJuggernaut` | pending | — |  |
| `BGLikeWaterPower` | pending | — |  |
| `BGLoopPower` | pending | — |  |
| `BGLoopPower+` | pending | — |  |
| `BGMayhemPower` | pending | — |  |
| `BGMode Shift` | pending | — |  |
| `BGNoxiousFumes` | pending | — |  |
| `BGNoxiousFumesAOE` | pending | — |  |
| `BGOmegaPower` | pending | — |  |
| `BGOrbEndOfTurnPower` | pending | — |  |
| `BGOrbEvokePower` | pending | — |  |
| `BGOrbWalkerPower` | pending | — |  |
| `BGPainful Stabs` | pending | — |  |
| `BGPanachePower` | pending | — |  |
| `BGReactivePower` | pending | — |  |
| `BGRegrowPower` | pending | — |  |
| `BGRushdownPower` | pending | — |  |
| `BGSadisticPower` | pending | — |  |
| `BGShiftingPower` | pending | — |  |
| `BGSimmeringFuryPower` | pending | — |  |
| `BGSlowPower` | pending | — |  |
| `BGSpiker` | pending | — |  |
| `BGSpore Cloud` | pending | — |  |
| `BGStaticDischargePower` | pending | — |  |
| `BGStormPower` | pending | — |  |
| `BGStormPower+` | pending | — |  |
| `BGStudyPower` | pending | — |  |
| `BGSurroundedPower` | pending | — |  |
| `BGTemporaryRetainCardsPower` | pending | — |  |
| `BGTheBomb:10` | pending | — |  |
| `BGTheBomb:12` | pending | — |  |
| `BGThieveryPower` | pending | — |  |
| `BGTimeEaterPhase2WarningPower` | pending | — |  |
| `BGTimeWarpPower` | pending | — |  |
| `BGTripleAttackPower` | pending | — |  |
| `BGVulnerableWatchPlayer` | pending | — |  |
| `BGWraithFormPower` | pending | — |  |
| `Barricade` | pending | — |  |
| `BoardGame:BGAThousandCutsPower` | pending | — |  |
| `BoardGame:BGAfterImagePower` | pending | — |  |
| `BoardGame:BGBurstPower` | pending | — |  |
| `BoardGame:BGCorpseExplosionPower` | pending | — |  |
| `BoardGame:BGEchoFormPower` | pending | — |  |
| `BoardGame:BGEnvenomPower` | pending | — |  |
| `BoardGame:BGZeroDamagePower` | pending | — |  |
| `ClawDamage` | pending | — |  |
| `Demon Form` | pending | — |  |
| `Evolve` | pending | — |  |
| `Explosive` | pending | — |  |
| `Fading` | pending | — |  |
| `Feel No Pain` | pending | — |  |
| `Fire Breathing` | pending | — |  |
| `Heatsink` | pending | — |  |
| `Heatsink+` | pending | — |  |
| `MachineLearning` | pending | — |  |
| `MentalFortressPower` | pending | — |  |
| `Metallicize` | pending | — |  |
| `NirvanaPower` | pending | — |  |
| `RetainCard` | pending | — |  |
| `Ritual` | pending | — |  |
| `Sharp Hide` | pending | — |  |
| `Split` | pending | — |  |
| `ToolsOfTheTrade` | pending | — |  |
| `Unawakened` | pending | — |  |
