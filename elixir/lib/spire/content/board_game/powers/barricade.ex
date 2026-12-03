defmodule Spire.Content.BoardGame.Powers.Barricade do
  @moduledoc "Barricade persistent Block retention."
  alias Spire.Power
  def definition, do: Power.new("Barricade", [], max_stacks: 1, reset_retention: [:block])
end
