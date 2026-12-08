defmodule Spire.Content.BoardGame.Relics.Enchiridion do
  @moduledoc false
  alias Spire.{Power, Quantity, Relic, RunItemEffect, RunItemHook}

  def definition do
    Relic.new("BGEnchiridion", Power.new("BGEnchiridion", []),
      run_hooks: [
        RunItemHook.new(:equip, [
          RunItemEffect.new(:rare_offer, Quantity.literal(:count, 5), minimum: 1)
        ])
      ],
      consume_on: :equip
    )
  end
end
