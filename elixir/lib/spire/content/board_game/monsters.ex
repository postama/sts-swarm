defmodule Spire.Content.BoardGame.Monsters do
  @moduledoc "Registered native board-game enemy definitions, including encounter and Ascension variants."
  alias Spire.Content.BoardGame.Monsters.{
    Awakened,
    Beyond,
    City,
    Exordium,
    SlimeBoss,
    Summoners,
    Timed,
    Triggered
  }

  def definitions,
    do:
      Exordium.definitions() ++
        City.definitions() ++
        Beyond.definitions() ++
        Triggered.definitions() ++
        Summoners.definitions() ++
        Timed.definitions() ++ Awakened.definitions() ++ SlimeBoss.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
