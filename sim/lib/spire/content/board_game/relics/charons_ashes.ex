defmodule Spire.Content.BoardGame.Relics.CharonsAshes do
  @moduledoc false
  alias Spire.{CardMove, CardRef, ChooseCards, ChooseEnemy, Condition, Effect}
  alias Spire.{Power, Program, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    exhaust = CardMove.new(owner, CardRef.relative(:chosen), :hand, :exhaust)

    damage =
      Effect.damage_from(owner, Target.relative(:chosen_enemy), Quantity.literal(:damage, 2))

    damage = ChooseEnemy.new(owner, :enemy, damage)
    paid = Condition.compare(:eq, Quantity.selection_count(), Quantity.literal(:count, 1))
    after_payment = Program.conditional(paid, damage)

    body =
      ChooseCards.new(
        owner,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 1),
        exhaust,
        after_selection: after_payment
      )

    trigger = Relic.die_trigger(owner, [1, 2], body)
    Relic.new("BGCharonsAshes", Power.new("BGCharonsAshes", [trigger]))
  end
end
