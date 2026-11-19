defmodule Spire.Content.BoardGame.Powers do
  @moduledoc "Individually maintained Power definitions; see catalog evidence for source limits."
  alias Spire.Content.BoardGame.Powers.DarkEmbrace
  alias Spire.Content.BoardGame.Powers.AfterImage
  def definitions, do: [DarkEmbrace.definition(), AfterImage.definition()]
  def all, do: Map.new(definitions(), &{&1.key, &1})
  def fetch!(key), do: Map.fetch!(all(), key)
end
