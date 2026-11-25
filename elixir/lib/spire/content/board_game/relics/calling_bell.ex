defmodule Spire.Content.BoardGame.Relics.CallingBell do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGCalling Bell", Power.new("BGCalling Bell", []),
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:relic_offer, Quantity.literal(:count, 3))]),
        RunItemHook.new(:after_relic_offers, [
          RunItemEffect.new(:gain_curses, Quantity.literal(:count, 1))
        ])
      ],
      consume_on: :equip
    )
  end
end
