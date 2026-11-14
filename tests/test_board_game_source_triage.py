"""Pinned source accounting keeps gameplay gaps distinct from support files."""

import json
from pathlib import Path
from runpy import run_path


report = run_path(str(Path(__file__).resolve().parents[1] /
                      "scripts/catalog_coverage.py"))["report"]


def test_behavior_verification_manifest_has_unique_json_keys():
    manifest = (Path(__file__).resolve().parents[1] /
                "spire_rl/game/content/board_game/behavior_verification.json")

    def reject_duplicates(pairs):
        result = {}
        for key, value in pairs:
            assert key not in result, f"duplicate behavior verification key: {key}"
            result[key] = value
        return result

    json.loads(manifest.read_text(), object_pairs_hook=reject_duplicates)


def test_every_unmapped_source_file_is_pending_or_explicitly_triaged():
    coverage = report()
    unmapped = set(coverage["unmapped_source_paths"])
    pending = set(coverage["pending_source_paths"])
    triaged = coverage["triaged_source_paths"]
    assert unmapped == pending | set(triaged)
    assert not pending & set(triaged)
    assert triaged["cards/BGGoldenTicket_G.java"] == "shared"
    assert triaged["neow/BGNeowBossChest.java"] == "shared"
    assert triaged["neow/BGNeowRoom.java"] == "support"
    assert triaged["neow/BGNeowReward.java"] == "shared"
    assert triaged["orbs/DefaultOrb.java"] == "support"
    assert triaged["powers/BGSplitPower.java"] == "support"
    assert triaged["cards/BGStatus/BGDesync.java"] == "disabled"


