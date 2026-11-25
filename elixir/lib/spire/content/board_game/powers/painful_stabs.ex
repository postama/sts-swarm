defmodule Spire.Content.BoardGame.Powers.PainfulStabs do
  @moduledoc "An attack that costs its target HP adds one Daze to that player's draw pile."
  alias Spire.{CardSupply, Power, Quantity, Target, Trigger}
  alias Spire.Content.BoardGame.Cards.Dazed

  def definition do
    owner = Target.relative(:self)
    victim = Target.event(:target)

    Power.new("BGPainful Stabs", [
      Trigger.new(
        :attack_hp_damage_dealt,
        CardSupply.new(victim, Dazed.base(), Quantity.literal(:count, 1)),
        actor: owner
      )
    ])
  end
end
