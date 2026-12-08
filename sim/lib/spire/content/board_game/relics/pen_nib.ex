defmodule Spire.Content.BoardGame.Relics.PenNib do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    target = Target.relative(:chosen_enemy)
    body = Effect.apply_vulnerable(target, Quantity.literal(:vulnerable, 1))
    body = ChooseEnemy.new(owner, :enemy, body)
    trigger = Relic.die_trigger(owner, [5], body)
    Relic.new("BGPen Nib", Power.new("BGPen Nib", [trigger]))
  end
end
