defmodule Spire.Content.BoardGame.Powers.Combust do
  @moduledoc "Once-per-turn chosen-row damage; Python/imported text, fresh printed verification pending."
  alias Spire.{ChooseEnemy, Effect, EnemySelection, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BGCombust", [],
      active:
        Trigger.new(
          :turn_end,
          ChooseEnemy.new(
            own,
            :enemy_row,
            Effect.damage_from(
              own,
              EnemySelection.row(Target.relative(:chosen_enemy)),
              Quantity.as(:damage, Quantity.power(:stacks))
            )
          ),
          actor: own,
          max_per_turn: 1
        )
    )
  end
end
