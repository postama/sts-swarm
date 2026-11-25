defmodule Spire.Content.BoardGame.Relics.PandorasBox do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGPandora's Box", Power.new("BGPandora's Box", []),
      run_hooks: [
        RunItemHook.new(:equip, [
          RunItemEffect.new(:transform_cards, Quantity.literal(:count, 3), minimum: 3)
        ])
      ],
      consume_on: :equip
    )
  end
end
