defmodule Spire.Content.BoardGame.Relics.Whetstone do
  @moduledoc false
  alias Spire.{CardFilter, Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGWhetstone", Power.new("BGWhetstone", []),
      run_hooks: [
        RunItemHook.new(:manual, [
          RunItemEffect.new(:upgrade_first, Quantity.literal(:count, 1),
            filter: CardFilter.tag(:starter_strike)
          ),
          RunItemEffect.new(:upgrade_cards, Quantity.literal(:count, 1),
            filter: CardFilter.kind(:attack),
            minimum: 1
          )
        ])
      ],
      consume_on: :manual
    )
  end
end
