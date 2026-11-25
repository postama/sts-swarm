defmodule Spire.Content.BoardGame.Relics.Calipers do
  @moduledoc false
  alias Spire.{Power, PowerChange, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)

    retention =
      Power.new("preserve_block_at_next_reset", [],
        duration: :after_reset,
        reset_retention: [:block]
      )

    preserve = PowerChange.new(:apply_power, owner, retention, Quantity.literal(:count, 1))
    active = Relic.active(preserve, max_per_combat: 1)
    Relic.new("BGCalipers", Power.new("BGCalipers", [], active: active))
  end
end
