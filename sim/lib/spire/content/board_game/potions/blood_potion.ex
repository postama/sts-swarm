defmodule Spire.Content.BoardGame.Potions.BloodPotion do
  @moduledoc false
  alias Spire.{Effect, Potion, Quantity, Target}

  def definition do
    Potion.new("BGBloodPotion",
      body: Effect.heal(Target.relative(:self), Quantity.literal(:hp, 2)),
      outside_combat: true
    )
  end
end
