defmodule Spire.Content.BoardGame.Cards do
  @moduledoc "Individually maintained board-game cards; registration does not prove printed verification."
  alias Spire.Content.BoardGame.Cards.HeavyBlade
  alias Spire.Content.BoardGame.Cards.Sentinel
  alias Spire.Content.BoardGame.Cards.DarkEmbrace

  def definitions,
    do: HeavyBlade.definitions() ++ Sentinel.definitions() ++ DarkEmbrace.definitions()

  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
