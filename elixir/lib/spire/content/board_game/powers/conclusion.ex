defmodule Spire.Content.BoardGame.Powers.Conclusion do
  @moduledoc """
  Temporary denial of further card plays. Python powers/conclusion.py and pinned
  BGConclusionPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Uses Python's one-stack gate and end-turn expiry; Java removes it next turn.
  This does not implement Java's positive card-play budget mode.
  """
  alias Spire.Power

  def definition,
    do:
      Power.new("BGConclusionPower", [],
        max_stacks: 1,
        blocks_card_play: true,
        expires_after_end_turn: true
      )
end
