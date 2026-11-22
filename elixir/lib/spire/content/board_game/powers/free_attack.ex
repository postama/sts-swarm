defmodule Spire.Content.BoardGame.Powers.FreeAttack do
  @moduledoc "Next Attack this turn costs zero; Python/imported text reference, printed check pending."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BGFreeAttackPower", [],
      max_stacks: 1,
      duration: :end_turn,
      card_rules: [CardPlayRule.new(CardFilter.kind(:attack), cost: :free, consume: 1)]
    )
  end
end
