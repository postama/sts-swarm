defmodule Spire.Content.BoardGame.Powers.TimeWarp do
  @moduledoc "Replacement card-play allowance; printed-card verification and full Time Eater encounter pending."
  alias Spire.Power

  def definition,
    do:
      Power.new("BGTimeWarpPower", [],
        restriction: Spire.PowerRestriction.card_play_budget(exempt_tags: [:shiv]),
        stacking: :replace
      )
end
