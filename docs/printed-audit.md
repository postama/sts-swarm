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
| Silent cards (base + upgrade faces) | 64 cards | 126 | 0 | 0 | 2 | 0 |
| Defect cards (base + upgrade faces) | 62 cards | 120 | 0 | 0 | 4 | 0 |
| Watcher cards (base + upgrade faces) | 64 cards | 126 | 0 | 0 | 2 | 0 |
| Colorless, curses, statuses & internal cards | 46 cards | 50 | 0 | 4 | 4 | 34 |
| Relics | 89 relics | 73 | 0 | 11 | 5 | 0 |
| Potions | 21 potions | 21 | 0 | 0 | 0 | 0 |
| Monsters | 140 monsters | 0 | 0 | 140 | 0 | 0 |
| Encounters | 64 encounters | 0 | 0 | 64 | 0 | 0 |
| Events | 41 events | 0 | 6 | 35 | 0 | 0 |
| Neow blessings | 20 blessings | 0 | 0 | 20 | 0 | 0 |
| Powers | 98 powers | 0 | 1 | 97 | 0 | 0 |

## Audit log

Record each verification session here (newest first).

| Date | Scope | Source | Summary |
| --- | --- | --- | --- |
| 2026-12-03 | Silent (64), Defect (62), Watcher (64), Colorless (22), Curses (10), Potions (21), Relics (78) | compendium card images (`rustywolf.github.io/sts/`) | Staged visual workflow audit (321 items / 533 faces): 5 high-severity discrepancies (`BGClaw+`, `BGMeteorStrike+`, `BGSadistic Nature`, `BGMayhem`, `BGRed Skull`), 8 minor discrepancies (`BGLegSweep`, `BGTURBO`, `BGPerseverance`, `BGAkabeko`, `BGCalipers`, `BGNinjaScroll`, `BGRed Skull` trigger, `BGRing of the Serpent`), and 13 solo-mode notes. All 10 Curses and 21 Potions matched cleanly. |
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
| `BGAThousandCuts` | verified | verified | compendium card images | |
| `BGAccuracy` | verified | verified | compendium card images | |
| `BGAcrobatics` | verified | verified | compendium card images | |
| `BGAdrenaline` | verified | verified | compendium card images | |
| `BGAfterImage` | verified | verified | compendium card images | |
| `BGAllOutAttack` | verified | verified | compendium card images | |
| `BGBackflip` | verified | verified | compendium card images | |
| `BGBackstab` | verified | verified | compendium card images | |
| `BGBane` | verified | verified | compendium card images | |
| `BGBladeDance` | verified | verified | compendium card images | |
| `BGBlur` | verified | verified | compendium card images | |
| `BGBouncingFlask` | verified | verified | compendium card images | |
| `BGBulletTime` | verified | verified | compendium card images | |
| `BGBurst` | verified | verified | compendium card images | |
| `BGCalculatedGamble` | verified | verified | compendium card images | |
| `BGCatalyst` | verified | verified | compendium card images | |
| `BGChoke` | verified | verified | compendium card images | |
| `BGCloakAndDagger` | verified | verified | compendium card images | |
| `BGConcentrate` | verified | verified | compendium card images | |
| `BGCorpseExplosion` | verified | verified | compendium card images | |
| `BGCripplingCloud` | verified | verified | compendium card images | |
| `BGDaggerSpray` | verified | verified | compendium card images | |
| `BGDaggerThrow` | verified | verified | compendium card images | |
| `BGDash` | verified | verified | compendium card images | Solo note: effect — 2 damage/block (base), 3 damage/block (upg), plus 'You may switch rows with another player.' on both faces. |
| `BGDeadlyPoison` | verified | verified | compendium card images | |
| `BGDefend_G` | verified | verified | compendium card images | Solo note: targeting — Defend+ says '2 [Block] to any player.' |
| `BGDeflect` | verified | verified | compendium card images | |
| `BGDieDieDie` | verified | verified | compendium card images | |
| `BGDistraction` | verified | verified | compendium card images | |
| `BGDodgeAndRoll` | verified | verified | compendium card images | Solo note: targeting — Dodge and Roll says '1 [Block] 1 [Block] Each [Block] can go to any player.' (and Dodge and Roll+ says '1 [Block] 1 [Block] 1 [Block] Each [Block] can go to any player.') |
| `BGDoppelganger` | verified | verified | compendium card images | |
| `BGEnvenom` | verified | verified | compendium card images | |
| `BGEscapePlan` | verified | verified | compendium card images | |
| `BGExpertise` | verified | verified | compendium card images | |
| `BGFinisher` | verified | verified | compendium card images | |
| `BGFlechettes` | verified | verified | compendium card images | |
| `BGFootwork` | verified | verified | compendium card images | |
| `BGGrandFinale` | verified | verified | compendium card images | |
| `BGInfinite Blades` | verified | verified | compendium card images | |
| `BGLegSweep` | discrepancy | discrepancy | compendium card images | Minor: effect_ordering — image: Top-to-bottom order is apply 1 Weak icon first, then gain 3 Block (base) / 4 Block (upgrade). vs Elixir: Program.sequence executes Effect.gain_card_block(self, 3/4) before Effect.apply_weak(target, 1). |
| `BGMalaise` | verified | verified | compendium card images | |
| `BGMasterful Stab` | verified | verified | compendium card images | |
| `BGNeutralize` | verified | verified | compendium card images | |
| `BGNoxiousFumes` | verified | verified | compendium card images | |
| `BGOutmaneuver` | verified | verified | compendium card images | |
| `BGPiercingWail` | verified | verified | compendium card images | |
| `BGPoisonedStab` | verified | verified | compendium card images | |
| `BGPredator` | verified | verified | compendium card images | Solo note: targeting — Both base and upgraded images state "Any player draws 2 cards." |
| `BGPrepared` | verified | verified | compendium card images | |
| `BGReflex` | verified | verified | compendium card images | |
| `BGRiddleWithHoles` | verified | verified | compendium card images | |
| `BGSetup` | verified | verified | compendium card images | Solo note: targeting — [1 green energy] / [2 green energy] to any player. Exhaust. |
| `BGSkewer` | verified | verified | compendium card images | |
| `BGSlice` | verified | verified | compendium card images | |
| `BGSneakyStrike` | verified | verified | compendium card images | |
| `BGStormOfSteel` | verified | verified | compendium card images | |
| `BGStrike_G` | verified | verified | compendium card images | |
| `BGSurvivor` | verified | verified | compendium card images | |
| `BGTactician` | verified | verified | compendium card images | |
| `BGTerror` | verified | verified | compendium card images | |
| `BGToolsOfTheTrade` | verified | verified | compendium card images | |
| `BGUnload` | verified | verified | compendium card images | |
| `BGWellLaidPlans` | verified | verified | compendium card images | |
| `BGWraithForm` | verified | verified | compendium card images | |

