defmodule Spire.Content.BoardGame.Powers.AThousandCuts do
  @moduledoc "Per-shuffle chosen-row damage; recorded printed correction/Python reference, fresh printed check pending."
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BoardGame:BGAThousandCutsPower", [
      Trigger.new(
        :draw_pile_shuffled,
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
