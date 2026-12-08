defmodule Spire.Content.BoardGame.Relics.ToxicEgg do
  @moduledoc false
  alias Spire.{CardFilter, Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGToxic Egg 2", Power.new("BGToxic Egg 2", []),
      run_hooks: [
        RunItemHook.new(:passive, [
          RunItemEffect.new(:upgrade_obtained, Quantity.literal(:count, 1),
            filter: CardFilter.kind(:skill)
          )
        ])
      ],
      consume_on: :depletion,
      charges: Quantity.literal(:count, 3)
    )
  end
end
