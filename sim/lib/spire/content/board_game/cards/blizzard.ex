defmodule Spire.Content.BoardGame.Cards.Blizzard do
  @moduledoc false
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGBlizzard",
        Quantity.literal(:energy, 1),
        :attack,
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy_row,
          Program.hits(
            Target.relative(:self),
            EnemySelection.row(Target.relative(:chosen_enemy)),
            [Quantity.literal(:damage, 2)],
            Quantity.resource(Target.relative(:self), :frost_count)
          )
        ),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGBlizzard+",
        Quantity.literal(:energy, 1),
        :attack,
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy_row,
          Program.hits(
            Target.relative(:self),
            EnemySelection.row(Target.relative(:chosen_enemy)),
            [Quantity.literal(:damage, 3)],
            Quantity.resource(Target.relative(:self), :frost_count)
          )
        ),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
