defmodule Spire.Content.BoardGame.Monsters do
  @moduledoc "Registered native board-game enemy definitions, including encounter and Ascension variants."
  alias Spire.Content.BoardGame.Monsters.{
    Awakened,
    Beyond,
    Centurion,
    City,
    CohortsAndThieves,
    Exordium,
    Guardian,
    RecoveryBosses,
    ShelledParasite,
    ShieldAndSpear,
    SlimeBoss,
    Snecko,
    Summoners,
    Timed,
    Triggered,
    WrithingMass
  }

  def definitions,
    do:
      Exordium.definitions() ++
        City.definitions() ++
        Beyond.definitions() ++
        Triggered.definitions() ++
        Summoners.definitions() ++
        Timed.definitions() ++
        Awakened.definitions() ++
        SlimeBoss.definitions() ++
        RecoveryBosses.definitions() ++
        CohortsAndThieves.definitions() ++
        Snecko.definitions() ++
        Guardian.definitions() ++
        ShelledParasite.definitions() ++
        Centurion.definitions() ++
        WrithingMass.definitions() ++
        ShieldAndSpear.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