def test_pinned_source_inventory_is_accounted_for_without_claiming_gameplay_completion():
    coverage = report()
    assert set(coverage["pending_source_paths"]) == {
        "neow/BGNeowEvent.java",
        "neow/BGNeowQuickStart.java"}
    assert set(coverage["partially_implemented_source_paths"]) == set(
        coverage["pending_source_paths"])
    assert "multi-character" in coverage["partially_implemented_source_paths"][
        "neow/BGNeowQuickStart.java"]["remaining"]
    assert coverage["source_files"]["neow"] == 5
    assert set(coverage["known_gameplay_gaps"]) == {
        "cards/BGBlue/BGBlizzard.java",
        "cards/BGPurple/BGIndignation.java",
        "cards/BGGreen/BGPiercingWail.java",
        "cards/BGBlue/BGSweepingBeam.java",
        "cards/BGGreen/BGGrandFinale.java",
        "cards/BGBlue/BGDoomAndGloom.java",
        "cards/BGGreen/BGAllOutAttack.java",
        "cards/BGBlue/BGHyperbeam.java",
        "cards/BGGreen/BGDieDieDie.java",
        "cards/BGColorless/BGDramaticEntrance.java",
        "cards/BGRed/BGImmolate.java",
        "cards/BGPurple/BGConsecrate.java",
        "cards/BGRed/BGCleave.java",
        "cards/BGGreen/BGDoppelganger.java",
        "powers/BGDistractionPower.java",
        "cards/BGGreen/BGBurst.java",
        "powers/BGSadisticPower.java",
        "cards/BGColorless/BGPanacea.java",
        "relics/BGPeacePipe.java",
        "relics/BGEctoplasm.java",
        "relics/BGTinyHouse.java",
        "relics/BGEmptyCage.java",
        "relics/BGAstrolabe.java",
        "relics/BGPandorasBox.java",
        "relics/BGOrrery.java",
        "relics/BGEnchiridion.java",
        "monsters/bgcity/BGBronzeOrb.java",
        "powers/BGConfusionPower.java",
        "relics/BGWristBlade.java",
        "relics/BGTungstenRod.java",
        "cards/BGBlue/BGMeteorStrike.java",
        "cards/BGBlue/BGStreamline.java",
        "cards/BGBlue/BGForceField.java",
        "cards/BGBlue/BGElectrodynamics.java",
        "cards/BGRed/BGJuggernaut.java",
        "cards/BGBlue/BGCoreSurge.java",
        "powers/BGCombustPower.java",
        "cards/BGRed/BGPerfectedStrike.java",
        "cards/BGRed/BGFeed.java",
        "cards/BGRed/BGRupture.java",
        "cards/BGRed/BGSpotWeakness.java",
        "cards/BGGreen/BGSetup.java",
        "cards/BGRed/BGSentinel.java",
        "cards/BGBlue/BGLeap.java",
        "cards/BGRed/BGTrueGrit.java",
        "cards/BGPurple/BGVigilance.java",
        "cards/BGGreen/BGDodgeAndRoll.java",
        "cards/BGBlue/BGStack.java",
        "cards/BGBlue/BGGlacier.java",
        "cards/BGPurple/BGProtect.java",
        "cards/BGColorless/BGGoodInstincts.java",
        "cards/BGRed/BGGhostlyArmor.java",
        "cards/BGRed/BGPowerThrough.java",
        "cards/BGGreen/BGBulletTime.java",
        "cards/BGRed/BGEvolve.java",
        "cards/BGRed/BGFireBreathing.java",
        "cards/BGRed/BGDefend_Red.java",
        "cards/BGBlue/BGDefend_Blue.java",
        "cards/BGGreen/BGDefend_Green.java",
        "cards/BGPurple/BGDefend_W.java",
        "powers/BGAThousandCutsPower.java",
        "cards/BGCurse/BGShame.java",
        "potions/BGExplosivePotion.java",
        "potions/BGGhostInAJar.java",
        "potions/BGBlockPotion.java",
        "potions/BGFairyPotion.java",
        "potions/BGDistilledChaos.java",
        "potions/BGCunningPotion.java",
        "relics/BGMercuryHourglass.java",
        "relics/BGCentennialPuzzle.java",
            "relics/BGSelfFormingClay.java",
            "monsters/bgexordium/BGAcidSlime_M.java",
            "monsters/bgexordium/BGSpikeSlime_M.java",
        "monsters/bgbeyond/BGAwakenedOne.java",
        "monsters/bgending/BGCorruptHeart.java",
        "monsters/bgbeyond/BGDeca.java",
        "monsters/bgbeyond/BGDarkling.java",
        "monsters/bgbeyond/BGDonu.java",
        "monsters/bgbeyond/BGGiantHead.java",
        "monsters/bgbeyond/BGNemesis.java",
        "monsters/bgbeyond/BGReptomancer.java",
        "monsters/bgbeyond/BGSpireGrowth.java",
        "monsters/bgbeyond/BGTimeEater.java",
        "monsters/bgbeyond/BGMaw.java",
        "monsters/bgbeyond/BGWrithingMass.java",
        "monsters/bgexordium/BGAcidSlime_L.java",
        "monsters/bgcity/BGBookOfStabbing.java",
        "monsters/bgcity/BGBronzeAutomaton.java",
        "monsters/bgcity/BGChamp.java",
        "monsters/bgcity/BGTheCollector.java",
        "monsters/bgcity/BGTaskmaster.java",
        "monsters/bgcity/BGChosen.java",
        "monsters/bgcity/BGGremlinLeader.java",
        "monsters/bgcity/BGShelledParasite.java",
        "monsters/bgbeyond/BGExploder.java",
        "monsters/bgcity/BGSnakePlant.java",
        "monsters/bgexordium/BGFungiBeast.java",
        "monsters/bgexordium/BGGremlinFat.java",
        "monsters/bgexordium/BGGremlinWizard.java",
        "monsters/bgexordium/BGGremlinNob.java",
        "monsters/bgexordium/BGHexaghost.java",
        "monsters/bgexordium/BGLagavulin.java",
        "monsters/bgexordium/BGSentry.java",
        "monsters/bgexordium/BGTheGuardian.java",
        "monsters/bgending/BGSpireShield.java",
        "monsters/bgending/BGSpireSpear.java",
        "monsters/bgexordium/BGSlimeBoss.java",
        "powers/BGCuriosityPower.java",
        "powers/BGBerserkPower.java",
        "powers/BGOmegaPower.java",
        "powers/BGPanachePower.java",
        "powers/BGCombustPower.java",
        "powers/BGNoxiousFumesAOEPower.java",
        "powers/BGBeatOfDeathPower.java",
        "powers/BGSpikerPower.java",
        "powers/BGInvinciblePlayerPower.java",
        "powers/BGSporeCloudPower.java"}
    assert set(coverage["reviewed_behavior_paths"]) == {
        "cards/BGPurple/BGIndignation.java",
        "cards/BGPurple/BGConsecrate.java",
        "cards/BGRed/BGCleave.java",
        "cards/BGRed/BGTwinStrike.java",
        "cards/BGRed/BGWarcry.java",
        "cards/BGRed/BGWildStrike.java",
        "cards/BGRed/BGAnger.java",
        "cards/BGRed/BGShrugItOff.java",
        "cards/BGRed/BGPommelStrike.java",
        "cards/BGRed/BGUppercut.java",
        "cards/BGRed/BGImmolate.java",
        "cards/BGRed/BGFiendFire.java",
        "powers/BGDarkEmbracePower.java",
        "cards/BGRed/BGDarkEmbrace.java",
        "powers/BGCorruptionPower.java",
        "cards/BGRed/BGCorruption.java",
        "cards/BGPurple/BGJustLucky.java",
        "cards/BGPurple/BGDeusExMachina.java",
        "cards/BGPurple/BGThirdEye.java",
        "cards/BGPurple/BGNirvana.java",
        "powers/BGForesightPower.java",
        "cards/BGPurple/BGForesight.java",
        "cards/BGPurple/BGScrawl.java",
        "cards/BGPurple/BGCutThroughFate.java",
        "cards/BGPurple/BGWindmillStrike.java",
        "cards/BGGreen/BGOutmaneuver.java",
        "cards/BGPurple/BGPerseverance.java",
        "cards/BGPurple/BGSpiritShield.java",
        "cards/BGPurple/BGReachHeaven.java",
        "cards/BGPurple/BGJudgment.java",
        "cards/BGPurple/BGFearNoEvil.java",
        "cards/BGPurple/BGCollect.java",
        "powers/BGDevotionPower.java",
        "cards/BGPurple/BGDevotion.java",
        "cards/BGPurple/BGWreathOfFlame.java",
        "cards/BGPurple/BGBrilliance.java",
        "powers/BGBattleHymnPower.java",
        "cards/BGPurple/BGBattleHymn.java",
        "cards/BGRed/BGRampage.java",
        "cards/BGRed/BGClash.java",
        "cards/BGPurple/BGBlasphemy.java",
        "cards/BGPurple/BGConclude.java",
        "cards/BGPurple/BGWallop.java",
        "relics/BGNecronomicon.java",
        "relics/BGPrismaticShard.java",
        "relics/BGSundial.java",
        "relics/BGShivs.java",
        "relics/BGSecretPortalRelic.java",
        "relics/BGWingBoots.java",
        "relics/BGToxicEgg2.java",
        "relics/BGMoltenEgg2.java",
        "relics/BGWhetstone.java",
        "relics/BGWarPaint.java",
        "relics/BGTheCourier.java",
        "relics/BGSsserpentHead.java",
        "relics/BGMiracles.java",
        "relics/BGSnakeRing.java",
        "relics/BGRingOfTheSerpent.java",
        "relics/BGOldCoin.java",
        "relics/BGRegalPillow.java",
        "relics/BGOmamori.java",
        "relics/BGRedMask.java",
        "relics/BGHolyWater.java",
        "cards/BGGreen/BGSlice.java",
        "cards/BGGreen/BGSurvivor.java",
        "cards/BGGreen/BGTerror.java",
        "cards/BGGreen/BGTactician.java",
        "cards/BGGreen/BGWellLaidPlans.java",
        "cards/BGGreen/BGUnload.java",
        "powers/BGWraithFormPower.java",
        "cards/BGGreen/BGWraithForm.java",
        "cards/BGGreen/BGToolsOfTheTrade.java",
        "cards/BGGreen/BGStormOfSteel.java",
        "cards/BGGreen/BGSneakyStrike.java",
        "cards/BGGreen/BGSkewer.java",
        "cards/BGGreen/BGRiddleWithHoles.java",
        "cards/BGGreen/BGReflex.java",
        "cards/BGGreen/BGPrepared.java",
        "cards/BGGreen/BGPredator.java",
        "cards/BGGreen/BGPiercingWail.java",
        "cards/BGGreen/BGNeutralize.java",
        "cards/BGGreen/BGLegSweep.java",
        "powers/BGInfiniteBladesPower.java",
        "cards/BGGreen/BGInfiniteBlades.java",
        "cards/BGGreen/BGGrandFinale.java",
        "cards/BGGreen/BGFootwork.java",
        "cards/BGGreen/BGFlechettes.java",
        "cards/BGGreen/BGFinisher.java",
        "cards/BGGreen/BGExpertise.java",
        "cards/BGGreen/BGEscapePlan.java",
        "powers/BGEnvenomPower.java",
        "cards/BGGreen/BGEnvenom.java",
        "cards/BGGreen/BGDoppelganger.java",
        "powers/BGDistractionPower.java",
        "cards/BGGreen/BGDistraction.java",
        "cards/BGGreen/BGDieDieDie.java",
        "cards/BGGreen/BGDeflect.java",
        "cards/BGGreen/BGDeadlyPoison.java",
        "cards/BGGreen/BGDash.java",
        "cards/BGGreen/BGDaggerThrow.java",
        "cards/BGGreen/BGDaggerSpray.java",
        "cards/BGGreen/BGCripplingCloud.java",
        "cards/BGGreen/BGCorpseExplosion.java",
        "cards/BGGreen/BGConcentrate.java",
        "cards/BGGreen/BGCloakAndDagger.java",
        "cards/BGGreen/BGChoke.java",
        "cards/BGGreen/BGCatalyst.java",
        "cards/BGGreen/BGCalculatedGamble.java",
        "cards/BGGreen/BGBladeDance.java",
        "cards/BGGreen/BGBouncingFlask.java",
        "cards/BGGreen/BGBlur.java",
        "cards/BGGreen/BGBane.java",
        "cards/BGGreen/BGBackstab.java",
        "cards/BGGreen/BGBackflip.java",
        "cards/BGGreen/BGAllOutAttack.java",
        "cards/BGGreen/BGAfterImage.java",
        "cards/BGGreen/BGAdrenaline.java",
        "cards/BGGreen/BGAcrobatics.java",
        "cards/BGGreen/BGAccuracy.java",
        "powers/BGAThousandCutsPower.java",
        "cards/BGGreen/BGAThousandCuts.java",
        "cards/BGColorless/BGShieldSpear_Spear.java",
        "cards/BGColorless/BGShieldSpear_Shield.java",
        "cards/BGColorless/BGShivSurrogate.java",
        "cards/BGColorless/BGThinkingAhead.java",
        "cards/BGColorless/BGSwiftStrike.java",
        "cards/BGColorless/BGTrip.java",
        "powers/BGSadisticPower.java",
        "cards/BGColorless/BGSadisticNature.java",
        "cards/BGColorless/BGMasterOfStrategy.java",
        "cards/BGColorless/BGPurity.java",
        "cards/BGColorless/BGPanache.java",
        "cards/BGColorless/BGImpatience.java",
        "cards/BGColorless/BGPanacea.java",
        "cards/BGColorless/BGMayhem.java",
        "cards/BGColorless/BGMadness.java",
        "cards/BGColorless/BGMindBlast.java",
        "cards/BGColorless/BGHandOfGreed.java",
        "cards/BGColorless/BGFlashOfSteel.java",
        "cards/BGColorless/BGFinesse.java",
        "cards/BGColorless/BGDramaticEntrance.java",
        "cards/BGColorless/BGDarkShackles.java",
        "cards/BGColorless/BGBlind.java",
        "cards/BGColorless/BGApparition.java",
        "cards/BGBlue/BGSweepingBeam.java",
        "cards/BGBlue/BGSkim.java",
        "cards/BGBlue/BGMelter.java",
        "cards/BGBlue/BGMachineLearning.java",
        "cards/BGColorless/BGSneckoEyeGainDazed.java",
        "cards/BGColorless/BGSneckoEyeDrawTwoCards.java",
        "cards/BGColorless/BGDuality2Damage.java",
        "cards/BGColorless/BGDuality2Block.java",
        "cards/BGRed/BGIronWaveSpear.java",
        "cards/BGRed/BGIronWaveShield.java",
        "cards/BGPurple/BGRagnarok.java",
        "cards/BGPurple/BGConjureBlade.java",
        "cards/BGGreen/BGMalaise.java",
        "cards/BGPurple/BGWish.java",
        "cards/BGColorless/BGLiveForever.java",
        "cards/BGColorless/BGFameAndFortune.java",
        "cards/BGColorless/BGBecomeAlmighty.java",
        "cards/BGColorless/BGApotheosis.java",
        "relics/BGPeacePipe.java",
        "relics/BGFusionHammer.java",
        "relics/BGEctoplasm.java",
        "relics/BGSozu.java",
        "relics/BGDollysMirror.java",
        "relics/BGCursedKey.java",
        "relics/BGSneckoEye.java",
        "relics/BGTinyHouse.java",
        "relics/BGEmptyCage.java",
        "relics/BGAstrolabe.java",
        "relics/BGPandorasBox.java",
        "relics/BGOrrery.java",
        "relics/BGNilrysCodex.java",
        "relics/BGEnchiridion.java",
        "relics/BGWhiteBeast.java",
        "relics/BGRunicPyramid.java",
        "relics/BGPocketwatch.java",
        "relics/BGNinjaScroll.java",
        "relics/BGGamblingChip.java",
        "relics/BGCallingBell.java",
        "relics/BGMarkOfPain.java",
        "relics/BGIncenseBurner.java",
        "relics/BGMeatOnTheBone.java",
        "relics/BGGoldenIdol.java",
        "relics/BGRedSkull.java",
        "cards/BGBlue/BGZap.java",
        "cards/BGBlue/BGTURBO.java",
        "cards/BGBlue/BGTempest.java",
        "cards/BGBlue/BGThunderStrike.java",
        "cards/BGBlue/BGStorm.java",
        "cards/BGBlue/BGSteamBarrier.java",
        "cards/BGBlue/BGScrape.java",
        "cards/BGBlue/BGSeek.java",
        "cards/BGBlue/BGReinforcedBody.java",
        "cards/BGBlue/BGRecycle.java",
        "cards/BGBlue/BGRecursion.java",
        "cards/BGBlue/BGRainbow.java",
        "cards/BGBlue/BGOverclock.java",
        "cards/BGBlue/BGMultiCast.java",
        "cards/BGBlue/BGHyperbeam.java",
        "cards/BGBlue/BGHologram.java",
        "cards/BGBlue/BGHeatsinks.java",
        "cards/BGBlue/BGGoForTheEyes.java",
        "cards/BGBlue/BGFusion.java",
        "powers/BGEnergyUpPower.java",
        "cards/BGBlue/BGFission.java",
        "powers/BGEchoFormPower.java",
        "cards/BGBlue/BGEchoForm.java",
        "cards/BGBlue/BGDualcast.java",
        "cards/BGBlue/BGDoubleEnergy.java",
        "cards/BGBlue/BGDoomAndGloom.java",
        "cards/BGBlue/BGDarkness.java",
        "cards/BGBlue/BGCoolheaded.java",
        "cards/BGBlue/BGChaos.java",
        "cards/BGBlue/BGCapacitor.java",
        "powers/BGAmplifyPower.java",
        "cards/BGBlue/BGAmplify.java",
        "cards/BGBlue/BGAllForOne.java",
        "cards/BGCurse/BGWrithe.java",
        "cards/BGCurse/BGAscendersBane.java",
        "cards/BGCurse/BGInjury.java",
        "powers/BGPainfulStabsPower.java",
        "monsters/bgcity/BGBookOfStabbing.java",
        "monsters/bgcity/BGGremlinLeader.java",
        "monsters/bgcity/BGBronzeOrb.java",
        "monsters/bgcity/BGTorchHead.java",
        "monsters/bgcity/BGShelledParasite.java",
        "monsters/bgcity/BGSnakePlant.java",
        "monsters/bgcity/BGChosen.java",
        "monsters/bgcity/BGSphericGuardian.java",
        "monsters/bgcity/BGSnecko.java",
        "powers/BGConfusionPower.java",
        "monsters/bgcity/BGMugger.java",
        "monsters/bgcity/BGCenturion.java",
        "monsters/bgcity/BGHealer.java",
        "monsters/bgcity/BGByrd.java",
        "monsters/bgexordium/BGLooter.java",
        "monsters/bgexordium/BGRedSlaver.java",
        "monsters/bgexordium/BGBlueSlaver.java",
        "relics/BGWristBlade.java",
        "relics/BGTheBoot.java",
        "relics/BGPenNib.java",
        "relics/BGToolbox.java",
        "relics/BGTheAbacus.java",
        "relics/BGTungstenRod.java",
        "relics/BGStoneCalendar.java",
        "relics/BGMummifiedHand.java",
        "cards/BGBlue/BGMeteorStrike.java",
        "cards/BGBlue/BGStreamline.java",
        "cards/BGBlue/BGForceField.java",
        "cards/BGBlue/BGFTL.java",
        "powers/BGElectroPower.java",
        "cards/BGBlue/BGElectrodynamics.java",
        "cards/BGBlue/BGCoreSurge.java",
        "cards/BGBlue/BGEquilibrium.java",
        "cards/BGBlue/BGBeamCell.java",
        "cards/BGBlue/BGBuffer.java",
        "cards/BGBlue/BGChargeBattery.java",
        "cards/BGBlue/BGColdSnap.java",
        "cards/BGBlue/BGCompileDriver.java",
        "cards/BGBlue/BGClaw2.java",
        "cards/BGBlue/BGClaw.java",
        "cards/BGBlue/BGBarrage.java",
        "cards/BGBlue/BGBlizzard.java",
        "cards/BGBlue/BGBallLightning.java",
        "monsters/bgexordium/BGGreenLouse.java",
        "monsters/bgexordium/BGRedLouse.java",
        "cards/BGCurse/BGParasite.java",
        "cards/BGCurse/BGClumsy.java",
        "cards/BGCurse/BGPain.java",
        "cards/BGCurse/BGShame.java",
        "cards/BGCurse/BGDoubt.java",
        "cards/BGCurse/BGRegret.java",
        "cards/BGCurse/BGDecay.java",
        "powers/BGSlowPower.java",
        "powers/BGFlightPower.java",
        "powers/BGBufferPower.java",
        "powers/BGAccuracyPower.java",
        "powers/BGAfterImagePower.java",
        "powers/BGCurlUpPower.java",
        "monsters/bgbeyond/BGSpiker.java",
        "powers/BGSpikerProccedPower.java",
        "powers/BGSpikerPower.java",
        "monsters/bgbeyond/BGRepulsor.java",
        "powers/BGExplosivePower.java",
        "monsters/bgbeyond/BGExploder.java",
        "powers/BGInvinciblePlayerPower.java",
        "potions/BGBlockPotion.java",
        "potions/BGSneckoOil.java",
        "potions/BGFirePotion.java",
        "potions/BGFairyPotion.java",
        "potions/BGFearPotion.java",
        "potions/BGWeakenPotion.java",
        "potions/BGAncientPotion.java",
        "potions/BGBloodPotion.java",
        "potions/BGSwiftPotion.java",
        "potions/BGDistilledChaos.java",
        "potions/BGLiquidMemories.java",
        "potions/BGGamblersBrew.java",
        "potions/BGExplosivePotion.java",
        "potions/BGEnergyPotion.java",
        "potions/BGElixir.java",
        "potions/BGEntropicBrew.java",
        "potions/BGAttackPotion.java",
        "potions/BGCunningPotion.java",
        "potions/BGSkillPotion.java",
        "potions/BGSteroidPotion.java",
        "potions/BGGhostInAJar.java",
        "relics/BGMercuryHourglass.java",
        "relics/BGMutagenicStrength.java",
        "relics/BGAkabeko.java",
        "relics/BGAnchor.java",
        "relics/BGCalipers.java",
        "relics/BGBirdFacedUrn.java",
        "relics/BGBurningBlood.java",
        "relics/BGBlackBlood.java",
        "relics/BGBloodVial.java",
        "relics/BGBagOfPreparation.java",
        "relics/BGInkBottle.java",
        "relics/BGOrichalcum.java",
        "relics/BGHornCleat.java",
        "relics/BGCaptainsWheel.java",
        "relics/BGCharonsAshes.java",
        "relics/BGCrackedCore.java",
        "relics/BGCoffeeDripper.java",
        "relics/BGFrozenCore.java",
        "powers/BGMetallicize2Power.java",
        "relics/BGGremlinHorn.java",
        "cards/BGColorless/BGGremlinHornDrawACard.java",
        "cards/BGColorless/BGGremlinHornGainEnergy.java",
        "relics/BGHappyFlower.java",
        "relics/BGLantern.java",
        "relics/BGIceCream.java",
        "monsters/bgexordium/BGJawWorm.java",
        "monsters/bgexordium/BGCultist.java",
        "monsters/bgexordium/BGAcidSlime_M.java",
        "monsters/bgexordium/BGAcidSlime_L.java",
        "monsters/bgexordium/BGSpikeSlime_M.java",
        "monsters/bgexordium/BGSpikeSlime_S.java",
        "monsters/bgexordium/BGGremlinFat.java",
        "monsters/bgexordium/BGGremlinSneaky.java",
        "monsters/bgexordium/BGGremlinAngry.java",
        "monsters/bgexordium/BGGremlinNob.java",
        "monsters/bgexordium/BGFungiBeast.java",
        "monsters/bgexordium/BGSentry.java",
        "monsters/bgexordium/BGLagavulin.java",
        "monsters/bgexordium/BGGremlinWizard.java",
        "orbs/BGDark.java",
        "orbs/BGFrost.java",
        "orbs/BGLightning.java",
        "powers/BGOrbEvokePower.java",
        "powers/BGAngerPower.java",
        "powers/BGSporeCloudPower.java",
        "powers/BGDexterityPower.java",
        "powers/BGPoisonProccerPower.java",
        "powers/BGPoisonPower.java",
        "powers/BGWeakPower.java",
        "powers/BGVulnerablePower.java",
        "powers/BGOrbEndOfTurnPower.java",
        "powers/BGStaticDischargePower.java",
        "powers/BGLoopPower.java",
        "cards/BGBlue/BGConsume.java",
        "cards/BGBlue/BGStaticDischarge.java",
        "cards/BGBlue/BGDefragment.java",
        "cards/BGBlue/BGLoop.java",
        "cards/BGBlue/BGReprogram.java",
        "cards/BGPurple/BGPray.java",
        "cards/BGColorless/BGTheBomb.java",
        "powers/BGTheBombPower.java",
        "cards/BGRed/BGBattleTrance.java",
        "cards/BGRed/BGEvolve.java",
        "cards/BGRed/BGFireBreathing.java",
        "cards/BGRed/BGBash.java",
        "cards/BGRed/BGInflame.java",
        "cards/BGRed/BGDemonForm.java",
        "cards/BGRed/BGFeed.java",
        "cards/BGRed/BGPerfectedStrike.java",
        "cards/BGRed/BGCombust.java",
        "cards/BGRed/BGMetallicize.java",
        "cards/BGRed/BGJuggernaut.java",
        "powers/BGJuggernautPower.java",
        "relics/BGStrikeDummy.java",
        "relics/BGGoldenEye.java",
        "relics/BGDuVuDoll.java",
        "relics/BGDuality.java",
        "relics/BGVajra.java",
        "relics/BGOddlySmoothStone.java",
        "powers/BGCombustPower.java",
        "cards/BGRed/BGRupture.java",
        "cards/BGRed/BGLimitBreak.java",
        "cards/BGBlue/BGSunder.java",
        "cards/BGRed/BGFlex.java",
        "cards/BGRed/BGSpotWeakness.java",
        "cards/BGRed/BGStrike_Red.java",
        "cards/BGBlue/BGGlacier.java",
        "cards/BGBlue/BGStack.java",
        "cards/BGGreen/BGSetup.java",
        "cards/BGRed/BGSentinel.java",
        "cards/BGBlue/BGLeap.java",
        "cards/BGGreen/BGDodgeAndRoll.java",
        "cards/BGRed/BGTrueGrit.java",
        "cards/BGPurple/BGVigilance.java",
        "cards/BGColorless/BGGoodInstincts.java",
        "cards/BGPurple/BGProtect.java",
        "cards/BGRed/BGPowerThrough.java",
        "cards/BGRed/BGGhostlyArmor.java",
        "cards/BGRed/BGFeelNoPain.java",
        "cards/BGRed/BGFlameBarrier.java",
        "cards/BGRed/BGRage.java",
        "cards/BGRed/BGDisarm.java",
        "cards/BGRed/BGClothesline.java",
        "cards/BGRed/BGBloodForBlood.java",
        "cards/BGRed/BGCarnage.java",
        "cards/BGRed/BGBarricade.java",
        "cards/BGRed/BGHeavyBlade.java",
        "cards/BGRed/BGEntrench.java",
        "cards/BGRed/BGBodySlam.java",
        "cards/BGRed/BGOffering.java",
        "cards/BGGreen/BGPoisonedStab.java",
        "cards/BGBlue/BGStrike_Blue.java",
        "cards/BGGreen/BGStrike_Green.java",
        "cards/BGPurple/BGStrike_W.java",
        "cards/BGRed/BGDefend_Red.java",
        "cards/BGBlue/BGDefend_Blue.java",
        "cards/BGGreen/BGDefend_Green.java",
        "cards/BGPurple/BGDefend_W.java",
        "cards/BGGreen/BGMasterfulStab.java",
        "cards/BGGreen/BGBulletTime.java",
        "cards/BGStatus/BGBurn.java",
        "cards/BGStatus/BGDazed.java",
        "cards/BGStatus/BGSlimed.java",
        "cards/BGStatus/BGVoidCard.java",
        "relics/BGBlueCandle.java",
        "relics/BGCentennialPuzzle.java",
        "relics/BGDeadBranch.java",
        "relics/BGSelfFormingClay.java",
    }
    assert "same-row" in coverage["known_gameplay_gaps"][
        "powers/BGSporeCloudPower.java"]
    assert 0 < coverage["with_playable_module"]["events"] < coverage["source_files"]["events"]
    assert coverage["triaged_source_paths"]["events/LockRelicsEvent.java"] == "support"
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGDistilledChaosChoice.java"] == "shared"
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGShivsUseExtraShiv.java"] == "shared"
    assert coverage["triaged_source_paths"]["cards/BGColorless/BGTheCourierConfirmPurchase.java"] == "shared"


