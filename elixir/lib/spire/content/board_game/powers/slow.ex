defmodule Spire.Content.BoardGame.Powers.Slow do
  @moduledoc "The owner takes one extra damage from each hit."
  alias Spire.{Power, Quantity}

  def definition,
    do:
      Power.new("BGSlowPower", [],
        max_stacks: 1,
        incoming_hit_bonus: Quantity.literal(:damage, 1)
      )
end
