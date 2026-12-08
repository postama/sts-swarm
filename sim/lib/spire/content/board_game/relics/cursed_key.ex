defmodule Spire.Content.BoardGame.Relics.CursedKey do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemEffect, RunItemHook, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, Quantity.literal(:energy, 1))
    trigger = Trigger.new(:turn_start, energy, actor: owner)

    Relic.new("BGCursed Key", Power.new("BGCursed Key", [trigger]),
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:gain_curses, Quantity.literal(:count, 2))])
      ]
    )
  end
end
