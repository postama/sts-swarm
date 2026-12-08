defmodule Spire.Content.BoardGame.Relics.WarPaint do
  @moduledoc false
  alias Spire.{CardFilter, Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGWar Paint", Power.new("BGWar Paint", []),
      run_hooks: [
        RunItemHook.new(:manual, [
          RunItemEffect.new(:upgrade_first, Quantity.literal(:count, 1),
            filter: CardFilter.tag(:starter_defend)
          ),
          RunItemEffect.new(:upgrade_cards, Quantity.literal(:count, 1),
            filter: CardFilter.kind(:skill),
            minimum: 1
          )
        ])
      ],
      consume_on: :manual
    )
  end
end
