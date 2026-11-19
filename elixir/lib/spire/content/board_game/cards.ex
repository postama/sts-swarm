defmodule Spire.Content.BoardGame.Cards do
  @moduledoc "Individually maintained board-game cards; registration does not prove printed verification."
  alias Spire.Content.BoardGame.Cards.HeavyBlade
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

  def definitions,
    do:
      HeavyBlade.definitions() ++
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
        Outmaneuver.definitions() ++ Blur.definitions() ++ BattleTrance.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
