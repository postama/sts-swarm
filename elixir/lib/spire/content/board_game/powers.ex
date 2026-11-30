defmodule Spire.Content.BoardGame.Powers do
  @moduledoc "Individually maintained Power definitions; see catalog evidence for source limits."
  alias Spire.Content.BoardGame.Powers.DarkEmbrace
  alias Spire.Content.BoardGame.Powers.Mayhem
  alias Spire.Content.BoardGame.Powers.DoubleAttack
  alias Spire.Content.BoardGame.Powers.Burst
  alias Spire.Content.BoardGame.Powers.TripleAttack
  alias Spire.Content.BoardGame.Powers.CorpseExplosion
  alias Spire.Content.BoardGame.Powers.Establishment
  alias Spire.Content.BoardGame.Powers.RetainCard
  alias Spire.Content.BoardGame.Powers.AfterImage
  alias Spire.Content.BoardGame.Powers.FeelNoPain
  alias Spire.Content.BoardGame.Powers.Metallicize
  alias Spire.Content.BoardGame.Powers.DemonForm
  alias Spire.Content.BoardGame.Powers.Rushdown
  alias Spire.Content.BoardGame.Powers.MentalFortress
  alias Spire.Content.BoardGame.Powers.LikeWater
  alias Spire.Content.BoardGame.Powers.SimmeringFury
  alias Spire.Content.BoardGame.Powers.Conclusion
  alias Spire.Content.BoardGame.Powers.Foresight
  alias Spire.Content.BoardGame.Powers.TimeWarp
  alias Spire.Content.BoardGame.Powers.Accuracy
  alias Spire.Content.BoardGame.Powers.InfiniteBlades
  alias Spire.Content.BoardGame.Powers.NoxiousFumes
  alias Spire.Content.BoardGame.Powers.Distraction
  alias Spire.Content.BoardGame.Powers.NoxiousFumesArea
  alias Spire.Content.BoardGame.Powers.Envenom

  alias Spire.Content.BoardGame.Powers.Study

  alias Spire.Content.BoardGame.Powers.Berserk

  alias Spire.Content.BoardGame.Powers.AThousandCuts

  alias Spire.Content.BoardGame.Powers.Juggernaut

  alias Spire.Content.BoardGame.Powers.Sadistic

  alias Spire.Content.BoardGame.Powers.FreeCard

  alias Spire.Content.BoardGame.Powers.FreeAttack

  alias Spire.Content.BoardGame.Powers.Corruption

  alias Spire.Content.BoardGame.Powers.Dexterity

  alias Spire.Content.BoardGame.Powers.Combust

  alias Spire.Content.BoardGame.Powers.BattleHymn

  alias Spire.Content.BoardGame.Powers.Barricade

  alias Spire.Content.BoardGame.Powers.Omega

  alias Spire.Content.BoardGame.Powers.Panache

  alias Spire.Content.BoardGame.Powers.Nirvana

  alias Spire.Content.BoardGame.Powers.ToolsOfTheTrade

  alias Spire.Content.BoardGame.Powers.Evolve

  alias Spire.Content.BoardGame.Powers.FireBreathing

  alias Spire.Content.BoardGame.Powers.DevaForm

  alias Spire.Content.BoardGame.Powers.InvinciblePlayer
  alias Spire.Content.BoardGame.Powers.WraithForm
  alias Spire.Content.BoardGame.Powers.Devotion
  alias Spire.Content.BoardGame.Powers.TheBomb
  alias Spire.Content.BoardGame.Powers.Apotheosis
  alias Spire.Content.BoardGame.Powers.ConjureBlade

  alias Spire.Content.BoardGame.Powers.Amplify

  alias Spire.Content.BoardGame.Powers.OrbEvoke

  alias Spire.Content.BoardGame.Powers.OrbEndOfTurn

  alias Spire.Content.BoardGame.Powers.StaticDischarge

  alias Spire.Content.BoardGame.Powers.Electro

  alias Spire.Content.BoardGame.Powers.Loop

  alias Spire.Content.BoardGame.Powers.Storm

  alias Spire.Content.BoardGame.Powers.EnergyUp

  alias Spire.Content.BoardGame.Powers.MachineLearning

  alias Spire.Content.BoardGame.Powers.TemporaryRetainCards

  alias Spire.Content.BoardGame.Powers.ClawScaling

  alias Spire.Content.BoardGame.Powers.EchoForm

  alias Spire.Content.BoardGame.Powers.Heatsinks
  alias Spire.Content.BoardGame.Powers.Enraged
  alias Spire.Content.BoardGame.Powers.OrbWalker
  alias Spire.Content.BoardGame.Powers.Flight
  alias Spire.Content.BoardGame.Powers.SporeCloud
  alias Spire.Content.BoardGame.Powers.Ritual
  alias Spire.Content.BoardGame.Powers.Slow
  alias Spire.Content.BoardGame.Powers.PainfulStabs
  alias Spire.Content.BoardGame.Powers.Angry
  alias Spire.Content.BoardGame.Powers.CurlUp
  alias Spire.Content.BoardGame.Powers.InvincibleEnemy
  alias Spire.Content.BoardGame.Powers.IntangibleEnemy
  alias Spire.Content.BoardGame.Powers.Shifting
  alias Spire.Content.BoardGame.Powers.Explosive
  alias Spire.Content.BoardGame.Powers.Fading
  alias Spire.Content.BoardGame.Powers.BeatOfDeath
  alias Spire.Content.BoardGame.Powers.Curiosity
  alias Spire.Content.BoardGame.Powers.ChampAnger
  alias Spire.Content.BoardGame.Powers.Haste
  alias Spire.Content.BoardGame.Powers.Regrow
  alias Spire.Content.BoardGame.Powers.Thievery
  alias Spire.Content.BoardGame.Powers.Confusion
  alias Spire.Content.BoardGame.Powers.SharpHide
  alias Spire.Content.BoardGame.Powers.ModeShift
  alias Spire.Content.BoardGame.Powers.VulnerableWatch
  alias Spire.Content.BoardGame.Powers.Reactive
  alias Spire.Content.BoardGame.Powers.SpikerThorns
  alias Spire.Content.BoardGame.Powers.DifferentRows
  alias Spire.Content.BoardGame.Powers.Surrounded
  alias Spire.Content.BoardGame.Powers.ZeroDamage
  alias Spire.Content.BoardGame.Monsters.{Awakened, SlimeBoss}

  def definitions,
    do: [
      Enraged.definition(),
      OrbWalker.definition(),
      Flight.definition(),
      SporeCloud.definition(),
      Ritual.definition(),
      Slow.definition(),
      PainfulStabs.definition(),
      Angry.definition(),
      CurlUp.definition(),
      InvincibleEnemy.definition(),
      IntangibleEnemy.definition(),
      Shifting.definition(),
      Explosive.definition(),
      Fading.definition(),
      BeatOfDeath.definition(),
      Curiosity.definition(),
      ChampAnger.definition(),
      Haste.definition(),
      Regrow.definition(),
      Thievery.definition(),
      Confusion.definition(),
      SharpHide.definition(),
      ModeShift.definition(),
      VulnerableWatch.definition(),
      Reactive.definition(),
      SpikerThorns.definition(),
      DifferentRows.definition(),
      Surrounded.definition(),
      ZeroDamage.definition(),
      Awakened.rebirth(Awakened.second_phase(false)),
      SlimeBoss.split_power(),
      Amplify.definition(),
      OrbEvoke.definition(),
      OrbEndOfTurn.definition(),
      StaticDischarge.definition(),
      Electro.definition(),
      Loop.definition(),
      Loop.upgraded(),
      Storm.definition(),
      Storm.upgraded(),
      EnergyUp.definition(),
      MachineLearning.definition(),
      TemporaryRetainCards.definition(),
      ClawScaling.definition(),
      EchoForm.definition(),
      Heatsinks.definition(),
      Heatsinks.upgraded(),
      Mayhem.definition(),
      DoubleAttack.definition(),
      Burst.definition(),
      TripleAttack.definition(),
      CorpseExplosion.definition(),
      Establishment.definition(),
      RetainCard.definition(),
      ConjureBlade.definition(),
      Apotheosis.definition(),
      TheBomb.definition(),
      TheBomb.upgraded(),
      Devotion.definition(),
      WraithForm.definition(),
      InvinciblePlayer.definition(),
      DevaForm.definition(),
      FireBreathing.definition(),
      Evolve.definition(),
      ToolsOfTheTrade.definition(),
      Nirvana.definition(),
      Panache.definition(),
      Omega.definition(),
      Barricade.definition(),
      BattleHymn.definition(),
      Combust.definition(),
      Dexterity.definition(),
      Corruption.definition(),
      FreeAttack.definition(),
      FreeCard.definition(),
      Sadistic.definition(),
      Juggernaut.definition(),
      AThousandCuts.definition(),
      Berserk.definition(),
      Study.definition(),
      DarkEmbrace.definition(),
      AfterImage.definition(),
      FeelNoPain.definition(),
      Metallicize.definition(),
      DemonForm.definition(),
      Rushdown.definition(),
      MentalFortress.definition(),
      LikeWater.definition(),
      SimmeringFury.definition(),
      Conclusion.definition(),
      Foresight.definition(),
      TimeWarp.definition(),
      Accuracy.definition(),
      InfiniteBlades.definition(),
      NoxiousFumes.definition(),
      Distraction.definition(),
      NoxiousFumesArea.definition(),
      Envenom.definition()
    ]

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
