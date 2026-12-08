defmodule Spire.Content.BoardGame.Relics.StoneCalendar do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    target = Target.relative(:chosen_enemy)
    body = Effect.damage_from(owner, target, Quantity.literal(:damage, 4))
    body = ChooseEnemy.new(owner, :enemy, body)
    trigger = Relic.die_trigger(owner, [4], body)
    Relic.new("BGStoneCalendar", Power.new("BGStoneCalendar", [trigger]))
  end
end
