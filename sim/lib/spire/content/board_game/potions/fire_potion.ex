defmodule Spire.Content.BoardGame.Potions.FirePotion do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Potion, Quantity, Target}

  def definition do
    effect =
      Effect.damage_from(
        Target.relative(:self),
        Target.relative(:chosen_enemy),
        Quantity.literal(:damage, 4)
      )

    Potion.new("BGFire Potion", body: ChooseEnemy.new(Target.relative(:self), :enemy, effect))
  end
end
