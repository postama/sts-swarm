defmodule Spire.Content.BoardGame.Relics.WhiteBeast do
  @moduledoc false
  alias Spire.{PotionReward, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    reward = PotionReward.new(owner, Quantity.literal(:count, 1))
    trigger = Trigger.new(:combat_end, reward, actor: owner)
    Relic.new("BGWhite Beast Statue", Power.new("BGWhite Beast Statue", [trigger]))
  end
end
