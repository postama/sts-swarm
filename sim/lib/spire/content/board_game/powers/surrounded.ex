defmodule Spire.Content.BoardGame.Powers.Surrounded do
  @moduledoc "The player picks a Facing row after all start-of-turn effects."
  alias Spire.Power

  def definition do
    Power.new("BGSurroundedPower", [], max_stacks: 1, facing_role: :choose_player_row)
  end
end
