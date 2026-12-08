defmodule Spire.Content.BoardGame.Potions.ExplosivePotion do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Potion, Quantity, Target}

  def definition do
    row = EnemySelection.row(Target.relative(:chosen_enemy))
    damage = Effect.damage_from(Target.relative(:self), row, Quantity.literal(:damage, 2))

    Potion.new("BGExplosive Potion",
      body: ChooseEnemy.new(Target.relative(:self), :enemy_row, damage)
    )
  end
end
