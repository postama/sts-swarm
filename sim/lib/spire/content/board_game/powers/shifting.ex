defmodule Spire.Content.BoardGame.Powers.Shifting do
  @moduledoc "When this enemy loses HP, the player in its row gains that much Block."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    player = Target.relative(:row_player)
    block = Quantity.as(:block, Quantity.event_amount(:hp))

    Power.new(
      "BGShiftingPower",
      [Trigger.new(:hp_lost, Effect.gain_block(player, block), actor: owner)],
      max_stacks: 1
    )
  end
end