def test_registered_encounters_are_a_separate_coverage_gap():
    coverage = report()
    assert coverage["registered_encounters"] == 65
    assert coverage["gameplay_encounters"] == 64
    assert coverage["playable_encounters"] == 64
    assert coverage["diagnostic_encounters"] == {
        "BoardGame:TestEnemy": (
            "BoardGame.java registers the base video game's JawWorm solely under this test key; "
            "the key is absent from dungeon encounter pools."
        ),
    }
    assert not coverage["pending_encounter_keys"]
    assert "BoardGame:Shield and Spear" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Donu and Deca" not in coverage["pending_encounter_keys"]
    assert "BoardGame:3 Cultists" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Easy Small Slimes" not in coverage["pending_encounter_keys"]
    assert "BoardGame:2 Louse" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Cultist and Louse" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Cultist and SpikeSlime" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Slime Trio" not in coverage["pending_encounter_keys"]
    assert "BoardGame:3 Louse (Hard)" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Fungi Beasts" not in coverage["pending_encounter_keys"]
    assert "BoardGame:3 Sentries" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Spheric Guardian and Sentry A" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Looter and Acid Slime" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Jaw Worm and Spike Slime" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Jaw Worms (Hard)" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Centurion A" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Centurion B" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Looter (Hard)" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Another Looter (Hard)" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Chosen and Cultist" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Chosen and Byrd" not in coverage["pending_encounter_keys"]
    assert "BoardGame:3 Byrds" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Shelled Parasite" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Shelled Parasite and Fungi Beast" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Exploder and Friends" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Repulsor and Friends" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Exploder and Friends" not in coverage["pending_encounter_keys"]
    assert "BoardGame:A7 Repulsor and Friends" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Orb Walker v2.3" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Orb Walker v3.2" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Transient" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Maw" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Writhing Mass" not in coverage["pending_encounter_keys"]
    assert "BoardGame:3 Darklings" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Giant Head" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Nemesis" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Reptomancer" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Time Eater" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Awakened One" not in coverage["pending_encounter_keys"]
    assert "BoardGame:The Heart" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Jaw Worm (Easy)" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Jaw Worm (Medium)" not in coverage["pending_encounter_keys"]
    assert "BGCultist" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Large Slime" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Sneaky Gremlin Team" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Angry Gremlin Team" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Blue Slaver" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Red Slaver" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Looter" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Lagavulin" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Gremlin Nob" not in coverage["pending_encounter_keys"]
    assert "BoardGame:SphericGuardian" not in coverage["pending_encounter_keys"]
    assert "BoardGame:SnakePlant" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Snecko" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Book of Stabbing" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Gremlin Leader" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Taskmaster" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Automaton" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Collector" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Champ" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Spire Growth" not in coverage["pending_encounter_keys"]
    assert "BoardGame:Hexaghost" not in coverage["pending_encounter_keys"]
    assert "BoardGame:SlimeBoss" not in coverage["pending_encounter_keys"]
    assert "BoardGame:TheGuardian" not in coverage["pending_encounter_keys"]
