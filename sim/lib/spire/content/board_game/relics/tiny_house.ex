defmodule Spire.Content.BoardGame.Relics.TinyHouse do
  @moduledoc false
  alias Spire.{PotionReward, Power, Quantity, Relic, RunItemEffect, RunItemHook, Target}

  def definition do
    Relic.new("BGTiny House", Power.new("BGTiny House", []),
      run_hooks: [
        RunItemHook.new(:equip, [
          RunItemEffect.new(:normal_packs, Quantity.literal(:count, 1)),
          PotionReward.new(Target.relative(:self), Quantity.literal(:count, 1)),
          RunItemEffect.new(:gold_offer, Quantity.literal(:gold, 3)),
          RunItemEffect.new(:upgrade_cards, Quantity.literal(:count, 1))
        ])
      ],
      consume_on: :equip
    )
  end
end
