defmodule Spire.Content.BoardGame.Powers.FreeCard do
  @moduledoc "Next card this turn costs zero."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BGFreeCardPower", [],
      max_stacks: 1,
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.all([]), cost: :free, consume: 1)]
    )
  end
end
