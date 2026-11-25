defmodule Spire.Content.BoardGame.Powers.Regrow do
  @moduledoc "A defeated Darkling regrows at four HP while another Darkling survives."
  alias Spire.{EnemyRegrowth, Power, Quantity}

  def definition do
    rule = EnemyRegrowth.new("regrowing_darklings", Quantity.literal(:hp, 4))
    Power.new("BGRegrowPower", [], max_stacks: 1, regrowth: rule)
  end
end
