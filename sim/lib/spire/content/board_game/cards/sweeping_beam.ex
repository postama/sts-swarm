defmodule Spire.Content.BoardGame.Cards.SweepingBeam do
  @moduledoc false
  alias Spire.{Card, ChooseEnemy, Effect, EnemySelection, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGSweepingBeam",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          ChooseEnemy.new(
            Target.relative(:self),
            :enemy_row,
            Program.hits(
              Target.relative(:self),
              EnemySelection.row(Target.relative(:chosen_enemy)),
              [Quantity.literal(:damage, 1)]
            )
          ),
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
        ]),
        upgrade: upgraded(),
        rarity: :common,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGSweepingBeam+",
        Quantity.literal(:energy, 1),
        :attack,
        Program.sequence([
          ChooseEnemy.new(
            Target.relative(:self),
            :enemy_row,
            Program.hits(
              Target.relative(:self),
              EnemySelection.row(Target.relative(:chosen_enemy)),
              [Quantity.literal(:damage, 2)]
            )
          ),
          Effect.draw(Target.relative(:self), Quantity.literal(:count, 1))
        ]),
        rarity: :common,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
