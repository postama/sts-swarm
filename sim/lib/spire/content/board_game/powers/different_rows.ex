defmodule Spire.Content.BoardGame.Powers.DifferentRows do
  @moduledoc "Enemies with this marker occupy separate rows."
  alias Spire.Power

  def definition do
    Power.new("BGDifferentRowsPower", [], max_stacks: 1, facing_role: :distinct_enemy_rows)
  end
end
