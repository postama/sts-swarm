defmodule Spire.Content.BoardGame.Cards.Hyperbeam do
  @moduledoc false
  alias Spire.{Card, ChooseEnemy, EnemySelection, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGHyperbeam",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          ChooseEnemy.new(
            Target.relative(:self),
            :enemy_row,
            Program.hits(
              Target.relative(:self),
              EnemySelection.row(Target.relative(:chosen_enemy)),
              [Quantity.literal(:damage, 5)]
            )
          ),
          Orbs.remove_all(Target.relative(:self))
        ]),
        upgrade: upgraded(),
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGHyperbeam+",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          ChooseEnemy.new(
            Target.relative(:self),
            :enemy_row,
            Program.hits(
              Target.relative(:self),
              EnemySelection.row(Target.relative(:chosen_enemy)),
              [Quantity.literal(:damage, 7)]
            )
          ),
          Orbs.remove_all(Target.relative(:self))
        ]),
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
