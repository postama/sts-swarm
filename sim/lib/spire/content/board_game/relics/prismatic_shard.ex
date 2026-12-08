defmodule Spire.Content.BoardGame.Relics.PrismaticShard do
  @moduledoc false
  alias Spire.{Power, Relic}

  def definition do
    Relic.new("BGPrismaticShard", Power.new("BGPrismaticShard", []), orb_board: :prismatic)
  end
end
