defmodule Spire.Content.BoardGame.Powers.DoubleAttack do
  @moduledoc "Double Tap's next-Attack grant; Python/imported text, official p.19 multiplication rules."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BGDouble Attack", [],
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.kind(:attack), copies: 1, consume: 1)]
    )
  end
end
