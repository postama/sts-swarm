defmodule Spire.Content.BoardGame.Cards do
  @moduledoc "Individually maintained board-game cards; registration does not prove printed verification."
  alias Spire.Content.BoardGame.Cards.HeavyBlade

  def definitions, do: HeavyBlade.definitions()
  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
