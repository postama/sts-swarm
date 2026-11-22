defmodule Spire.Content.BoardGame.Powers.Barricade do
  @moduledoc "Structured representation of Python's persistent player_barricade flag."
  alias Spire.Power
  def definition, do: Power.new("Barricade", [], max_stacks: 1, reset_retention: [:block])
end
