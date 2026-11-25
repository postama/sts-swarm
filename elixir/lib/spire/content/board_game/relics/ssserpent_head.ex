defmodule Spire.Content.BoardGame.Relics.SsserpentHead do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemHook, Target}

  def definition do
    Relic.new("BGSsserpentHead", Power.new("BGSsserpentHead", []),
      run_hooks: [
        RunItemHook.new(:event_entered, [
          Effect.gain_gold(Target.relative(:self), Quantity.literal(:gold, 2))
        ])
      ]
    )
  end
end
