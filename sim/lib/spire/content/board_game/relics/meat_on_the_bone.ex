defmodule Spire.Content.BoardGame.Relics.MeatOnTheBone do
  @moduledoc false
  alias Spire.{Condition, Effect, Power, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    hp = Quantity.resource(owner, :hp)
    threshold = Quantity.literal(:hp, 4)
    heal = Effect.heal(owner, Quantity.subtract(threshold, hp))

    trigger =
      Trigger.new(:combat_end, heal,
        actor: owner,
        resolution_condition: Condition.compare(:lt, hp, threshold)
      )

    Relic.new("BGMeat on the Bone", Power.new("BGMeat on the Bone", [trigger]))
  end
end
