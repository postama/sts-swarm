defmodule Spire.Content.BoardGame.Powers.Flight do
  @moduledoc "Flying limits each hit to one damage."
  alias Spire.{Power, Quantity}

  def definition,
    do: Power.new("BGFlight", [], max_stacks: 1, incoming_hit_cap: Quantity.literal(:damage, 1))
end
