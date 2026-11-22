defmodule Spire.Content.BoardGame.Powers.Conclusion do
  @moduledoc "Temporary denial of further card plays until end of turn; printed-card verification pending."
  alias Spire.Power

  def definition,
    do:
      Power.new("BGConclusionPower", [],
        max_stacks: 1,
        restriction: Spire.PowerRestriction.block_card_play(),
        duration: :end_turn
      )
end
