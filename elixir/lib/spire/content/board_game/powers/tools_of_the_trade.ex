defmodule Spire.Content.BoardGame.Powers.ToolsOfTheTrade do
  @moduledoc "Sequential start-turn draw/discard pairs; Python/imported text, printed check pending."
  alias Spire.{CardMove, CardRef, ChooseCards, Effect, Power, Program, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    discard =
      ChooseCards.new(
        own,
        :hand,
        one,
        one,
        CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard)
      )

    pair = Program.sequence([Effect.draw(own, one), discard, Program.reaction_checkpoint()])
    body = Program.repeat(Quantity.power(:stacks), pair)
    Power.new("ToolsOfTheTrade", [Trigger.new(:turn_start, body, actor: own)])
  end
end
