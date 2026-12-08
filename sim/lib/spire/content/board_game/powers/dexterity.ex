defmodule Spire.Content.BoardGame.Powers.Dexterity do
  @moduledoc "Footwork's passive card Block bonus."
  alias Spire.{Power, Quantity}

  def definition do
    Power.new("BGDexterity", [], card_block_bonus: Quantity.as(:block, Quantity.power(:stacks)))
  end
end
