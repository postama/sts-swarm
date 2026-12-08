defmodule Spire.Content.BoardGame.Powers.Corruption do
  @moduledoc "Persistent free Skills that Exhaust after play."
  alias Spire.{CardFilter, CardPlayRule, Power}

  def definition do
    Power.new("BGCorruptionPower", [],
      max_stacks: 1,
      card_rules: [CardPlayRule.new(CardFilter.kind(:skill), cost: :free, destination: :exhaust)]
    )
  end
end