## Defect cards (62)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGAllForOne` | verified | verified | compendium card images | |
| `BGAmplify` | verified | verified | compendium card images | |
| `BGBallLightning` | verified | verified | compendium card images | |
| `BGBarrage` | verified | verified | compendium card images | |
| `BGBeamCell` | verified | verified | compendium card images | |
| `BGBlizzard` | verified | verified | compendium card images | |
| `BGBuffer` | verified | verified | compendium card images | |
| `BGCapacitor` | verified | verified | compendium card images | |
| `BGChaos` | verified | verified | compendium card images | |
| `BGChargeBattery` | verified | verified | compendium card images | |
| `BGClaw` | verified | discrepancy | compendium card images | High: damage — image: 1 damage, +3 damage if the topmost card of your discard pile costs 0 (total 4 damage when condition is met) vs Elixir: CardEconomy.on_top_cost(..., Quantity.literal(:energy, 0), Program.hits(..., [Quantity.literal(:damage, 3)]), Program.hits(..., [Quantity.literal(:damage, 1)])) deals 3 damage instead of 4 when the topmost card in the discard pile costs 0 |
| `BGClaw2` | verified | verified | compendium card images | |
| `BGColdSnap` | verified | verified | compendium card images | |
| `BGCompileDriver` | verified | verified | compendium card images | |
| `BGConsume` | verified | verified | compendium card images | |
| `BGCoolheaded` | verified | verified | compendium card images | |
| `BGCoreSurge` | verified | verified | compendium card images | |
| `BGDarkness` | verified | verified | compendium card images | |
| `BGDefend_B` | verified | verified | compendium card images | |
| `BGDefragment` | verified | verified | compendium card images | |
| `BGDoomAndGloom` | verified | verified | compendium card images | |
| `BGDoubleEnergy` | verified | verified | compendium card images | |
| `BGDualcast` | verified | verified | compendium card images | |
| `BGEchoForm` | verified | verified | compendium card images | |
| `BGElectrodynamics` | verified | verified | compendium card images | |
| `BGEquilibrium` | verified | verified | compendium card images | |
| `BGFTL` | verified | verified | compendium card images | |
| `BGFission` | verified | verified | compendium card images | |
| `BGForceField` | verified | verified | compendium card images | |
| `BGFusion` | verified | verified | compendium card images | |
| `BGGlacier` | verified | verified | compendium card images | |
| `BGGoForTheEyes` | verified | verified | compendium card images | |
| `BGHeatsinks` | verified | verified | compendium card images | |
| `BGHologram` | verified | verified | compendium card images | |
| `BGHyperbeam` | verified | verified | compendium card images | |
| `BGLeap` | verified | verified | compendium card images | Solo note: effect — 2/3 Block to any player. You may switch rows with another player. |
| `BGLoop` | verified | verified | compendium card images | |
| `BGMachineLearning` | verified | verified | compendium card images | |
| `BGMelter` | verified | verified | compendium card images | |
| `BGMeteorStrike` | verified | discrepancy | compendium card images | High: damage — image: 12 damage vs Elixir: 15 damage |
| `BGMultiCast` | verified | verified | compendium card images | |
| `BGOverclock` | verified | verified | compendium card images | |
| `BGRainbow` | verified | verified | compendium card images | |
| `BGRecursion` | verified | verified | compendium card images | |
| `BGRecycle` | verified | verified | compendium card images | |
| `BGReinforcedBody` | verified | verified | compendium card images | |
| `BGReprogram` | verified | verified | compendium card images | |
| `BGScrape` | verified | verified | compendium card images | |
| `BGSeek` | verified | verified | compendium card images | |
| `BGSkim` | verified | verified | compendium card images | |
| `BGStack` | verified | verified | compendium card images | |
| `BGStaticDischarge` | verified | verified | compendium card images | |
| `BGSteamBarrier` | verified | verified | compendium card images | |
| `BGStorm` | verified | verified | compendium card images | |
| `BGStreamline` | verified | verified | compendium card images | |
| `BGStrike_B` | verified | verified | compendium card images | |
| `BGSunder` | verified | verified | compendium card images | |
| `BGSweepingBeam` | verified | verified | compendium card images | |
| `BGTURBO` | discrepancy | discrepancy | compendium card images | Minor: rarity — image: Grey Common banner on both TURBO and TURBO+ (Common rarity in the board game) vs Elixir: rarity: :uncommon on both BGTURBO and BGTURBO+ in turbo.ex |
| `BGTempest` | verified | verified | compendium card images | |
| `BGThunderStrike` | verified | verified | compendium card images | |
| `BGZap` | verified | verified | compendium card images | |

