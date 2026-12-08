defmodule Spire.Content.BoardGame.Relics.RegalPillow do
  @moduledoc false
  alias Spire.{Effect, Power, Quantity, Relic, RunItemHook, Target}

  def definition do
    Relic.new("BGRegal Pillow", Power.new("BGRegal Pillow", []),
      run_hooks: [
        RunItemHook.new(:rest, [Effect.heal(Target.relative(:self), Quantity.literal(:hp, 3))])
      ]
    )
  end
end
