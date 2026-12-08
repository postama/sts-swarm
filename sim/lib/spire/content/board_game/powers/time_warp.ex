defmodule Spire.Content.BoardGame.Powers.TimeWarp do
  @moduledoc "Replacement card-play allowance."
  alias Spire.Power

  def definition,
    do:
      Power.new("BGTimeWarpPower", [],
        restriction: Spire.PowerRestriction.card_play_budget(exempt_tags: [:shiv]),
        stacking: :replace
      )
end
