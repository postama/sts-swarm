defmodule Spire.Content.BoardGame.Potions.DistilledChaos do
  @moduledoc false
  alias Spire.{DrawAndPlay, Potion, Quantity, Target}

  def definition do
    body = DrawAndPlay.new(Target.relative(:self), Quantity.literal(:count, 3))
    Potion.new("BGDistilledChaos", body: body)
  end
end
