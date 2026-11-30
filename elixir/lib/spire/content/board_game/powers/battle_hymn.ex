defmodule Spire.Content.BoardGame.Powers.BattleHymn do
  @moduledoc "Once-per-turn non-hit damage with Wrath bonus; fresh printed verification pending."
  alias Spire.{ChooseEnemy, Condition, Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    base = Quantity.as(:damage, Quantity.power(:stacks))
    damage = Quantity.conditional(Condition.stance_is(own, :wrath), Quantity.scale(base, 2), base)

    body =
      ChooseEnemy.new(
        own,
        :enemy,
        Effect.damage_from(own, Target.relative(:chosen_enemy), damage)
      )

    ability = Trigger.new(:turn_end, body, actor: own, max_per_turn: 1)
    Power.new("BGBattleHymnPower", [], active: ability)
  end
end
