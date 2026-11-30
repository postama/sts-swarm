defmodule Spire.Content.BoardGame.Relics.TheBoot do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    target = Target.relative(:chosen_enemy)
    body = Effect.damage_from(owner, target, Quantity.literal(:damage, 1))
    body = ChooseEnemy.new(owner, :enemy, body)
    trigger = Relic.die_trigger(owner, [4, 5, 6], body)
    Relic.new("BGTheBoot", Power.new("BGTheBoot", [trigger]))
  end
end
