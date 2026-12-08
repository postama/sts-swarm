defmodule Spire.Content.BoardGame.Powers.Confusion do
  @moduledoc "Changes the first card's Energy cost to the Confusion value."
  alias Spire.{CardFilter, CardPlayRule, Power, Quantity}

  def definition do
    cost = Quantity.as(:energy, Quantity.power(:stacks))
    rule = CardPlayRule.new(CardFilter.flag(:playable), cost: cost, consume: :all)

    Power.new("BGConfusion", [],
      max_stacks: 3,
      stacking: :replace,
      duration: :end_turn,
      card_rules: [rule]
    )
  end
end
