defmodule Spire.Content.BoardGame.Relics.RedMask do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    target = Target.relative(:chosen_enemy)
    body = Effect.apply_weak(target, Quantity.literal(:weak, 1))
    body = ChooseEnemy.new(owner, :enemy, body)
    trigger = Relic.die_trigger(owner, [5, 6], body)
    Relic.new("BGRedMask", Power.new("BGRedMask", [trigger]))
  end
end