## Watcher cards (64)

| Key | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- |
| `BGBattleHymn` | verified | verified | compendium card images | |
| `BGBlasphemy` | verified | verified | compendium card images | |
| `BGBrilliance` | verified | verified | compendium card images | |
| `BGCarveReality` | verified | verified | compendium card images | |
| `BGCollect` | verified | verified | compendium card images | |
| `BGConclude` | verified | verified | compendium card images | |
| `BGConjureBlade` | verified | verified | compendium card images | |
| `BGConsecrate` | verified | verified | compendium card images | |
| `BGCrescendo` | verified | verified | compendium card images | |
| `BGCrushJoints` | verified | verified | compendium card images | |
| `BGCutThroughFate` | verified | verified | compendium card images | |
| `BGDefend_W` | verified | verified | compendium card images | Solo note: targeting — Defend+ (upgrade): '2 Block to any player.' |
| `BGDeusExMachina` | verified | verified | compendium card images | |
| `BGDevaForm` | verified | verified | compendium card images | |
| `BGDevotion` | verified | verified | compendium card images | |
| `BGEmptyBody` | verified | verified | compendium card images | |
| `BGEmptyFist` | verified | verified | compendium card images | |
| `BGEmptyMind` | verified | verified | compendium card images | |
| `BGEruption` | verified | verified | compendium card images | |
| `BGEstablishment` | verified | verified | compendium card images | |
| `BGFearNoEvil` | verified | verified | compendium card images | |
| `BGFlurryOfBlows` | verified | verified | compendium card images | |
| `BGFlyingSleeves` | verified | verified | compendium card images | |
| `BGForeignInfluence` | verified | verified | compendium card images | Solo note: effect — Cost 2 Attack: '3 damage (4 on +) - or - Play a copy of the last Attack played by another player this turn.' |
| `BGForesight` | verified | verified | compendium card images | |
| `BGHalt` | verified | verified | compendium card images | |
| `BGIndignation` | verified | verified | compendium card images | |
| `BGInnerPeace` | verified | verified | compendium card images | |
| `BGJudgment` | verified | verified | compendium card images | |
| `BGJustLucky` | verified | verified | compendium card images | |
| `BGLikeWater` | verified | verified | compendium card images | |
| `BGMeditate` | verified | verified | compendium card images | |
| `BGMentalFortress` | verified | verified | compendium card images | |
| `BGNirvana` | verified | verified | compendium card images | |
| `BGOmega` | verified | verified | compendium card images | |
| `BGOmniscience` | verified | verified | compendium card images | |
| `BGPerseverance` | discrepancy | discrepancy | compendium card images | Minor: body / block_gain — image: Retain. 1[Block] / +2[Block] if this was Retained last turn. (2[Block] / +2[Block] upgraded) — "+2[Block]" modifies the single Block grant rather than granting a second separate Block instance. vs Elixir: Program.sequence([Effect.gain_card_block(own, Quantity.literal(:block, block)), Program.conditional(retained, Effect.gain_card_block(own, Quantity.literal(:block, 2)))]) executes two separate gain_card_block effects when retained, which applies :card_block_bonus (e.g., Dexterity/Footwork) and emits block-gained events twice instead of once. |
| `BGPray` | verified | verified | compendium card images | |
| `BGProstrate` | verified | verified | compendium card images | |
| `BGProtect` | verified | verified | compendium card images | |
| `BGRagnarok` | verified | verified | compendium card images | |
| `BGReachHeaven` | verified | verified | compendium card images | |
| `BGRushdown` | verified | verified | compendium card images | |
| `BGSandsOfTime` | verified | verified | compendium card images | |
| `BGSashWhip` | verified | verified | compendium card images | |
| `BGScrawl` | verified | verified | compendium card images | |
| `BGSignatureMove` | verified | verified | compendium card images | |
| `BGSimmeringFury` | verified | verified | compendium card images | |
| `BGSpiritShield` | verified | verified | compendium card images | |
| `BGStrike_W` | verified | verified | compendium card images | |
| `BGStudy` | verified | verified | compendium card images | |
| `BGSwivel` | verified | verified | compendium card images | |
| `BGTalkToTheHand` | verified | verified | compendium card images | |
| `BGTantrum` | verified | verified | compendium card images | |
| `BGThirdEye` | verified | verified | compendium card images | |
| `BGTranquility` | verified | verified | compendium card images | |
| `BGVault` | verified | verified | compendium card images | |
| `BGVigilance` | verified | verified | compendium card images | |
| `BGWallop` | verified | verified | compendium card images | |
| `BGWeave` | verified | verified | compendium card images | |
| `BGWindmillStrike` | verified | verified | compendium card images | |
| `BGWish` | verified | verified | compendium card images | |
| `BGWorship` | verified | verified | compendium card images | |
| `BGWreathOfFlame` | verified | verified | compendium card images | |

