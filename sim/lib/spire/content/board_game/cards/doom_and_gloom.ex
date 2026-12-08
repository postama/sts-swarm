defmodule Spire.Content.BoardGame.Cards.DoomAndGloom do
  @moduledoc false
  alias Spire.{Card, ChooseEnemy, EnemySelection, Orbs, Program, Quantity, Target}

  def base,
    do:
      Card.new(
        "BGDoomAndGloom",
        Quantity.literal(:energy, 2),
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
          Orbs.channel(Target.relative(:self), :dark)
        ]),
        upgrade: upgraded(),
        rarity: :uncommon,
        character: :defect
      )

  def upgraded,
    do:
      Card.new(
        "BGDoomAndGloom+",
        Quantity.literal(:energy, 2),
        :attack,
        Program.sequence([
          ChooseEnemy.new(
            Target.relative(:self),
            :enemy_row,
            Program.hits(
              Target.relative(:self),
              EnemySelection.row(Target.relative(:chosen_enemy)),
              [Quantity.literal(:damage, 3)]
            )
          ),
          Orbs.channel(Target.relative(:self), :dark)
        ]),
        rarity: :uncommon,
        character: :defect
      )

  def definitions, do: [base(), upgraded()]
end
