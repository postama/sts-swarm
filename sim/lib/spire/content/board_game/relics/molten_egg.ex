defmodule Spire.Content.BoardGame.Relics.MoltenEgg do
  @moduledoc false
  alias Spire.{CardFilter, Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGMolten Egg 2", Power.new("BGMolten Egg 2", []),
      run_hooks: [
        RunItemHook.new(:passive, [
          RunItemEffect.new(:upgrade_obtained, Quantity.literal(:count, 1),
            filter: CardFilter.kind(:attack)
          )
        ])
      ],
      consume_on: :depletion,
      charges: Quantity.literal(:count, 3)
    )
  end
end
