defmodule Spire.Content.BoardGame.Relics.Duality do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    block = Effect.gain_block(owner, Quantity.literal(:block, 2))

    damage =
      Effect.damage_from(owner, Target.relative(:chosen_enemy), Quantity.literal(:damage, 2))

    damage = ChooseEnemy.new(owner, :enemy, damage)
    triggers = [Relic.die_trigger(owner, [2], block), Relic.die_trigger(owner, [4], damage)]
    Relic.new("BGDuality", Power.new("BGDuality", triggers))
  end
end