## Colorless, curses, statuses & internal cards (46)

| Key | Kind | Base | Upgrade | Source | Notes |
| --- | --- | --- | --- | --- | --- |
| `BGBurn` | status | pending | n/a | — |  |
| `BGDazed` | status | pending | n/a | — |  |
| `BGSlimed` | status | pending | n/a | — |  |
| `BGVoidCard` | status | pending | n/a | — | Check printed face and physical Status supply convention |
| `BGAscendersBane` | curse | verified | n/a | compendium card images | |
| `BGClumsy` | curse | verified | n/a | compendium card images | |
| `BGDecay` | curse | verified | n/a | compendium card images | |
| `BGDoubt` | curse | verified | n/a | compendium card images | |
| `BGInjury` | curse | verified | n/a | compendium card images | |
| `BGPain` | curse | verified | n/a | compendium card images | |
| `BGParasite` | curse | verified | n/a | compendium card images | |
| `BGRegret` | curse | verified | n/a | compendium card images | |
| `BGShame` | curse | verified | n/a | compendium card images | |
| `BGWrithe` | curse | verified | n/a | compendium card images | |
| `BGHandOfGreed` | attack | verified | verified | compendium card images | |
| `BGApotheosis` | power | verified | verified | compendium card images | |
| `BGMayhem` | power | discrepancy | discrepancy | compendium card images | High: power_trigger — image: Start of turn: Draw 1 card. Immediately play it for 0 Energy. vs Elixir: BGMayhemPower in powers/mayhem.ex is defined as an active ability with Trigger.new(:turn_end, body, actor: own, max_per_turn: 1) (allowing manual activation during the play phase and auto-triggering at :turn_end if unused, including on the turn Mayhem is played) instead of an automatic :turn_start trigger. |
| `BGThe Bomb` | power | verified | verified | compendium card images | |
| `BGMaster of Strategy` | skill | verified | verified | compendium card images | |
| `BGDramatic Entrance` | attack | verified | verified | compendium card images | |
| `BGFlash of Steel` | attack | verified | verified | compendium card images | |
| `BGMind Blast` | attack | verified | verified | compendium card images | |
| `BGSwift Strike` | attack | verified | verified | compendium card images | Solo note: row_switch_effect — Includes 'You may switch rows with another player.' on both Swift Strike and Swift Strike+. |
| `BGPanache` | power | verified | verified | compendium card images | |
| `BGSadistic Nature` | power | discrepancy | discrepancy | compendium card images | High: cost — image: Energy cost is 0 on both Sadistic Nature and Sadistic Nature+. vs Elixir: Energy cost is set to Quantity.literal(:energy, 1) (cost 1) in sadistic_nature.ex. |
| `BGBlind` | skill | verified | verified | compendium card images | |
| `BGDarkShackles` | skill | verified | verified | compendium card images | |
| `BGFinesse` | skill | verified | verified | compendium card images | |
| `BGGhostly` | skill | verified | verified | compendium card images | |
| `BGGood Instincts` | skill | verified | verified | compendium card images | Solo note: targeting — Card text says "1 [Block] to any player." (base) and "2 [Block] to any player." (upgraded). |
| `BGImpatience` | skill | verified | verified | compendium card images | |
| `BGMadness` | skill | verified | verified | compendium card images | |
| `BGPanacea` | skill | verified | verified | compendium card images | Solo note: target — Base: 'Remove all [Weak] [Vulnerable] from any player.' Upgrade: 'Remove all [Weak] [Vulnerable] from all players.' |
| `BGPurity` | skill | verified | verified | compendium card images | |
| `BGThinking Ahead` | skill | verified | verified | compendium card images | |
| `BGTrip` | skill | verified | verified | compendium card images | |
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
| `BGAkabeko` | discrepancy | compendium card images | Minor: mechanic / resource type (Strength vs HitBonus) — image: Once per combat: Gain 1 Strength (muscle icon) for one Attack. (Shop price: 6 Gold) vs Elixir: Relic.active with max_per_combat: 1 applies "vigor_for_next_attack" (duration: :attack_end) granting HitBonus.new(Condition.all([]), Quantity.literal(:damage, 1)) instead of +1 :strength resource. Shop price in relics.ex is 6 Gold. |
| `BGAnchor` | verified | compendium card images | |
| `BGAstrolabe` | verified | compendium card images | |
| `BGBag of Preparation` | verified | compendium card images | |
| `BGBird Faced Urn` | verified | compendium card images | |
| `BGBlack Blood` | verified | compendium card images | |
| `BGBlood Vial` | verified | compendium card images | |
| `BGBlue Candle` | verified | compendium card images | |
| `BGCalipers` | discrepancy | compendium card images | Minor: activation timing — image: Once per combat: Keep your leftover Block from last turn. (Shop price: 6 Gold) vs Elixir: Relic.active with max_per_combat: 1 applies "preserve_block_at_next_reset" (duration: :after_reset, reset_retention: [:block]), which must be activated on the preceding turn before enemy actions and turn_reset rather than reactively at start of next turn. Shop price in relics.ex is 6 Gold. |
| `BGCalling Bell` | verified | compendium card images | |
| `BGCaptainsWheel` | verified | compendium card images | |
| `BGCentennialPuzzle` | verified | compendium card images | |
| `BGCharonsAshes` | verified | compendium card images | |
| `BGCoffee Dripper` | verified | compendium card images | |
| `BGCrackedCore` | pending | — |  |
| `BGCursed Key` | verified | compendium card images | |
| `BGDead Branch` | verified | compendium card images | |
| `BGDiscardedHallwayEvent` | pending | — |  |
| `BGDiscardedMerchantEvent` | pending | — |  |
| `BGDiscardedOld Coin` | pending | — |  |
| `BGDollysMirror` | verified | compendium card images | Solo note: targeting — Die [1]: "Trigger a die relic ability. Its owner gains the effect." (can target any player's die relic in multiplayer, with its owner gaining the effect) |
| `BGDu-Vu Doll` | verified | compendium card images | |
| `BGDuality` | verified | compendium card images | |
| `BGEctoplasm` | verified | compendium card images | |
| `BGEmpty Cage` | verified | compendium card images | |
| `BGEnchiridion` | verified | compendium card images | |
| `BGFrozenCore` | verified | compendium card images | |
| `BGFusion Hammer` | verified | compendium card images | |
| `BGGambling Chip` | verified | compendium card images | |
| `BGGolden Idol` | verified | compendium card images | |
| `BGGoldenEye` | verified | compendium card images | |
| `BGGremlin Horn` | verified | compendium card images | |
| `BGHappy Flower` | verified | compendium card images | |
| `BGHolyWater` | verified | compendium card images | |
| `BGHornCleat` | verified | compendium card images | |
| `BGIce Cream` | verified | compendium card images | |
| `BGIncense Burner` | verified | compendium card images | |
| `BGInkBottle` | verified | compendium card images | |
| `BGLantern` | verified | compendium card images | |
| `BGMarkOfPain` | verified | compendium card images | |
| `BGMeat on the Bone` | verified | compendium card images | |
| `BGMercury Hourglass` | verified | compendium card images | |
| `BGMolten Egg 2` | verified | compendium card images | |
| `BGMummified Hand` | verified | compendium card images | |
| `BGMutagenicStrength` | verified | compendium card images | |
| `BGNecronomicon` | verified | compendium card images | |
| `BGNilry's Codex` | verified | compendium card images | Solo note: targeting / solo-mode scope — [4] Trigger a [2] ability. Its owner gains the effect. |
| `BGNinjaScroll` | discrepancy | compendium card images | Minor: payment metadata (relics.ex) — image: Standard shared-deck relic with 6 Gold merchant price (ninja_scroll_base.png). Combat effect in ninja_scroll.ex matches ('Once per combat: 1 [Shiv] 1 [Shiv] Treat each [Shiv] as a separate 0 cost Attack.'). vs Elixir: elixir/lib/spire/content/board_game/relics.ex @merchant_terms sets "BGNinjaScroll" => {6, false} (payment: false), whereas all other priced shared-deck relics have payment: true (preventing Ninja Scroll from being offered/used as relic payment in events like Face Trader or N'loth). ninja_scroll.ex itself matches the card image. |
| `BGOddly Smooth Stone` | verified | compendium card images | |
| `BGOld Coin` | verified | compendium card images | |
| `BGOmamori` | verified | compendium card images | |
| `BGOrichalcum` | verified | compendium card images | |
| `BGOrrery` | verified | compendium card images | |
| `BGPandora's Box` | verified | compendium card images | |
| `BGPeace Pipe` | verified | compendium card images | |
| `BGPen Nib` | verified | compendium card images | |
| `BGPocketwatch` | verified | compendium card images | |
| `BGPrismaticShard` | pending | — |  |
| `BGRed Skull` | discrepancy | compendium card images | High: price — image: 9 Gold (coin icon in bottom-right corner) vs Elixir: 8 Gold (in elixir/lib/spire/content/board_game/relics.ex @merchant_terms); Minor: trigger_timing — image: "Once per combat: Gain [Strength] if you shuffled your draw pile this combat." (activatable once-per-combat relic wording, like Self-Forming Clay / Centennial Puzzle) vs Elixir: Automatic Trigger.new(:draw_pile_shuffled, Effect.gain_strength(owner, 1), actor: owner, max_per_combat: 1) rather than Relic.active with a shuffled-this-combat condition |
| `BGRedMask` | verified | compendium card images | |
| `BGRegal Pillow` | verified | compendium card images | |
| `BGRing of the Serpent` | discrepancy | compendium card images | Minor: trigger_timing — image: "Start of turn: Draw a card." vs Elixir: Power.new("BGRing of the Serpent", [], turn_bonuses: [Quantity.literal(:count, 1)]) — increases the :draw phase hand draw by +1 before the die roll instead of triggering at :turn_start after the die roll |
| `BGRing of the Snake` | pending | — |  |
| `BGRunic Pyramid` | verified | compendium card images | |
| `BGSecretPortalRelic` | pending | — |  |
| `BGSelf Forming Clay` | verified | compendium card images | |
| `BGSnecko Eye` | verified | compendium card images | |
| `BGSozu` | verified | compendium card images | |
| `BGSsserpentHead` | verified | compendium card images | |
| `BGStoneCalendar` | verified | compendium card images | |
| `BGStrikeDummy` | verified | compendium card images | |
| `BGSundial` | verified | compendium card images | |
| `BGTheAbacus` | verified | compendium card images | |
| `BGTheBoot` | verified | compendium card images | |
| `BGTheCourier` | verified | compendium card images | |
| `BGTiny House` | verified | compendium card images | |
| `BGToolbox` | verified | compendium card images | |
| `BGToxic Egg 2` | verified | compendium card images | |
| `BGTungstenRod` | verified | compendium card images | |
| `BGVajra` | verified | compendium card images | |
| `BGWar Paint` | verified | compendium card images | |
| `BGWhetstone` | verified | compendium card images | |
| `BGWhite Beast Statue` | verified | compendium card images | |
| `BGWingedGreaves` | verified | compendium card images | |
| `BGWristBlade` | verified | compendium card images | |
| `BoardGame:BGMiracles` | pending | — |  |
| `BoardGame:BGShivs` | pending | — |  |
| `BoardGame:BGTheDieRelic` | pending | — |  |
| `BoardGame:BurningBlood` | pending | — |  |

## Potions (21)

| Key | Status | Source | Notes |
| --- | --- | --- | --- |
| `BGAncientPotion` | verified | compendium card images | |
| `BGAttackPotion` | verified | compendium card images | |
| `BGBlock Potion` | verified | compendium card images | |
| `BGBloodPotion` | verified | compendium card images | |
| `BGCunningPotion` | verified | compendium card images | |
| `BGDistilledChaos` | verified | compendium card images | |
| `BGElixirPotion` | verified | compendium card images | |
| `BGEnergy Potion` | verified | compendium card images | |
| `BGEntropicBrew` | verified | compendium card images | |
| `BGExplosive Potion` | verified | compendium card images | |
| `BGFairyPotion` | verified | compendium card images | |
| `BGFearPotion` | verified | compendium card images | |
| `BGFire Potion` | verified | compendium card images | |
| `BGGamblersBrew` | verified | compendium card images | |
| `BGGhostInAJar` | verified | compendium card images | |
| `BGLiquidMemories` | verified | compendium card images | |
| `BGSkillPotion` | verified | compendium card images | |
| `BGSneckoOil` | verified | compendium card images | |
| `BGSteroidPotion` | verified | compendium card images | |
| `BGSwift Potion` | verified | compendium card images | |
| `BGWeak_Potion` | verified | compendium card images | |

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
