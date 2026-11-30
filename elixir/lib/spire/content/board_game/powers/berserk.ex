defmodule Spire.Content.BoardGame.Powers.Berserk do
  @moduledoc "Per-Exhaust chosen-row damage; recorded printed correction/Python reference, fresh printed check pending."
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BGBerserk", [
      Trigger.new(
        :card_exhausted,
        ChooseEnemy.new(
          own,
          :enemy_row,
          Effect.damage_from(
            own,
            EnemySelection.row(Target.relative(:chosen_enemy)),
            Quantity.as(:damage, Quantity.power(:stacks))
          )
        ),
        actor: own
      )
    ])
  end
end
