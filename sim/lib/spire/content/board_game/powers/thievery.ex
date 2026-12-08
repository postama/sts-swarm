defmodule Spire.Content.BoardGame.Powers.Thievery do
  @moduledoc "The player in the escaping enemy's row loses the indicated Gold."
  alias Spire.{Power, Quantity}

  def definition do
    amount = Quantity.multiply(Quantity.literal(:gold, 1), Quantity.power(:stacks))
    Power.new("BGThieveryPower", [], escape_gold_cost: amount)
  end
end
