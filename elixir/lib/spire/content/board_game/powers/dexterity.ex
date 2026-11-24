defmodule Spire.Content.BoardGame.Powers.Dexterity do
  @moduledoc "Footwork's passive card Block bonus; imported/Python evidence, fresh printed check pending."
  alias Spire.{Power, Quantity}

  def definition do
    Power.new("BGDexterity", [], card_block_bonus: Quantity.as(:block, Quantity.power(:stacks)))
  end
end
