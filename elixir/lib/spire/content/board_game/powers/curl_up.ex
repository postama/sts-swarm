defmodule Spire.Content.BoardGame.Powers.CurlUp do
  @moduledoc "Gain two Block once after surviving damage."
  alias Spire.{Power, Quantity}

  def definition,
    do: Power.new("BGCurl Up", [], max_stacks: 1, block_after_damage: Quantity.literal(:block, 2))
end
