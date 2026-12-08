defmodule Spire.Content.BoardGame.Relics.MarkOfPain do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemEffect, RunItemHook, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:turn_start, energy, actor: owner)

    Relic.new("BGMarkOfPain", Power.new("BGMarkOfPain", [trigger]),
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:set_max_hp, Quantity.literal(:hp, 6))])
      ]
    )
  end
end
