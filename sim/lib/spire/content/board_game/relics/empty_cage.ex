defmodule Spire.Content.BoardGame.Relics.EmptyCage do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGEmpty Cage", Power.new("BGEmpty Cage", []),
      run_hooks: [
        RunItemHook.new(:equip, [RunItemEffect.new(:remove_cards, Quantity.literal(:count, 2))])
      ],
      consume_on: :equip
    )
  end
end
