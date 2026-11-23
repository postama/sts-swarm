defmodule Spire.Content.BoardGame.Powers.TripleAttack do
  @moduledoc "Blasphemy's next-Attack triple grant; Python/imported text and official p.19 copies."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BGTripleAttackPower", [],
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.kind(:attack), copies: 2, consume: 1)]
    )
  end
end
