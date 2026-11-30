defmodule Spire.Content.BoardGame.Powers.FireBreathing do
  @moduledoc "Eligible Status/Curse draw row damage; recorded printed correction/Python reference, fresh printed check pending."
  alias Spire.{
    CardFilter,
    ChooseEnemy,
    Condition,
    Effect,
    EnemySelection,
    Power,
    Quantity,
    Target,
    Trigger
  }

  def definition do
    own = Target.relative(:self)
    eligible = CardFilter.any([CardFilter.kind(:curse), CardFilter.tag(:board_game_status)])

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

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

    trigger =
      Trigger.new(:card_drawn, body,
        actor: own,
        card_filter: eligible,
        condition: living,
        resolution_condition: living
      )

    Power.new("Fire Breathing", [trigger])
  end
end
