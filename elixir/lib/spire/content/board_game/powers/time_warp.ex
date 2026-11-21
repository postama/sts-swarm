defmodule Spire.Content.BoardGame.Powers.TimeWarp do
  @moduledoc "Replacement card-play allowance; printed-card verification and full Time Eater encounter pending."
  alias Spire.Power

  def definition,
    do: Power.new("BGTimeWarpPower", [], card_play_budget: true, replace_stacks_on_apply: true)
end
