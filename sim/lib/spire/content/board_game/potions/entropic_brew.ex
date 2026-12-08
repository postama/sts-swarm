defmodule Spire.Content.BoardGame.Potions.EntropicBrew do
  @moduledoc false
  alias Spire.{Potion, PotionReward, Quantity, Target}

  def definition do
    body = PotionReward.new(Target.relative(:self), Quantity.literal(:count, 2))
    Potion.new("BGEntropicBrew", body: body, outside_combat: true)
  end
end
