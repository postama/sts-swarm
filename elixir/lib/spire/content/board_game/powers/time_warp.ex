defmodule Spire.Content.BoardGame.Powers.TimeWarp do
  @moduledoc """
  Time Warp's replacement play allowance; Python powers/time_warp.py and pinned
  BGTimeWarpPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Individual printed verification and the full Time Eater encounter remain pending.
  """
  alias Spire.Power

  def definition,
    do: Power.new("BGTimeWarpPower", [], card_play_budget: true, replace_stacks_on_apply: true)
end
