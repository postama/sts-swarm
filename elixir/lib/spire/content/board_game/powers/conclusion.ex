defmodule Spire.Content.BoardGame.Powers.Conclusion do
  @moduledoc "Temporary denial of further card plays until end of turn; printed-card verification pending."
  alias Spire.Power

  def definition,
    do:
      Power.new("BGConclusionPower", [],
        max_stacks: 1,
        blocks_card_play: true,
        expires_after_end_turn: true
      )
end
