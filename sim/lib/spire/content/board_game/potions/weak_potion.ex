defmodule Spire.Content.BoardGame.Potions.WeakPotion do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Potion, Quantity, Target}

  def definition do
    effect = Effect.apply_weak(Target.relative(:chosen_enemy), Quantity.literal(:weak, 2))
    Potion.new("BGWeak_Potion", body: ChooseEnemy.new(Target.relative(:self), :enemy, effect))
  end
end
