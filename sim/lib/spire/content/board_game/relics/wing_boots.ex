defmodule Spire.Content.BoardGame.Relics.WingBoots do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGWingedGreaves", Power.new("BGWingedGreaves", []),
      run_hooks: [RunItemHook.new(:move, [RunItemEffect.new(:ignore_paths)])],
      consume_on: :depletion,
      charges: Quantity.literal(:count, 3)
    )
  end
end
