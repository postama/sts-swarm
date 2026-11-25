defmodule Spire.Content.BoardGame.Monsters do
  @moduledoc "Registered native board-game enemy definitions, including encounter and Ascension variants."
  alias Spire.Content.BoardGame.Monsters.{Beyond, City, Exordium, Summoners, Triggered}

  def definitions,
    do:
      Exordium.definitions() ++
        City.definitions() ++
        Beyond.definitions() ++ Triggered.definitions() ++ Summoners.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
