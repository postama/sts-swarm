defmodule Spire.Content.BoardGame.Potions.FearPotion do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Potion, Quantity, Target}

  def definition do
    effect =
      Effect.apply_vulnerable(Target.relative(:chosen_enemy), Quantity.literal(:vulnerable, 1))

    Potion.new("BGFearPotion", body: ChooseEnemy.new(Target.relative(:self), :enemy, effect))
  end
end
