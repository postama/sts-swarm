defmodule Spire.Content.BoardGame.Relics.Astrolabe do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGAstrolabe", Power.new("BGAstrolabe", []),
      run_hooks: [
        RunItemHook.new(:equip, [
          RunItemEffect.new(:upgrade_cards, Quantity.literal(:count, 3), minimum: 3)
        ])
      ],
      consume_on: :equip
    )
  end
end
