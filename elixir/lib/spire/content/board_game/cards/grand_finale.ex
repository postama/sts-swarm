defmodule Spire.Content.BoardGame.Cards.GrandFinale do
  @moduledoc "GrandFinale and upgrade; chosen-row Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, EnemySelection, Program, Quantity, Target, Condition}
  def base, do: definition("BGGrandFinale", 10, upgrade: upgraded())
  def upgraded, do: definition("BGGrandFinale+", 12, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    row = EnemySelection.row(Target.relative(:chosen_enemy))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(own, row, [Quantity.literal(:damage, amount)])
      ),
      options ++
        [
          rarity: :rare,
          character: :silent,
          play_condition:
            Condition.compare(
              :eq,
              Quantity.resource(own, :draw_count),
              Quantity.literal(:count, 0)
            )
        ]
    )
  end
end
