defmodule Spire.Content.BoardGame.Relics.MercuryHourglass do
  @moduledoc false
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Power, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    target = EnemySelection.row(Target.relative(:chosen_enemy))
    body = Effect.damage_from(owner, target, Quantity.literal(:damage, 1))
    body = ChooseEnemy.new(owner, :enemy_row, body)
    trigger = Relic.die_trigger(owner, [1, 2], body)
    Relic.new("BGMercury Hourglass", Power.new("BGMercury Hourglass", [trigger]))
  end
end
