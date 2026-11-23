defmodule Spire.Content.BoardGame.Powers.Burst do
  @moduledoc "Burst's next-Skill grant; Python/imported text and official p.19 separate-copy rules."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BoardGame:BGBurstPower", [],
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.kind(:skill), copies: 1, consume: 1)]
    )
  end
end
