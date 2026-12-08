defmodule Spire.Content.BoardGame.Relics.CoffeeDripper do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemEffect, RunItemHook, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:turn_start, energy, actor: owner)

    Relic.new("BGCoffee Dripper", Power.new("BGCoffee Dripper", [trigger]),
      run_hooks: [RunItemHook.new(:passive, [RunItemEffect.new(:block_rest)])]
    )
  end
end
