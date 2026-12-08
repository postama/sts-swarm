defmodule Spire.Content.BoardGame.Relics.Orrery do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGOrrery", Power.new("BGOrrery", []),
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:normal_packs, Quantity.literal(:count, 4))])
      ],
      consume_on: :equip
    )
  end
end
