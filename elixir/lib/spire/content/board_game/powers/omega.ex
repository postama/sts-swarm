defmodule Spire.Content.BoardGame.Powers.Omega do
  @moduledoc "End-turn chosen-row damage; Python/imported text, fresh printed verification pending."
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    body =
      ChooseEnemy.new(
        own,
        :enemy_row,
        Effect.damage_from(
          own,
          EnemySelection.row(Target.relative(:chosen_enemy)),
          Quantity.as(:damage, Quantity.power(:stacks))
        )
      )

    Power.new("BGOmegaPower", [Trigger.new(:turn_end, body, actor: own)])
  end
end
