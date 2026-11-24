defmodule Spire.Content.BoardGame.Cards do
  @moduledoc "Individually maintained board-game cards; registration does not prove printed verification."
  alias Spire.Content.BoardGame.Cards.HeavyBlade
  alias Spire.Content.BoardGame.Cards.Accuracy
  alias Spire.Content.BoardGame.Cards.BladeDance
  alias Spire.Content.BoardGame.Cards.CloakAndDagger
  alias Spire.Content.BoardGame.Cards.StormOfSteel
  alias Spire.Content.BoardGame.Cards.InfiniteBlades
  alias Spire.Content.BoardGame.Cards.Slice
  alias Spire.Content.BoardGame.Cards.Deflect
  alias Spire.Content.BoardGame.Cards.RiddleWithHoles
  alias Spire.Content.BoardGame.Cards.Unload
  alias Spire.Content.BoardGame.Cards.DaggerSpray
  alias Spire.Content.BoardGame.Cards.DeadlyPoison
  alias Spire.Content.BoardGame.Cards.PoisonedStab
  alias Spire.Content.BoardGame.Cards.Catalyst
  alias Spire.Content.BoardGame.Cards.Bane
  alias Spire.Content.BoardGame.Cards.Distraction
  alias Spire.Content.BoardGame.Cards.NoxiousFumes
  alias Spire.Content.BoardGame.Cards.CripplingCloud
  alias Spire.Content.BoardGame.Cards.BouncingFlask
  alias Spire.Content.BoardGame.Cards.Envenom
  alias Spire.Content.BoardGame.Cards.Malaise
  alias Spire.Content.BoardGame.Cards.Skewer
  alias Spire.Content.BoardGame.Cards.Whirlwind
  alias Spire.Content.BoardGame.Cards.LegSweep
  alias Spire.Content.BoardGame.Cards.Meditate
  alias Spire.Content.BoardGame.Cards.Conclude
  alias Spire.Content.BoardGame.Cards.ThirdEye
  alias Spire.Content.BoardGame.Cards.CutThroughFate
  alias Spire.Content.BoardGame.Cards.JustLucky
  alias Spire.Content.BoardGame.Cards.Foresight
  alias Spire.Content.BoardGame.Cards.Weave
  alias Spire.Content.BoardGame.Cards.Sentinel
  alias Spire.Content.BoardGame.Cards.DarkEmbrace
  alias Spire.Content.BoardGame.Cards.TrueGrit
  alias Spire.Content.BoardGame.Cards.Survivor
  alias Spire.Content.BoardGame.Cards.Reflex
  alias Spire.Content.BoardGame.Cards.Tactician
  alias Spire.Content.BoardGame.Cards.Bash
  alias Spire.Content.BoardGame.Cards.TwinStrike
  alias Spire.Content.BoardGame.Cards.PommelStrike
  alias Spire.Content.BoardGame.Cards.ShrugItOff
  alias Spire.Content.BoardGame.Cards.Exhume
  alias Spire.Content.BoardGame.Cards.Headbutt
  alias Spire.Content.BoardGame.Cards.Warcry
  alias Spire.Content.BoardGame.Cards.Finisher
  alias Spire.Content.BoardGame.Cards.SneakyStrike
  alias Spire.Content.BoardGame.Cards.MasterfulStab
  alias Spire.Content.BoardGame.Cards.BloodForBlood
  alias Spire.Content.BoardGame.Cards.Prepared
  alias Spire.Content.BoardGame.Cards.AfterImage
  alias Spire.Content.BoardGame.Cards.DaggerThrow
  alias Spire.Content.BoardGame.Cards.AllOutAttack
  alias Spire.Content.BoardGame.Cards.WraithForm
  alias Spire.Content.BoardGame.Cards.Devotion
  alias Spire.Content.BoardGame.Cards.TheBomb
  alias Spire.Content.BoardGame.Cards.Judgment
  alias Spire.Content.BoardGame.Cards.EscapePlan
  alias Spire.Content.BoardGame.Cards.Apotheosis
  alias Spire.Content.BoardGame.Cards.ConjureBlade
  alias Spire.Content.BoardGame.Cards.CarveReality
  alias Spire.Content.BoardGame.Cards.Ragnarok
  alias Spire.Content.BoardGame.Cards.Feed
  alias Spire.Content.BoardGame.Cards.DoubleTap
  alias Spire.Content.BoardGame.Cards.Burst
  alias Spire.Content.BoardGame.Cards.Blasphemy
  alias Spire.Content.BoardGame.Cards.Omniscience
  alias Spire.Content.BoardGame.Cards.{WildStrike, PowerThrough, Immolate}
  alias Spire.Content.BoardGame.Cards.{SneckoEyeDrawTwoCards, SneckoEyeGainDazed}
  alias Spire.Content.BoardGame.Cards.ShivSurrogate
  alias Spire.Content.BoardGame.Cards.Doppelganger
  alias Spire.Content.BoardGame.Cards.CorpseExplosion
  alias Spire.Content.BoardGame.Cards.HandOfGreed
  alias Spire.Content.BoardGame.Cards.Mayhem
  alias Spire.Content.BoardGame.Cards.Havoc
  alias Spire.Content.BoardGame.Cards.FlameBarrier
  alias Spire.Content.BoardGame.Cards.DarkShackles
  alias Spire.Content.BoardGame.Cards.Establishment
  alias Spire.Content.BoardGame.Cards.WellLaidPlans

  alias Spire.Content.BoardGame.Cards.{
    Choke,
    ReachHeaven,
    TalkToTheHand,
    DramaticEntrance,
    WreathOfFlame
  }

  alias Spire.Content.BoardGame.Cards.Acrobatics
  alias Spire.Content.BoardGame.Cards.CalculatedGamble
  alias Spire.Content.BoardGame.Cards.FiendFire
  alias Spire.Content.BoardGame.Cards.BurningPact
  alias Spire.Content.BoardGame.Cards.Concentrate
  alias Spire.Content.BoardGame.Cards.BodySlam
  alias Spire.Content.BoardGame.Cards.Offering
  alias Spire.Content.BoardGame.Cards.Backflip
  alias Spire.Content.BoardGame.Cards.Dash
  alias Spire.Content.BoardGame.Cards.Expertise
  alias Spire.Content.BoardGame.Cards.SeeingRed
  alias Spire.Content.BoardGame.Cards.SecondWind
  alias Spire.Content.BoardGame.Cards.Purity
  alias Spire.Content.BoardGame.Cards.SeverSoul
  alias Spire.Content.BoardGame.Cards.Clash
  alias Spire.Content.BoardGame.Cards.SignatureMove
  alias Spire.Content.BoardGame.Cards.MasterOfStrategy
  alias Spire.Content.BoardGame.Cards.Scrawl
  alias Spire.Content.BoardGame.Cards.Finesse
  alias Spire.Content.BoardGame.Cards.FlashOfSteel
  alias Spire.Content.BoardGame.Cards.Flex
  alias Spire.Content.BoardGame.Cards.Outmaneuver
  alias Spire.Content.BoardGame.Cards.Blur
  alias Spire.Content.BoardGame.Cards.BattleTrance
  alias Spire.Content.BoardGame.Cards.Impervious
  alias Spire.Content.BoardGame.Cards.Clothesline
  alias Spire.Content.BoardGame.Cards.Uppercut
  alias Spire.Content.BoardGame.Cards.Rampage
  alias Spire.Content.BoardGame.Cards.Bludgeon
  alias Spire.Content.BoardGame.Cards.Carnage
  alias Spire.Content.BoardGame.Cards.Inflame
  alias Spire.Content.BoardGame.Cards.Impatience
  alias Spire.Content.BoardGame.Cards.Flechettes
  alias Spire.Content.BoardGame.Cards.MindBlast
  alias Spire.Content.BoardGame.Cards.FeelNoPain
  alias Spire.Content.BoardGame.Cards.Metallicize
  alias Spire.Content.BoardGame.Cards.DemonForm
  alias Spire.Content.BoardGame.Cards.Adrenaline
  alias Spire.Content.BoardGame.Cards.Rupture
  alias Spire.Content.BoardGame.Cards.Entrench
  alias Spire.Content.BoardGame.Cards.Rage
  alias Spire.Content.BoardGame.Cards.Disarm
  alias Spire.Content.BoardGame.Cards.Terror
  alias Spire.Content.BoardGame.Cards.SpotWeakness
  alias Spire.Content.BoardGame.Cards.SpiritShield
  alias Spire.Content.BoardGame.Cards.WindmillStrike
  alias Spire.Content.BoardGame.Cards.SandsOfTime
  alias Spire.Content.BoardGame.Cards.Perseverance
  alias Spire.Content.BoardGame.Cards.FlyingSleeves
  alias Spire.Content.BoardGame.Cards.Tranquility
  alias Spire.Content.BoardGame.Cards.Eruption
  alias Spire.Content.BoardGame.Cards.SashWhip
  alias Spire.Content.BoardGame.Cards.CrushJoints
  alias Spire.Content.BoardGame.Cards.Vigilance
  alias Spire.Content.BoardGame.Cards.EmptyFist
  alias Spire.Content.BoardGame.Cards.Crescendo
  alias Spire.Content.BoardGame.Cards.EmptyBody
  alias Spire.Content.BoardGame.Cards.EmptyMind
  alias Spire.Content.BoardGame.Cards.InnerPeace
  alias Spire.Content.BoardGame.Cards.FearNoEvil
  alias Spire.Content.BoardGame.Cards.Indignation
  alias Spire.Content.BoardGame.Cards.Rushdown
  alias Spire.Content.BoardGame.Cards.Tantrum
  alias Spire.Content.BoardGame.Cards.MentalFortress
  alias Spire.Content.BoardGame.Cards.LikeWater
  alias Spire.Content.BoardGame.Cards.SimmeringFury
  alias Spire.Content.BoardGame.Cards.Halt
  alias Spire.Content.BoardGame.Cards.Wallop
  alias Spire.Content.BoardGame.Cards.FlurryOfBlows

  alias Spire.Content.BoardGame.Cards.StrikeRed
  alias Spire.Content.BoardGame.Cards.DefendRed
  alias Spire.Content.BoardGame.Cards.StrikeGreen
  alias Spire.Content.BoardGame.Cards.DefendGreen
  alias Spire.Content.BoardGame.Cards.StrikeWatcher
  alias Spire.Content.BoardGame.Cards.DefendWatcher
  alias Spire.Content.BoardGame.Cards.Neutralize

  alias Spire.Content.BoardGame.Cards.GhostlyArmor
  alias Spire.Content.BoardGame.Cards.Protect
  alias Spire.Content.BoardGame.Cards.GoodInstincts
  alias Spire.Content.BoardGame.Cards.SwiftStrike
  alias Spire.Content.BoardGame.Cards.Blind
  alias Spire.Content.BoardGame.Cards.Trip
  alias Spire.Content.BoardGame.Cards.LimitBreak

  alias Spire.Content.BoardGame.Cards.Cleave
  alias Spire.Content.BoardGame.Cards.Consecrate
  alias Spire.Content.BoardGame.Cards.DieDieDie
  alias Spire.Content.BoardGame.Cards.GrandFinale
  alias Spire.Content.BoardGame.Cards.Shockwave

  alias Spire.Content.BoardGame.Cards.Injury
  alias Spire.Content.BoardGame.Cards.Writhe
  alias Spire.Content.BoardGame.Cards.Parasite
  alias Spire.Content.BoardGame.Cards.AscendersBane
  alias Spire.Content.BoardGame.Cards.Clumsy
  alias Spire.Content.BoardGame.Cards.Regret
  alias Spire.Content.BoardGame.Cards.Decay
  alias Spire.Content.BoardGame.Cards.Doubt
  alias Spire.Content.BoardGame.Cards.Shame
  alias Spire.Content.BoardGame.Cards.Pain

  alias Spire.Content.BoardGame.Cards.Backstab
  alias Spire.Content.BoardGame.Cards.PerfectedStrike
  alias Spire.Content.BoardGame.Cards.ForeignInfluence
  alias Spire.Content.BoardGame.Cards.Predator
  alias Spire.Content.BoardGame.Cards.DodgeAndRoll

  alias Spire.Content.BoardGame.Cards.Prostrate
  alias Spire.Content.BoardGame.Cards.Pray
  alias Spire.Content.BoardGame.Cards.Collect
  alias Spire.Content.BoardGame.Cards.DeusExMachina
  alias Spire.Content.BoardGame.Cards.Worship
  alias Spire.Content.BoardGame.Cards.Brilliance

  alias Spire.Content.BoardGame.Cards.Study

  alias Spire.Content.BoardGame.Cards.Berserk

  alias Spire.Content.BoardGame.Cards.AThousandCuts

  alias Spire.Content.BoardGame.Cards.Juggernaut

  alias Spire.Content.BoardGame.Cards.SadisticNature

  alias Spire.Content.BoardGame.Cards.Madness

  alias Spire.Content.BoardGame.Cards.Swivel

  alias Spire.Content.BoardGame.Cards.Corruption

  alias Spire.Content.BoardGame.Cards.BulletTime

  alias Spire.Content.BoardGame.Cards.ThinkingAhead

  alias Spire.Content.BoardGame.Cards.IronWave
  alias Spire.Content.BoardGame.Cards.IronWaveSpear
  alias Spire.Content.BoardGame.Cards.IronWaveShield

  alias Spire.Content.BoardGame.Cards.Wish
  alias Spire.Content.BoardGame.Cards.BecomeAlmighty
  alias Spire.Content.BoardGame.Cards.LiveForever
  alias Spire.Content.BoardGame.Cards.FameAndFortune

  alias Spire.Content.BoardGame.Cards.Anger
  alias Spire.Content.BoardGame.Cards.Setup
  alias Spire.Content.BoardGame.Cards.Panacea
  alias Spire.Content.BoardGame.Cards.PiercingWail
  alias Spire.Content.BoardGame.Cards.Vault

  alias Spire.Content.BoardGame.Cards.Footwork

  alias Spire.Content.BoardGame.Cards.Dazed
  alias Spire.Content.BoardGame.Cards.Slimed
  alias Spire.Content.BoardGame.Cards.Burn
  alias Spire.Content.BoardGame.Cards.VoidCard
  alias Spire.Content.BoardGame.Cards.Duality2Block
  alias Spire.Content.BoardGame.Cards.Duality2Damage
  alias Spire.Content.BoardGame.Cards.GremlinHornDrawACard
  alias Spire.Content.BoardGame.Cards.GremlinHornGainEnergy

  alias Spire.Content.BoardGame.Cards.Combust

  alias Spire.Content.BoardGame.Cards.BattleHymn

  alias Spire.Content.BoardGame.Cards.Barricade

  alias Spire.Content.BoardGame.Cards.Omega

  alias Spire.Content.BoardGame.Cards.Panache

  alias Spire.Content.BoardGame.Cards.Nirvana

  alias Spire.Content.BoardGame.Cards.ToolsOfTheTrade

  alias Spire.Content.BoardGame.Cards.Evolve

  alias Spire.Content.BoardGame.Cards.FireBreathing

  alias Spire.Content.BoardGame.Cards.DevaForm

  alias Spire.Content.BoardGame.Cards.Apparition

  alias Spire.Content.BoardGame.Cards.StrikeBlue

  alias Spire.Content.BoardGame.Cards.DefendBlue

  alias Spire.Content.BoardGame.Cards.Leap

  alias Spire.Content.BoardGame.Cards.Skim

  alias Spire.Content.BoardGame.Cards.BeamCell

  alias Spire.Content.BoardGame.Cards.GoForTheEyes

  alias Spire.Content.BoardGame.Cards.Melter

  alias Spire.Content.BoardGame.Cards.SweepingBeam

  alias Spire.Content.BoardGame.Cards.Sunder

  alias Spire.Content.BoardGame.Cards.DoubleEnergy

  alias Spire.Content.BoardGame.Cards.Zap

  alias Spire.Content.BoardGame.Cards.Darkness

  alias Spire.Content.BoardGame.Cards.BallLightning

  alias Spire.Content.BoardGame.Cards.ColdSnap

  alias Spire.Content.BoardGame.Cards.Coolheaded

  alias Spire.Content.BoardGame.Cards.Glacier

  alias Spire.Content.BoardGame.Cards.DoomAndGloom

  alias Spire.Content.BoardGame.Cards.Rainbow

  alias Spire.Content.BoardGame.Cards.Tempest

  alias Spire.Content.BoardGame.Cards.ReinforcedBody

  alias Spire.Content.BoardGame.Cards.Barrage

  alias Spire.Content.BoardGame.Cards.Blizzard

  alias Spire.Content.BoardGame.Cards.ThunderStrike

  alias Spire.Content.BoardGame.Cards.ChargeBattery

  alias Spire.Content.BoardGame.Cards.CompileDriver

  alias Spire.Content.BoardGame.Cards.Stack

  alias Spire.Content.BoardGame.Cards.Streamline

  alias Spire.Content.BoardGame.Cards.MeteorStrike

  alias Spire.Content.BoardGame.Cards.ForceField

  alias Spire.Content.BoardGame.Cards.Dualcast

  alias Spire.Content.BoardGame.Cards.MultiCast

  alias Spire.Content.BoardGame.Cards.Chaos

  alias Spire.Content.BoardGame.Cards.Reprogram

  alias Spire.Content.BoardGame.Cards.Hyperbeam

  alias Spire.Content.BoardGame.Cards.Capacitor

  alias Spire.Content.BoardGame.Cards.FTL

  alias Spire.Content.BoardGame.Cards.Hologram

  alias Spire.Content.BoardGame.Cards.Seek

  alias Spire.Content.BoardGame.Cards.Recursion

  alias Spire.Content.BoardGame.Cards.Fission

  alias Spire.Content.BoardGame.Cards.Amplify

  alias Spire.Content.BoardGame.Cards.Consume

  alias Spire.Content.BoardGame.Cards.Defragment

  alias Spire.Content.BoardGame.Cards.StaticDischarge

  alias Spire.Content.BoardGame.Cards.Electrodynamics

  alias Spire.Content.BoardGame.Cards.Loop

  alias Spire.Content.BoardGame.Cards.Storm

  alias Spire.Content.BoardGame.Cards.Fusion

  alias Spire.Content.BoardGame.Cards.MachineLearning

  alias Spire.Content.BoardGame.Cards.Equilibrium

  alias Spire.Content.BoardGame.Cards.AllForOne

  alias Spire.Content.BoardGame.Cards.Scrape

  alias Spire.Content.BoardGame.Cards.Claw

  alias Spire.Content.BoardGame.Cards.SteamBarrier

  alias Spire.Content.BoardGame.Cards.TURBO

  alias Spire.Content.BoardGame.Cards.Overclock

  alias Spire.Content.BoardGame.Cards.Recycle

  alias Spire.Content.BoardGame.Cards.ClawScaling

  alias Spire.Content.BoardGame.Cards.EchoForm

  alias Spire.Content.BoardGame.Cards.Heatsinks

  alias Spire.Content.BoardGame.Cards.CoreSurge

  alias Spire.Content.BoardGame.Cards.Buffer

  def definitions,
    do:
      StrikeBlue.definitions() ++
        DefendBlue.definitions() ++
        Leap.definitions() ++
        Skim.definitions() ++
        BeamCell.definitions() ++
        GoForTheEyes.definitions() ++
        Melter.definitions() ++
        SweepingBeam.definitions() ++
        Sunder.definitions() ++
        DoubleEnergy.definitions() ++
        Zap.definitions() ++
        Darkness.definitions() ++
        BallLightning.definitions() ++
        ColdSnap.definitions() ++
        Coolheaded.definitions() ++
        Glacier.definitions() ++
        DoomAndGloom.definitions() ++
        Rainbow.definitions() ++
        Tempest.definitions() ++
        ReinforcedBody.definitions() ++
        Barrage.definitions() ++
        Blizzard.definitions() ++
        ThunderStrike.definitions() ++
        ChargeBattery.definitions() ++
        CompileDriver.definitions() ++
        Stack.definitions() ++
        Streamline.definitions() ++
        MeteorStrike.definitions() ++
        ForceField.definitions() ++
        Dualcast.definitions() ++
        MultiCast.definitions() ++
        Chaos.definitions() ++
        Reprogram.definitions() ++
        Hyperbeam.definitions() ++
        Capacitor.definitions() ++
        FTL.definitions() ++
        Hologram.definitions() ++
        Seek.definitions() ++
        Recursion.definitions() ++
        Fission.definitions() ++
        Amplify.definitions() ++
        Consume.definitions() ++
        Defragment.definitions() ++
        StaticDischarge.definitions() ++
        Electrodynamics.definitions() ++
        Loop.definitions() ++
        Storm.definitions() ++
        Fusion.definitions() ++
        MachineLearning.definitions() ++
        Equilibrium.definitions() ++
        AllForOne.definitions() ++
        Scrape.definitions() ++
        Claw.definitions() ++
        SteamBarrier.definitions() ++
        TURBO.definitions() ++
        Overclock.definitions() ++
        Recycle.definitions() ++
        ClawScaling.definitions() ++
        EchoForm.definitions() ++
        Heatsinks.definitions() ++
        CoreSurge.definitions() ++
        Buffer.definitions() ++
        Apparition.definitions() ++
        DevaForm.definitions() ++
        FireBreathing.definitions() ++
        Evolve.definitions() ++
        ToolsOfTheTrade.definitions() ++
        Nirvana.definitions() ++
        Panache.definitions() ++
        Omega.definitions() ++
        Barricade.definitions() ++
        BattleHymn.definitions() ++
        Dazed.definitions() ++
        Slimed.definitions() ++
        Combust.definitions() ++
        Burn.definitions() ++
        VoidCard.definitions() ++
        Duality2Block.definitions() ++
        Duality2Damage.definitions() ++
        GremlinHornDrawACard.definitions() ++
        GremlinHornGainEnergy.definitions() ++
        Footwork.definitions() ++
        Anger.definitions() ++
        Setup.definitions() ++
        Panacea.definitions() ++
        PiercingWail.definitions() ++
        Vault.definitions() ++
        Wish.definitions() ++
        BecomeAlmighty.definitions() ++
        LiveForever.definitions() ++
        FameAndFortune.definitions() ++
        IronWave.definitions() ++
        IronWaveSpear.definitions() ++
        IronWaveShield.definitions() ++
        ThinkingAhead.definitions() ++
        BulletTime.definitions() ++
        Corruption.definitions() ++
        Swivel.definitions() ++
        Madness.definitions() ++
        SadisticNature.definitions() ++
        Juggernaut.definitions() ++
        AThousandCuts.definitions() ++
        Berserk.definitions() ++
        Study.definitions() ++
        Prostrate.definitions() ++
        Pray.definitions() ++
        Collect.definitions() ++
        DeusExMachina.definitions() ++
        Worship.definitions() ++
        Brilliance.definitions() ++
        Backstab.definitions() ++
        PerfectedStrike.definitions() ++
        ForeignInfluence.definitions() ++
        Predator.definitions() ++
        DodgeAndRoll.definitions() ++
        Injury.definitions() ++
        Writhe.definitions() ++
        Clumsy.definitions() ++
        AscendersBane.definitions() ++
        Parasite.definitions() ++
        Regret.definitions() ++
        Decay.definitions() ++
        Doubt.definitions() ++
        Shame.definitions() ++
        Pain.definitions() ++
        Cleave.definitions() ++
        Consecrate.definitions() ++
        DieDieDie.definitions() ++
        GrandFinale.definitions() ++
        Shockwave.definitions() ++
        GhostlyArmor.definitions() ++
        Protect.definitions() ++
        GoodInstincts.definitions() ++
        SwiftStrike.definitions() ++
        Blind.definitions() ++
        Trip.definitions() ++
        LimitBreak.definitions() ++
        StrikeRed.definitions() ++
        DefendRed.definitions() ++
        StrikeGreen.definitions() ++
        DefendGreen.definitions() ++
        StrikeWatcher.definitions() ++
        DefendWatcher.definitions() ++
        Neutralize.definitions() ++
        HeavyBlade.definitions() ++
        Accuracy.definitions() ++
        BladeDance.definitions() ++
        CloakAndDagger.definitions() ++
        StormOfSteel.definitions() ++
        InfiniteBlades.definitions() ++
        Slice.definitions() ++
        Deflect.definitions() ++
        RiddleWithHoles.definitions() ++
        Unload.definitions() ++
        DaggerSpray.definitions() ++
        DeadlyPoison.definitions() ++
        PoisonedStab.definitions() ++
        Catalyst.definitions() ++
        Bane.definitions() ++
        Distraction.definitions() ++
        NoxiousFumes.definitions() ++
        CripplingCloud.definitions() ++
        BouncingFlask.definitions() ++
        Envenom.definitions() ++
        Malaise.definitions() ++
        Skewer.definitions() ++
        Whirlwind.definitions() ++
        LegSweep.definitions() ++
        Sentinel.definitions() ++
        DarkEmbrace.definitions() ++
        TrueGrit.definitions() ++
        Survivor.definitions() ++
        Reflex.definitions() ++
        Tactician.definitions() ++
        Bash.definitions() ++
        TwinStrike.definitions() ++
        PommelStrike.definitions() ++
        ShrugItOff.definitions() ++
        Exhume.definitions() ++
        Headbutt.definitions() ++
        Warcry.definitions() ++
        Finisher.definitions() ++
        SneakyStrike.definitions() ++
        MasterfulStab.definitions() ++
        BloodForBlood.definitions() ++
        Prepared.definitions() ++
        AfterImage.definitions() ++
        DaggerThrow.definitions() ++
        Acrobatics.definitions() ++
        CalculatedGamble.definitions() ++
        FiendFire.definitions() ++
        BurningPact.definitions() ++
        Concentrate.definitions() ++
        BodySlam.definitions() ++
        Offering.definitions() ++
        Backflip.definitions() ++
        Dash.definitions() ++
        Expertise.definitions() ++
        SeeingRed.definitions() ++
        SecondWind.definitions() ++
        Purity.definitions() ++
        SeverSoul.definitions() ++
        Clash.definitions() ++
        SignatureMove.definitions() ++
        MasterOfStrategy.definitions() ++
        Scrawl.definitions() ++
        Finesse.definitions() ++
        FlashOfSteel.definitions() ++
        Flex.definitions() ++
        Outmaneuver.definitions() ++
        Blur.definitions() ++
        BattleTrance.definitions() ++
        Impervious.definitions() ++
        Clothesline.definitions() ++
        Uppercut.definitions() ++
        Rampage.definitions() ++
        Bludgeon.definitions() ++
        Carnage.definitions() ++
        Inflame.definitions() ++
        Impatience.definitions() ++
        Flechettes.definitions() ++
        MindBlast.definitions() ++
        FeelNoPain.definitions() ++
        Metallicize.definitions() ++
        DemonForm.definitions() ++
        Adrenaline.definitions() ++
        Rupture.definitions() ++
        Entrench.definitions() ++
        Rage.definitions() ++
        Disarm.definitions() ++
        Terror.definitions() ++
        SpotWeakness.definitions() ++
        SpiritShield.definitions() ++
        WindmillStrike.definitions() ++
        SandsOfTime.definitions() ++
        Perseverance.definitions() ++
        FlyingSleeves.definitions() ++
        Tranquility.definitions() ++
        Eruption.definitions() ++
        SashWhip.definitions() ++
        CrushJoints.definitions() ++
        Vigilance.definitions() ++
        EmptyFist.definitions() ++
        Crescendo.definitions() ++
        EmptyBody.definitions() ++
        EmptyMind.definitions() ++
        InnerPeace.definitions() ++
        FearNoEvil.definitions() ++
        Indignation.definitions() ++
        Rushdown.definitions() ++
        Tantrum.definitions() ++
        MentalFortress.definitions() ++
        LikeWater.definitions() ++
        SimmeringFury.definitions() ++
        Weave.definitions() ++
        Foresight.definitions() ++
        JustLucky.definitions() ++
        CutThroughFate.definitions() ++
        ThirdEye.definitions() ++
        Conclude.definitions() ++
        Halt.definitions() ++
        Wallop.definitions() ++
        FlurryOfBlows.definitions() ++
        Meditate.definitions() ++
        AllOutAttack.definitions() ++
        WraithForm.definitions() ++
        Devotion.definitions() ++
        TheBomb.definitions() ++
        Judgment.definitions() ++
        EscapePlan.definitions() ++
        Apotheosis.definitions() ++
        ConjureBlade.definitions() ++
        Choke.definitions() ++
        ReachHeaven.definitions() ++
        TalkToTheHand.definitions() ++
        DramaticEntrance.definitions() ++
        WreathOfFlame.definitions() ++
        CarveReality.definitions() ++
        Ragnarok.definitions() ++
        WellLaidPlans.definitions() ++
        Establishment.definitions() ++
        DarkShackles.definitions() ++
        FlameBarrier.definitions() ++
        Havoc.definitions() ++
        Mayhem.definitions() ++
        HandOfGreed.definitions() ++
        Feed.definitions() ++
        DoubleTap.definitions() ++
        Burst.definitions() ++
        Blasphemy.definitions() ++
        Omniscience.definitions() ++
        CorpseExplosion.definitions() ++
        Doppelganger.definitions() ++
        WildStrike.definitions() ++
        PowerThrough.definitions() ++
        Immolate.definitions() ++
        ShivSurrogate.definitions() ++
        SneckoEyeDrawTwoCards.definitions() ++ SneckoEyeGainDazed.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
