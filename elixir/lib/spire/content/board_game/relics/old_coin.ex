defmodule Spire.Content.BoardGame.Relics.OldCoin do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemEffect, RunItemHook, Target}

  def definition do
    Relic.new("BGOld Coin", Power.new("BGOld Coin", []),
      run_hooks: [
        RunItemHook.new(:equip, [
          Effect.gain_gold(Target.relative(:self), Quantity.literal(:gold, 10))
        ]),
        RunItemHook.new(:passive, [RunItemEffect.new(:redraw_for_purchase)])
      ],
      consume_on: :equip
    )
  end
end
