defmodule Spire.Content.BoardGame.Cards.ThunderStrike do
  @moduledoc false
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGThunderStrike",
        Quantity.literal(:energy, 3),
        :attack,
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy_row,
          Program.hits(
            Target.relative(:self),
            EnemySelection.row(Target.relative(:chosen_enemy)),
            [Quantity.literal(:damage, 4)],
            Quantity.resource(Target.relative(:self), :lightning_count)
          )
        ),
        upgrade: upgraded(),
        contains_strike: true,
        rarity: :rare,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGThunderStrike+",
        Quantity.literal(:energy, 3),
        :attack,
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy_row,
          Program.hits(
            Target.relative(:self),
            EnemySelection.row(Target.relative(:chosen_enemy)),
            [Quantity.literal(:damage, 6)],
            Quantity.resource(Target.relative(:self), :lightning_count)
          )
        ),
        contains_strike: true,
        rarity: :rare,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
